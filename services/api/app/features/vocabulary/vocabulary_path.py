import json
import hashlib
import random
from datetime import UTC, datetime, timedelta
from collections import defaultdict

from app.core.errors import ApiError, invalid_input
from app.core.ports import Call, Result
from app.features.media.learning_images import public_illustration
from app.features.vocabulary.practice_sync import save_assessment_mistakes
from app.infrastructure.operations import fingerprint, lock_owner
from app.infrastructure.postgres import many, one, together

COURSE_SQL = """
SELECT l.id,l.revision,l.hsk_level,l.title,l.position,w.position AS slot,
       to_jsonb(l)->>'quiz_seed' AS quiz_seed,
       w.entry_id::text AS entry_id,v.hanzi,r.pinyin_display AS pinyin,
       r.vietnamese,r.examples,r.illustration,r.part_of_speech, to_jsonb(r)->'study_details' AS study_details
FROM app.vocabulary_path_lessons l
JOIN app.vocabulary_path_words w ON w.lesson_id=l.id AND w.revision=l.revision
JOIN app.vocabulary v ON v.id=w.entry_id AND v.published_revision_id=w.vocabulary_revision_id
JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id AND r.status='published'
                              AND r.hsk_level=l.hsk_level
WHERE l.published AND (%s::text IS NULL OR l.id=%s)
ORDER BY l.hsk_level,l.position,l.id,w.position
"""


def quiz_modes(seed):
    """Keep the immutable quiz recipe alongside its shuffle seed for each revision."""
    if isinstance(seed, str) and seed.startswith("v3:"):
        return seed.split(":", 2)[1].split(",")
    if isinstance(seed, str) and seed.startswith("v2:"):
        return ["auto"] * 5
    return ["meaning"] * 5


def questions_for(words, seed=None):
    distinct = list(dict.fromkeys(word["vietnamese"] for word in words))
    if len(distinct) < 4:
        return []
    modes = quiz_modes(seed)
    seen = set()
    questions = []
    rng = random.Random(seed) if seed is not None else None
    for index, word in enumerate(words):
        answer = word["vietnamese"]
        if answer in seen:
            continue
        seen.add(answer)
        distractors = [v for v in distinct if v != answer]
        if rng is None:
            # Preserve the ordering used by already-started legacy revisions.
            choices = distractors[:3]
            correct = (index + 1) % 4
            choices.insert(correct, answer)
        else:
            choices = [answer, *rng.sample(distractors, 3)]
            rng.shuffle(choices)
            correct = choices.index(answer)
        question = {
            "entry_id": word["entry_id"],
            "hanzi": word["hanzi"],
            "options": choices,
            "correct": correct,
        }
        mode = modes[len(questions)]
        if mode == "fill" or (mode == "auto" and len(questions) % 2 == 1):
            example = word.get("example_hanzi", "")
            hanzi = word["hanzi"]
            alternatives = list(
                dict.fromkeys(item["hanzi"] for item in words if item["hanzi"] != hanzi)
            )
            if example.count(hanzi) == 1 and len(alternatives) >= 3:
                choices = [hanzi, *rng.sample(alternatives, 3)]
                rng.shuffle(choices)
                question.update(
                    kind="fill",
                    prompt=example.replace(hanzi, "___", 1),
                    options=choices,
                    correct=choices.index(hanzi),
                )
        questions.append(question)
        if len(questions) == 5:
            break
    return questions


def public_question(question):
    if question.get("kind") == "fill":
        return {
            "hanzi": question["prompt"],
            "options": question["options"],
            "kind": "fill",
            "prompt": question["prompt"],
        }
    return {"hanzi": question["hanzi"], "options": question["options"]}


def assessment_for(lesson_id, revision, questions, answers):
    return {
        "lesson_id": lesson_id,
        "revision": revision,
        "items": [
            {
                "entry_id": question["entry_id"],
                "hanzi": question["hanzi"],
                "options": question["options"],
                "selected": answer,
                "correct": question["correct"],
                **(
                    {"kind": question["kind"], "prompt": question["prompt"]}
                    if question.get("kind")
                    else {}
                ),
            }
            for question, answer in zip(questions, answers)
        ],
    }


