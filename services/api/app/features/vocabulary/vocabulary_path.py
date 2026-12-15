import json
from collections import defaultdict

from app.core.errors import ApiError, invalid_input
from app.core.ports import Call, Result
from app.features.media.learning_images import public_illustration
from app.infrastructure.operations import fingerprint, lock_owner
from app.infrastructure.postgres import many, one

COURSE_SQL = """
SELECT l.id,l.revision,l.hsk_level,l.title,l.position,w.position AS slot,
       w.entry_id::text AS entry_id,v.hanzi,r.pinyin_display AS pinyin,
       r.vietnamese,r.examples,r.illustration
FROM app.vocabulary_path_lessons l
JOIN app.vocabulary_path_words w ON w.lesson_id=l.id AND w.revision=l.revision
JOIN app.vocabulary v ON v.id=w.entry_id AND v.published_revision_id=w.vocabulary_revision_id
JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id AND r.status='published'
                              AND r.hsk_level=l.hsk_level
WHERE l.published AND (%s::text IS NULL OR l.id=%s)
ORDER BY l.hsk_level,l.position,l.id,w.position
"""


def questions_for(words):
    distinct = list(dict.fromkeys(word["vietnamese"] for word in words))
    if len(distinct) < 5:
        return []
    seen = set()
    questions = []
    for index, word in enumerate(words):
        answer = word["vietnamese"]
        if answer in seen:
            continue
        seen.add(answer)
        choices = [v for v in distinct if v != answer][:3]
        correct = (index + 1) % 4
        choices.insert(correct, answer)
        questions.append({"hanzi": word["hanzi"], "options": choices, "correct": correct})
        if len(questions) == 5:
            break
    return questions


def draft_from(body, count):
    stage, index, answers = body["stage"], body["index"], body["answers"]
    if stage == "words":
        if not 0 <= index < count or answers:
            raise invalid_input()
    elif not 0 <= index < 5 or len(answers) not in (index, index + 1):
        raise invalid_input()
    return {"stage": stage, "index": index, "answers": answers}


