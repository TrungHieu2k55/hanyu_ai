"""Editorial workflow for the learner's existing vocabulary path."""

import json
from uuid import uuid4

from app.core.errors import ApiError, invalid_input, missing, unavailable
from app.core.ports import Call, Result
from app.features.media.learning_images import public_illustration
from app.features.vocabulary.vocabulary_path import (
    public_question,
    questions_for,
    quiz_modes,
)
from app.infrastructure.operations import (
    fingerprint,
    lock_owner,
    lock_vocabulary_writes,
)
from app.infrastructure.postgres import many, one

_ALLOWED = {
    ("draft", "in_review"),
    ("in_review", "draft"),
    ("in_review", "published"),
    ("published", "withdrawn"),
    ("draft", "archived"),
    ("withdrawn", "archived"),
    ("archived", "draft"),
}


def lesson_dto(row):
    return {
        "id": row["id"],
        "revision": row["revision"],
        "hsk_level": row["hsk_level"],
        "title": row["title"],
        "position": row["position"],
        "status": row["editorial_status"],
        "word_count": int(row["word_count"]),
    }


def preview_word(row):
    example = next(
        (e for e in row["examples"] if e.get("hanzi") and e.get("vietnamese")), {}
    )
    return {
        **{
            k: row[k]
            for k in (
                "entry_id",
                "revision_id",
                "hanzi",
                "pinyin",
                "vietnamese",
                "live",
            )
        },
        "example_hanzi": example.get("hanzi", ""),
        "example_vietnamese": example.get("vietnamese", ""),
        "illustration": public_illustration(row["illustration"]),
    }


def lesson_seed(body, words):
    modes = body.get("quiz_modes", ["auto"] * 5)
    if len(modes) != 5 or any(
        mode not in ("auto", "meaning", "fill") for mode in modes
    ):
        raise invalid_input()
    seed = f"v3:{','.join(modes)}:{uuid4()}"
    if len({w["vietnamese"] for w in words}) < 4:
        return seed
    questions = questions_for(words, seed)
    if len(questions) < 4:
        raise invalid_input()
    for i, (mode, question) in enumerate(zip(modes, questions), 1):
        if mode == "fill" and question.get("kind") != "fill":
            raise ApiError(
                400,
                "INVALID_INPUT",
                f"Câu {i}: chọn ví dụ chứa từ đúng một lần hoặc chuyển sang chọn nghĩa.",
            )
    return seed