def draft_from(body, count, question_count):
    stage, index, answers = body["stage"], body["index"], body["answers"]
    if stage == "words":
        if not 0 <= index < count or answers:
            raise invalid_input()
    elif not 0 <= index < question_count or len(answers) not in (index, index + 1):
        raise invalid_input()
    return {"stage": stage, "index": index, "answers": answers}


def grade_recall(mode, word, answer):
    """Score self-practice from published fields. Flashcard reveals are not recalls."""
    if mode == "flashcard":
        if answer is not None:
            raise invalid_input()
        return "seen"
    if not isinstance(answer, str) or not answer.strip():
        raise invalid_input()
    if mode in {"meaning", "matching"}:
        expected = word["vietnamese"]
    elif mode == "pinyin":
        def normalize(value):
            return "".join(value.strip().lower().split()).replace("’", "'")
        expected = normalize(word["pinyin"])
        answer = normalize(answer)
    elif mode == "sentence":
        tokens = word.get("example_tokens") or []
        if len(tokens) < 2 or "".join(tokens) != word["example_hanzi"]:
            raise invalid_input()
        expected = word["example_hanzi"]
    elif mode in {"listening", "hanzi", "fill", "image"}:
        if mode == "image" and not word.get("illustration"):
            raise invalid_input()
        if mode == "fill" and word["hanzi"] not in word["example_hanzi"]:
            raise invalid_input()
        expected = word["hanzi"]
    else:
        raise invalid_input()
    return "correct" if answer.strip() == expected else "incorrect"