class VocabularyPath:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    @staticmethod
    async def _catalog(tx, lesson_id=None):
        rows = await many(tx, COURSE_SQL, (lesson_id, lesson_id))
        grouped = defaultdict(list)
        for row in rows:
            grouped[row["id"]].append(row)
        catalog = {}
        for key, words in grouped.items():
            if not 10 <= len(words) <= 15 or [w["slot"] for w in words] != list(range(1, len(words) + 1)):
                continue
            cards = []
            for word in words:
                example = next(
                    (e for e in word["examples"] if e.get("hanzi") and e.get("vietnamese")),
                    None,
                )
                if example is None:
                    break
                cards.append({
                    "entry_id": word["entry_id"], "hanzi": word["hanzi"],
                    "pinyin": word["pinyin"], "vietnamese": word["vietnamese"],
                    "example_hanzi": example["hanzi"], "example_vietnamese": example["vietnamese"],
                    **({"illustration": public_illustration(word["illustration"])} if word.get("illustration") else {}),
                })
            questions = questions_for(cards)
            if len(cards) == len(words) and len(questions) == 5:
                catalog[key] = (
                    {field: words[0][field] for field in ("id", "revision", "hsk_level", "title")},
                    cards,
                    questions,
                )
        return catalog

    @staticmethod
    def _public_progress(row):
        return {"version": row["version"], "draft": row["draft"], "score": row["score"]} if row else {
            "version": 0, "draft": None, "score": None,
        }

    @staticmethod
    def _unavailable():
        return ApiError(404, "PATH_LESSON_UNAVAILABLE", "Bài học này hiện không còn mở.")

    async def list_lessons(self, call: Call) -> Result:
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            catalog = await self._catalog(tx)
            rows = await many(tx, """
                SELECT p.lesson_id,p.revision,p.version,p.draft,p.score,l.title
                FROM app.vocabulary_path_progress p
                JOIN app.vocabulary_path_lessons l ON l.id=p.lesson_id AND l.revision=p.revision
                WHERE p.owner_id=%s ORDER BY p.updated_at DESC, p.lesson_id, p.revision DESC
            """, (owner,))
        progress = {(r["lesson_id"], r["revision"]): r for r in rows}
        resume = next((r["lesson_id"] for r in rows if r["draft"] and r["lesson_id"] in catalog
                       and catalog[r["lesson_id"]][0]["revision"] == r["revision"]), None)
        history = [
            {"id": r["lesson_id"], "revision": r["revision"], "score": r["score"], "title": r["title"]}
            for r in rows if r["score"] is not None
        ]
        return Result(200, {"items": [
            {**info, "word_count": len(words), **self._public_progress(progress.get((key, info["revision"])))}
            for key, (info, words, _) in catalog.items()
        ], "resume": resume, "history": history})

    async def get_lesson(self, call: Call) -> Result:
        lesson_id = call.path["lesson_id"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            entry = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if entry is None:
                raise self._unavailable()
            info, words, questions = entry
            row = await self._progress(tx, call.identity.user_id, lesson_id, info["revision"])
        return Result(200, {**info, "words": words,
            "questions": [{"hanzi": q["hanzi"], "options": q["options"]} for q in questions],
            **self._public_progress(row),
        })

    @staticmethod
    async def _progress(tx, owner, lesson_id, revision):
        return await one(tx, """
            SELECT version,draft,score FROM app.vocabulary_path_progress
            WHERE owner_id=%s AND lesson_id=%s AND revision=%s
        """, (owner, lesson_id, revision))

    async def save_draft(self, call: Call) -> Result:
        return await self._write(call, submit=False)

    async def submit(self, call: Call) -> Result:
        return await self._write(call, submit=True)

    async def _write(self, call, *, submit):
        owner, lesson_id, key = call.identity.user_id, call.path["lesson_id"], call.idempotency_key
        body = call.body
        digest = fingerprint(call, call.operation, {"lesson_id": lesson_id, **body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            old = await one(tx, """
                SELECT payload_hash,response FROM app.vocabulary_path_requests
                WHERE owner_id=%s AND request_key=%s
            """, (owner, key))
            if old:
                if old["payload_hash"] != digest:
                    raise ApiError(409, "IDEMPOTENCY_CONFLICT", "Khóa thao tác đã được dùng.")
                return Result(200, old["response"], replayed=True)
            entry = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if entry is None or entry[0]["revision"] != body["revision"]:
                raise self._unavailable()
            _, words, questions = entry
            revision = body["revision"]
            previous = self._public_progress(await self._progress(tx, owner, lesson_id, revision))
            if previous["version"] != body["version"]:
                raise ApiError(409, "PATH_PROGRESS_CONFLICT", "Bài học đã được cập nhật trên thiết bị khác.")
            if submit:
                answers = body["answers"]
                if len(answers) != 5 or previous["draft"] != {"stage": "quiz", "index": 4, "answers": answers}:
                    raise invalid_input()
                draft, score = None, sum(a == q["correct"] for a, q in zip(answers, questions))
            else:
                draft, score = draft_from(body, len(words)), previous["score"]
            row = await one(tx, """
                INSERT INTO app.vocabulary_path_progress(owner_id,lesson_id,revision,version,draft,score)
                VALUES (%s,%s,%s,%s,%s::jsonb,%s)
                ON CONFLICT (owner_id,lesson_id,revision) DO UPDATE
                SET version=EXCLUDED.version,draft=EXCLUDED.draft,score=EXCLUDED.score,updated_at=clock_timestamp()
                RETURNING version,draft,score
            """, (owner, lesson_id, revision, previous["version"] + 1,
                  None if draft is None else json.dumps(draft), score))
            result = self._public_progress(row)
            await one(tx, """
                INSERT INTO app.vocabulary_path_requests(owner_id,request_key,payload_hash,response)
                VALUES (%s,%s,%s,%s::jsonb) RETURNING request_key
            """, (owner, key, digest, json.dumps(result)))
        return Result(200, result)