class AdminPathLessons:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def _require_admin(self, tx, call):
        await self.accounts.require_access(tx, call.identity, admin=True)
        column = await one(
            tx,
            """SELECT 1 AS ready FROM information_schema.columns
            WHERE table_schema='app' AND table_name='vocabulary_path_lessons'
            AND column_name='editorial_status'""",
        )
        if not column:
            raise unavailable(
                "CONTENT_UNAVAILABLE", "Cần cập nhật database cho quản lý bài HSK."
            )

    async def search_words(self, call: Call) -> Result:
        level, term = call.query["hsk_level"], call.query.get("q", "").strip()
        limit, offset = call.query.get("limit", 30), call.query.get("offset", 0)
        async with self.db.transaction(call.identity) as tx:
            await self._require_admin(tx, call)
            rows = await many(
                tx,
                """
                SELECT v.id::text AS entry_id,r.id::text AS revision_id,v.hanzi,
                  r.pinyin_display AS pinyin,r.vietnamese,r.examples,r.illustration,true AS live
                FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
                WHERE v.archived_at IS NULL AND r.status='published' AND r.hsk_level=%s
                AND strpos(lower(concat_ws(' ',v.hanzi,r.pinyin_display,r.vietnamese)),lower(%s))>0
                AND EXISTS (SELECT 1 FROM jsonb_array_elements(r.examples) e
                    WHERE length(btrim(e->>'hanzi'))>0 AND length(btrim(e->>'vietnamese'))>0)
                ORDER BY v.hanzi,v.id OFFSET %s LIMIT %s
            """,
                (level, term, offset, limit + 1),
            )
            return Result(
                200,
                {
                    "items": [preview_word(row) for row in rows[:limit]],
                    "next_offset": offset + limit if len(rows) > limit else None,
                },
            )

    async def list(self, call: Call) -> Result:
        level = call.query["hsk_level"]
        limit = call.query.get("limit", 30)
        offset = call.query.get("offset", 0)
        async with self.db.transaction(call.identity) as tx:
            await self._require_admin(tx, call)
            rows = await many(
                tx,
                """
                SELECT l.*, (SELECT count(*) FROM app.vocabulary_path_words w
                  WHERE w.lesson_id=l.id AND w.revision=l.revision) AS word_count
                FROM app.vocabulary_path_lessons l
                WHERE l.hsk_level=%s AND NOT EXISTS (SELECT 1 FROM app.vocabulary_path_lessons newer
                  WHERE newer.id=l.id AND newer.revision>l.revision)
                AND (l.editorial_status='archived')=%s
                ORDER BY l.position,l.id OFFSET %s LIMIT %s
            """,
                (level, call.query.get("status") == "archived", offset, limit + 1),
            )
            return Result(
                200,
                {
                    "items": [lesson_dto(row) for row in rows[:limit]],
                    "next_offset": offset + limit if len(rows) > limit else None,
                },
            )

    @staticmethod
    async def _details(tx, lesson_id, revision=None):
        rows = await many(
            tx,
            """
            SELECT l.*, (SELECT count(*) FROM app.vocabulary_path_words w
              WHERE w.lesson_id=l.id AND w.revision=l.revision) AS word_count
            FROM app.vocabulary_path_lessons l WHERE id=%s ORDER BY revision DESC
        """,
            (lesson_id,),
        )
        if not rows:
            raise missing()
        selected = next(
            (row for row in rows if revision is None or row["revision"] == revision),
            None,
        )
        if selected is None:
            raise missing()
        words = await many(
            tx,
            """
            SELECT w.entry_id::text AS entry_id,w.vocabulary_revision_id::text AS revision_id,
              v.hanzi,r.pinyin_display AS pinyin,r.vietnamese,r.examples,r.illustration,
              coalesce(v.published_revision_id=w.vocabulary_revision_id AND r.status='published' AND v.archived_at IS NULL,false) AS live
            FROM app.vocabulary_path_words w
            JOIN app.vocabulary v ON v.id=w.entry_id
            JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id
            WHERE w.lesson_id=%s AND w.revision=%s ORDER BY w.position
        """,
            (lesson_id, selected["revision"]),
        )
        words = [preview_word(word) for word in words]
        seed = selected["quiz_seed"]
        published = next((row["revision"] for row in rows if row["published"]), None)
        return {
            **lesson_dto(selected),
            "words": words,
            "quiz_modes": quiz_modes(seed),
            "preview": [public_question(q) for q in questions_for(words, seed)],
            "published_revision": published,
            "history": [lesson_dto(row) for row in rows],
        }

    async def get(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self._require_admin(tx, call)
            return Result(
                200,
                await self._details(
                    tx, call.path["lesson_id"], call.query.get("revision")
                ),
            )

    @staticmethod
    async def _replay(tx, call, digest):
        row = await one(
            tx,
            """SELECT payload_hash,response FROM app.path_admin_requests
            WHERE owner_id=%s AND request_key=%s""",
            (call.identity.user_id, call.idempotency_key),
        )
        if row and row["payload_hash"] != digest:
            raise ApiError(409, "IDEMPOTENCY_CONFLICT", "Khóa thao tác đã được dùng.")
        return row["response"] if row else None

    @staticmethod
    async def _remember(tx, call, digest, response):
        await tx.execute(
            """INSERT INTO app.path_admin_requests(owner_id,request_key,payload_hash,response)
            VALUES (%s,%s,%s,%s::jsonb)""",
            (call.identity.user_id, call.idempotency_key, digest, json.dumps(response)),
        )

    async def save(self, call: Call) -> Result:
        lesson_id, body = call.path["lesson_id"], call.body
        if not body["title"].strip():
            raise invalid_input()
        ids = body["entry_ids"]
        if not 1 <= len(ids) <= 15 or len(set(ids)) != len(ids):
            raise invalid_input()
        digest = fingerprint(call, call.operation, {**call.path, **body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, call.identity.user_id)
            await self._require_admin(tx, call)
            replay = await self._replay(tx, call, digest)
            if replay is not None:
                return Result(200, replay, replayed=True)
            await tx.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                ("path.lesson:" + lesson_id,),
            )
            latest = await one(
                tx,
                """SELECT revision,editorial_status FROM app.vocabulary_path_lessons
                WHERE id=%s ORDER BY revision DESC LIMIT 1""",
                (lesson_id,),
            )
            revision = latest["revision"] if latest else 0
            if revision != body["expected_revision"]:
                raise ApiError(
                    409, "STALE_VERSION", "Bài đã được cập nhật. Hãy tải lại."
                )
            if latest and latest["editorial_status"] == "in_review":
                raise ApiError(
                    409, "INVALID_STATE", "Cần trả bài về bản nháp trước khi sửa."
                )
            await lock_vocabulary_writes(tx)
            words = await many(
                tx,
                """
                SELECT v.id::text AS entry_id,r.id::text AS revision_id,v.hanzi,r.vietnamese,r.examples
                FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
                WHERE v.id=ANY(%s::uuid[]) AND v.archived_at IS NULL AND r.status='published'
                AND r.hsk_level=%s AND EXISTS (SELECT 1 FROM jsonb_array_elements(r.examples) e
                    WHERE length(btrim(e->>'hanzi'))>0 AND length(btrim(e->>'vietnamese'))>0)
            """,
                (ids, body["hsk_level"]),
            )
            by_id = {row["entry_id"]: row for row in words}
            if len(by_id) != len(ids):
                raise ApiError(
                    400,
                    "INVALID_INPUT",
                    "Chọn từ đã công bố đúng cấp HSK và có câu ví dụ kèm nghĩa Việt.",
                )
            cards = []
            for entry_id in ids:
                word = by_id[entry_id]
                example = next(
                    e
                    for e in word["examples"]
                    if e.get("hanzi") and e.get("vietnamese")
                )
                cards.append({**word, "example_hanzi": example["hanzi"]})
            seed = lesson_seed(body, cards)
            if latest and latest["editorial_status"] == "draft":
                await tx.execute(
                    """UPDATE app.vocabulary_path_lessons SET editorial_status='archived'
                    WHERE id=%s AND revision=%s""",
                    (lesson_id, revision),
                )
            revision += 1
            await tx.execute(
                """INSERT INTO app.vocabulary_path_lessons(id,revision,hsk_level,title,position,quiz_seed)
                VALUES (%s,%s,%s,%s,%s,%s)""",
                (
                    lesson_id,
                    revision,
                    body["hsk_level"],
                    body["title"].strip(),
                    body["position"],
                    seed,
                ),
            )
            for position, entry_id in enumerate(ids, 1):
                await tx.execute(
                    """INSERT INTO app.vocabulary_path_words
                    (lesson_id,revision,position,entry_id,vocabulary_revision_id) VALUES (%s,%s,%s,%s,%s)""",
                    (
                        lesson_id,
                        revision,
                        position,
                        entry_id,
                        by_id[entry_id]["revision_id"],
                    ),
                )
            response = await self._details(tx, lesson_id)
            await self._remember(tx, call, digest, response)
            return Result(200, response)

    async def transition(self, call: Call) -> Result:
        lesson_id, body = call.path["lesson_id"], call.body
        digest = fingerprint(call, call.operation, {**call.path, **body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, call.identity.user_id)
            await self._require_admin(tx, call)
            replay = await self._replay(tx, call, digest)
            if replay is not None:
                return Result(200, replay, replayed=True)
            await tx.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                ("path.lesson:" + lesson_id,),
            )
            row = await one(
                tx,
                """SELECT editorial_status,published FROM app.vocabulary_path_lessons
                WHERE id=%s AND revision=%s FOR UPDATE""",
                (lesson_id, body["revision"]),
            )
            if not row:
                raise missing()
            target, previous = body["status"], body["expected_status"]
            if (
                row["editorial_status"] != previous
                or (previous, target) not in _ALLOWED
            ):
                raise ApiError(
                    409,
                    "STALE_VERSION",
                    "Trạng thái đã đổi hoặc thao tác không hợp lệ.",
                )
            if target != "withdrawn":
                latest = await one(
                    tx,
                    "SELECT max(revision) AS revision FROM app.vocabulary_path_lessons WHERE id=%s",
                    (lesson_id,),
                )
                if latest["revision"] != body["revision"]:
                    raise ApiError(
                        409, "STALE_VERSION", "Chỉ sửa trạng thái bản mới nhất."
                    )
            if target in ("in_review", "published"):
                await lock_vocabulary_writes(tx)
                invalid = await one(
                    tx,
                    """
                    SELECT count(*) AS total, count(DISTINCT r.vietnamese) AS meanings,
                        count(*) FILTER (WHERE v.published_revision_id IS DISTINCT FROM w.vocabulary_revision_id
                        OR r.status<>'published' OR v.archived_at IS NOT NULL
                        OR r.hsk_level IS DISTINCT FROM l.hsk_level) AS invalid
                    FROM app.vocabulary_path_words w JOIN app.vocabulary v ON v.id=w.entry_id
                    JOIN app.vocabulary_revisions r ON r.id=w.vocabulary_revision_id
                    JOIN app.vocabulary_path_lessons l ON l.id=w.lesson_id AND l.revision=w.revision
                    WHERE w.lesson_id=%s AND w.revision=%s
                """,
                    (lesson_id, body["revision"]),
                )
                if not 4 <= invalid["total"] <= 15 or invalid["meanings"] < 4:
                    raise ApiError(
                        409, "INVALID_STATE",
                        "Cần 4–15 từ và ít nhất 4 nghĩa khác nhau để gửi duyệt hoặc công bố.",
                    )
                if invalid["invalid"]:
                    raise ApiError(
                        409,
                        "STALE_VERSION",
                        "Từ trong bài đã thay đổi. Tạo bản nháp từ phiên bản mới.",
                    )
            if target == "published":
                await tx.execute(
                    """UPDATE app.vocabulary_path_lessons
                  SET published=false,editorial_status='withdrawn' WHERE id=%s AND published""",
                    (lesson_id,),
                )
            await tx.execute(
                """UPDATE app.vocabulary_path_lessons SET editorial_status=%s,
                published=(%s='published'),reviewed_at=CASE WHEN %s='published'
                  THEN clock_timestamp() ELSE reviewed_at END WHERE id=%s AND revision=%s""",
                (target, target, target, lesson_id, body["revision"]),
            )
            response = await self._details(tx, lesson_id, body["revision"])
            await self._remember(tx, call, digest, response)
            return Result(200, response)