class VocabularyPath:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    @staticmethod
    async def _catalog(tx, lesson_id=None, rows=None):
        if rows is None:
            rows = await many(tx, COURSE_SQL, (lesson_id, lesson_id))
        related_ids = {
            item["entry_id"]
            for row in rows
            for item in (row.get("study_details") or {}).get("related", [])
        }
        related = {}
        if related_ids:
            entries = await many(
                tx,
                """SELECT v.id::text AS entry_id,v.hanzi,r.pinyin_display AS pinyin,r.vietnamese
                FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
                WHERE v.id=ANY(%s::uuid[]) AND v.archived_at IS NULL AND r.status='published'""",
                (list(related_ids),),
            )
            related = {row["entry_id"]: row for row in entries}
        grouped = defaultdict(list)
        for row in rows:
            grouped[row["id"]].append(row)
        catalog = {}
        for key, words in grouped.items():
            if not 4 <= len(words) <= 15 or [w["slot"] for w in words] != list(
                range(1, len(words) + 1)
            ):
                continue
            cards = []
            for word in words:
                example = next(
                    (
                        e
                        for e in word["examples"]
                        if e.get("hanzi") and e.get("vietnamese")
                    ),
                    None,
                )
                if example is None:
                    break
                details = word.get("study_details") or {}
                if details:
                    details = {
                        **details,
                        "related": [
                            {**item, **related[item["entry_id"]]}
                            for item in details.get("related", [])
                            if item["entry_id"] in related
                        ],
                    }
                cards.append(
                    {
                        "entry_id": word["entry_id"],
                        "hanzi": word["hanzi"],
                        "pinyin": word["pinyin"],
                        "vietnamese": word["vietnamese"],
                        "example_hanzi": example["hanzi"],
                        "example_vietnamese": example["vietnamese"],
                        **(
                            {"example_tokens": example["tokens"]}
                            if example.get("tokens")
                            else {}
                        ),
                        **(
                            {"part_of_speech": word["part_of_speech"]}
                            if word.get("part_of_speech")
                            else {}
                        ),
                        **({"study_details": details} if details else {}),
                        **(
                            {"illustration": public_illustration(word["illustration"])}
                            if word.get("illustration")
                            else {}
                        ),
                    }
                )
            questions = questions_for(cards, words[0].get("quiz_seed"))
            if len(cards) == len(words) and len(questions) >= 4:
                catalog[key] = (
                    {
                        field: words[0][field]
                        for field in ("id", "revision", "hsk_level", "title")
                    },
                    cards,
                    questions,
                )
        return catalog

    @staticmethod
    def _public_progress(row):
        return (
            {"version": row["version"], "draft": row["draft"], "score": row["score"]}
            if row
            else {
                "version": 0,
                "draft": None,
                "score": None,
            }
        )

    @staticmethod
    def _unavailable():
        return ApiError(
            404, "PATH_LESSON_UNAVAILABLE", "Bài học này hiện không còn mở."
        )

    async def list_lessons(self, call: Call) -> Result:
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            course, rows = await together(
                tx,
                (COURSE_SQL, (None, None)),
                (
                    """
                    SELECT p.lesson_id,p.revision,p.version,p.draft,p.score,l.title,
                        (SELECT least(5,count(DISTINCT r.vietnamese))
                         FROM app.vocabulary_path_words w
                         JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id
                         WHERE w.lesson_id=p.lesson_id AND w.revision=p.revision) AS question_count
                    FROM app.vocabulary_path_progress p
                    JOIN app.vocabulary_path_lessons l ON l.id=p.lesson_id AND l.revision=p.revision
                    WHERE p.owner_id=%s ORDER BY p.updated_at DESC, p.lesson_id, p.revision DESC
                """,
                    (owner,),
                ),
            )
            catalog = await self._catalog(tx, rows=course)
        progress = {(r["lesson_id"], r["revision"]): r for r in rows}
        resume = next(
            (
                r["lesson_id"]
                for r in rows
                if r["draft"]
                and r["lesson_id"] in catalog
                and catalog[r["lesson_id"]][0]["revision"] == r["revision"]
            ),
            None,
        )
        history = [
            {
                "id": r["lesson_id"],
                "revision": r["revision"],
                "score": r["score"],
                "question_count": r["question_count"] or 5,
                "title": r["title"],
            }
            for r in rows
            if r["score"] is not None
        ]
        return Result(
            200,
            {
                "items": [
                    {
                        **info,
                        "word_count": len(words),
                        **self._public_progress(progress.get((key, info["revision"]))),
                    }
                    for key, (info, words, _) in catalog.items()
                ],
                "resume": resume,
                "history": history,
            },
        )

    async def offline_pack(self, call: Call) -> Result:
        level = call.path["level"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            catalog = await self._catalog(tx)
        items = [
            {
                **info,
                "words": words,
                "questions": [public_question(q) for q in questions],
                "word_count": len(words),
                "version": 0,
                "draft": None,
                "score": None,
            }
            for info, words, questions in catalog.values()
            if info["hsk_level"] == level
        ]
        if len(items) > 100:
            raise ApiError(
                400,
                "INVALID_INPUT",
                "Gói học liệu vượt giới hạn. Hãy chọn nhóm nhỏ hơn.",
            )
        packed = json.dumps(
            items, ensure_ascii=False, sort_keys=True, separators=(",", ":")
        )
        return Result(
            200,
            {
                "format_version": 1,
                "level": level,
                "version": hashlib.sha256(packed.encode()).hexdigest(),
                "items": items,
            },
        )

    async def get_lesson(self, call: Call) -> Result:
        lesson_id = call.path["lesson_id"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            entry = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if entry is None:
                raise self._unavailable()
            info, words, questions = entry
            row = await self._progress(
                tx, call.identity.user_id, lesson_id, info["revision"]
            )
            assessment = None
            if row and row["score"] is not None and row["draft"] is None:
                saved = await one(
                    tx,
                    """
                    SELECT response->'assessment' AS assessment
                    FROM app.vocabulary_path_requests
                    WHERE owner_id=%s
                      AND response->'assessment'->>'lesson_id'=%s
                      AND response->'assessment'->>'revision'=%s
                    ORDER BY (response->>'version')::integer DESC LIMIT 1
                """,
                    (call.identity.user_id, lesson_id, str(info["revision"])),
                )
                assessment = saved["assessment"] if saved else None
        return Result(
            200,
            {
                **info,
                "words": words,
                "questions": [public_question(q) for q in questions],
                **self._public_progress(row),
                **({"assessment": assessment} if assessment is not None else {}),
            },
        )

    @staticmethod
    async def _progress(tx, owner, lesson_id, revision):
        return await one(
            tx,
            """
            SELECT version,draft,score FROM app.vocabulary_path_progress
            WHERE owner_id=%s AND lesson_id=%s AND revision=%s
        """,
            (owner, lesson_id, revision),
        )

    async def save_recall(self, call: Call) -> Result:
        """Graded self-practice never changes an official score or SM-2 due date."""
        owner, key = call.identity.user_id, call.idempotency_key
        lesson_id, body = call.path["lesson_id"], call.body
        digest = fingerprint(call, call.operation, {"lesson_id": lesson_id, **body})
        try:
            at = datetime.fromisoformat(body["at"])
        except ValueError as exc:
            raise invalid_input() from exc
        answers = body["answers"]
        entries = {item["entry_id"] for item in answers}
        if (
            at.tzinfo is None
            or at.year < 2000
            or at > datetime.now(UTC) + timedelta(minutes=5)
            or len(entries) != len(answers)
            or any((a["answer"] is None) != (body["mode"] == "flashcard") for a in answers)
        ):
            raise invalid_input()
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            previous = await one(
                tx, """SELECT payload_hash,response FROM app.vocabulary_path_requests
                       WHERE owner_id=%s AND request_key=%s""", (owner, key),
            )
            if previous:
                if previous["payload_hash"] != digest:
                    raise ApiError(409, "IDEMPOTENCY_CONFLICT", "Khóa thao tác đã được dùng.")
                return Result(200, {"accepted": previous["response"]["accepted"]}, replayed=True)
            lesson = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if not lesson or lesson[0]["revision"] != body["revision"]:
                raise self._unavailable()
            words = {card["entry_id"]: card for card in lesson[1]}
            if not entries.issubset(words):
                raise invalid_input()
            graded = [
                {
                    "entry_id": item["entry_id"],
                    "outcome": grade_recall(body["mode"], words[item["entry_id"]], item["answer"]),
                }
                for item in answers
            ]
            # Retain a small immutable receipt. No raw typed answers or recordings.
            response = {"accepted": len(answers)}
            receipt = {**response,"practice": {"lesson_id": lesson_id, **body, "answers": graded}}
            await tx.execute(
                """INSERT INTO app.vocabulary_path_requests(owner_id,request_key,payload_hash,response)
                   VALUES (%s,%s,%s,%s::jsonb)""",
                (owner, key, digest, json.dumps(receipt)),
            )
        return Result(200, response)

    async def recall(self, call: Call) -> Result:
        owner, lesson_id = call.identity.user_id, call.path["lesson_id"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            lesson = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if not lesson:
                raise self._unavailable()
            revision = lesson[0]["revision"]
            rows = await many(
                tx,
                """
                WITH receipts AS (
                    SELECT coalesce(response->'practice', response->'assessment' ||
                         jsonb_build_object('at', response->'assessed_at')) AS run
                    FROM app.vocabulary_path_requests WHERE owner_id=%s
                      AND (response->'practice'->>'lesson_id'=%s
                        OR response->'assessment'->>'lesson_id'=%s)
                ), answers AS (
                    SELECT a->>'entry_id' AS word_id, (run->>'at')::timestamptz AS attempted,
                      coalesce(a->>'outcome', CASE WHEN a->'selected'=a->'correct'
                        THEN 'correct' ELSE 'incorrect' END) AS outcome
                    FROM receipts CROSS JOIN LATERAL
                      jsonb_array_elements(coalesce(run->'answers',run->'items')) a
                    WHERE run->>'lesson_id'=%s AND run->>'revision'=%s
                ), totals AS (
                    SELECT word_id, count(*) AS seen,
                      count(*) FILTER (WHERE outcome='correct') AS correct,
                      count(*) FILTER (WHERE outcome='incorrect') AS incorrect,
                      max(attempted) AS last_attempt
                    FROM answers GROUP BY word_id
                )
                SELECT w.entry_id::text AS entry_id,
                       coalesce(t.seen,0) AS seen,coalesce(t.correct,0) AS correct,
                       coalesce(t.incorrect,0) AS incorrect,t.last_attempt,
                       s.due_at,s.last_quality
                FROM app.vocabulary_path_words w
                LEFT JOIN totals t ON t.word_id=w.entry_id::text
                LEFT JOIN app.learning_items i ON i.owner_id=%s AND i.entry_id=w.entry_id
                  AND i.status='active'
                LEFT JOIN app.review_schedules s ON s.item_id=i.id AND s.owner_id=i.owner_id
                  AND s.archived_at IS NULL
                WHERE w.lesson_id=%s AND w.revision=%s ORDER BY w.position
                """,
                (owner, lesson_id, lesson_id, lesson_id, str(revision), owner, lesson_id, revision),
            )
        for row in rows:
            for field in ("due_at", "last_attempt"):
                if row[field] is not None:
                    row[field] = row[field].isoformat()
        return Result(200, {"revision": revision, "items": rows})

    async def save_draft(self, call: Call) -> Result:
        return await self._write(call, submit=False)

    async def submit(self, call: Call) -> Result:
        return await self._write(call, submit=True)

    async def _write(self, call, *, submit):
        owner, lesson_id, key = (
            call.identity.user_id,
            call.path["lesson_id"],
            call.idempotency_key,
        )
        body = call.body
        digest = fingerprint(call, call.operation, {"lesson_id": lesson_id, **body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            old = await one(
                tx,
                """
                SELECT payload_hash,response - 'assessed_at' AS response FROM app.vocabulary_path_requests
                WHERE owner_id=%s AND request_key=%s
            """,
                (owner, key),
            )
            if old:
                if old["payload_hash"] != digest:
                    raise ApiError(
                        409, "IDEMPOTENCY_CONFLICT", "Khóa thao tác đã được dùng."
                    )
                return Result(200, old["response"], replayed=True)
            entry = (await self._catalog(tx, lesson_id)).get(lesson_id)
            if entry is None or entry[0]["revision"] != body["revision"]:
                raise self._unavailable()
            _, words, questions = entry
            revision = body["revision"]
            previous = self._public_progress(
                await self._progress(tx, owner, lesson_id, revision)
            )
            if previous["version"] != body["version"]:
                raise ApiError(
                    409,
                    "PATH_PROGRESS_CONFLICT",
                    "Bài học đã được cập nhật trên thiết bị khác.",
                )
            if submit:
                answers = body["answers"]
                if len(answers) != len(questions) or previous["draft"] != {
                    "stage": "quiz",
                    "index": len(questions) - 1,
                    "answers": answers,
                }:
                    raise invalid_input()
                draft, score = (
                    None,
                    sum(a == q["correct"] for a, q in zip(answers, questions)),
                )
            else:
                draft, score = draft_from(body, len(words), len(questions)), previous["score"]
            row = await one(
                tx,
                """
                INSERT INTO app.vocabulary_path_progress(owner_id,lesson_id,revision,version,draft,score)
                VALUES (%s,%s,%s,%s,%s::jsonb,%s)
                ON CONFLICT (owner_id,lesson_id,revision) DO UPDATE
                SET version=EXCLUDED.version,draft=EXCLUDED.draft,score=EXCLUDED.score,updated_at=clock_timestamp()
                RETURNING version,draft,score
            """,
                (
                    owner,
                    lesson_id,
                    revision,
                    previous["version"] + 1,
                    None if draft is None else json.dumps(draft),
                    score,
                ),
            )
            result = self._public_progress(row)
            receipt = dict(result)
            if submit:
                result["assessment"] = assessment_for(
                    lesson_id, revision, questions, answers
                )
                stamp = datetime.now(UTC)
                await save_assessment_mistakes(tx, owner, result["assessment"], words, stamp)
                receipt = {**result, "assessed_at": stamp.isoformat()}
            await one(
                tx,
                """
                INSERT INTO app.vocabulary_path_requests(owner_id,request_key,payload_hash,response)
                VALUES (%s,%s,%s,%s::jsonb) RETURNING request_key
            """,
                (
                    owner, key, digest,
                    json.dumps(receipt),
                ),
            )
        return Result(200, result)
