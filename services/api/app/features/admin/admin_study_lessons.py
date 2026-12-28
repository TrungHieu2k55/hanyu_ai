"""Editorial workflow for skill lessons: grammar, listening, reading and the rest.

Admins write one flat form. This module turns it into the stored exercise and
solution, and back again when a lesson is opened for editing.
"""

import json
import random
import re
from uuid import uuid4

from app.core.errors import ApiError, missing, unavailable
from app.core.ports import Call, Result
from app.features.admin.admin_path_lessons import _ALLOWED, AdminPathLessons
from app.features.study.answer_text import normalize_answer
from app.infrastructure.operations import fingerprint, lock_owner
from app.infrastructure.postgres import many, one

CHOICE = {"grammar", "radical", "reading", "listening", "pinyin"}
SPOKEN = {"listening", "pronunciation", "dictation"}
HANZI = re.compile(r"[\u3400-\u9fff]")
# The offline pack of one level holds this many lessons.
MAX_PUBLISHED = 100


def _refuse(message):
    return ApiError(400, "INVALID_INPUT", message)


def _parts(text):
    return [part.strip() for part in re.split(r"[/／]", text) if part.strip()]


def compose(body: dict) -> tuple[dict, dict]:
    """The exercise shown to learners and its solution."""
    kind, text = body["kind"], body.get("text", "").strip()
    texts = [option.strip() for option in body.get("options", [])]
    for key, label in (
        ("title", "tên bài"),
        ("explanation", "phần giải thích"),
        ("prompt", "câu hỏi"),
        ("feedback", "nhận xét sau khi trả lời"),
    ):
        if not body[key].strip():
            raise _refuse(f"Thiếu {label}.")
    exercise = {"prompt": body["prompt"].strip()}
    feedback = body["feedback"].strip()

    if kind in SPOKEN:
        if not HANZI.search(text):
            raise _refuse("Câu để nghe hoặc nói phải có chữ Hán.")
        if len(text) > (500 if kind == "listening" else 200):
            raise _refuse("Câu để nghe hoặc nói quá dài.")
    if kind == "reading":
        if not text:
            raise _refuse("Thiếu đoạn văn để đọc.")
        exercise["passage"] = text
    if kind == "listening":
        exercise["audio_text"] = text

    if kind in CHOICE:
        correct = body.get("correct_index")
        if len(texts) < 2 or not all(texts):
            raise _refuse("Cần ít nhất hai đáp án và không để trống đáp án nào.")
        if len(set(texts)) != len(texts):
            raise _refuse("Có hai đáp án giống nhau.")
        if correct is None or correct >= len(texts):
            raise _refuse("Chưa chọn đáp án đúng.")
        ids = [chr(97 + index) for index in range(len(texts))]
        exercise["options"] = [
            {"id": key, "text": option} for key, option in zip(ids, texts)
        ]
        if kind == "pinyin":
            sounds = _parts(text)
            if len(sounds) != len(texts) or not all(map(HANZI.search, sounds)):
                raise _refuse(
                    "Mỗi đáp án pinyin cần một chữ Hán để đọc mẫu, cách nhau bằng dấu /."
                )
            exercise["tone_audio"] = dict(zip(ids, sounds))
        return exercise, {"accepted": [ids[correct]], "feedback": feedback}

    if kind == "sentence_order":
        words = _parts(text)
        if not 2 <= len(words) <= 15:
            raise _refuse("Câu ghép cần 2–15 phần, cách nhau bằng dấu /.")
        if len(set(words)) != len(words):
            raise _refuse("Câu ghép có hai phần giống nhau. Hãy gộp chúng vào phần khác.")
        # Learners must not receive the pieces already in order.
        shown = random.Random(text).sample(words, len(words))
        if shown == words:
            shown.reverse()
        ids = {word: f"w{index}" for index, word in enumerate(shown, 1)}
        exercise["options"] = [{"id": ids[word], "text": word} for word in shown]
        return exercise, {
            "accepted": [[ids[word] for word in words]],
            "feedback": feedback,
        }

    if kind == "pronunciation":
        exercise["reference_text"] = text
        if pinyin := body.get("pinyin", "").strip():
            exercise["reference_pinyin"] = pinyin
    else:
        exercise["audio_text"] = text
    return exercise, {"accepted": [normalize_answer(text)], "feedback": feedback}


def form_of(row: dict) -> dict:
    """The admin form for a stored lesson, including lessons loaded by SQL."""
    kind, exercise, solution = row["kind"], row["exercise"], row["solution"]
    options = exercise.get("options", [])
    accepted = solution["accepted"]
    correct, text = None, ""
    if kind == "sentence_order":
        by_id = {option["id"]: option["text"] for option in options}
        text = "/".join(by_id.get(key, "") for key in accepted[0]) if accepted else ""
        options = []
    else:
        ids = [option["id"] for option in options]
        if accepted and accepted[0] in ids:
            correct = ids.index(accepted[0])
        if kind == "pinyin":
            sounds = exercise.get("tone_audio", {})
            text = "/".join(sounds.get(key, "") for key in ids)
        else:
            text = (
                exercise.get("passage")
                or exercise.get("audio_text")
                or exercise.get("reference_text")
                or ""
            )
    return {
        "kind": kind,
        "hsk_level": row["hsk_level"],
        "title": row["title"],
        "explanation": row["explanation"],
        "prompt": exercise["prompt"],
        "text": text,
        "pinyin": exercise.get("reference_pinyin", ""),
        "options": [option["text"] for option in options],
        "correct_index": correct,
        "feedback": solution["feedback"],
    }


def summary(row):
    return {
        "id": row["id"],
        "revision": row["revision"],
        "kind": row["kind"],
        "hsk_level": row["hsk_level"],
        "title": row["title"],
        "status": row["editorial_status"],
    }


class AdminStudyLessons:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def _require_admin(self, tx, call):
        await self.accounts.require_access(tx, call.identity, admin=True)
        ready = await one(
            tx,
            """SELECT 1 AS ready FROM information_schema.columns
            WHERE table_schema='app' AND table_name='study_lessons'
            AND column_name='editorial_status'""",
        )
        if not ready:
            raise unavailable(
                "CONTENT_UNAVAILABLE",
                "Cần chạy file 202612280001_admin_study_lessons.sql trên database.",
            )

    async def list(self, call: Call) -> Result:
        query = call.query
        limit, offset = query.get("limit", 30), query.get("offset", 0)
        level, kind, status = (
            query.get("hsk_level"),
            query.get("kind"),
            query.get("status"),
        )
        async with self.db.transaction(call.identity) as tx:
            await self._require_admin(tx, call)
            rows = await many(
                tx,
                """SELECT * FROM (
                  SELECT DISTINCT ON (id) id,revision,kind,hsk_level,title,editorial_status
                  FROM app.study_lessons ORDER BY id,revision DESC) latest
                WHERE (%s::smallint IS NULL OR hsk_level=%s)
                AND (%s::text IS NULL OR kind=%s)
                AND CASE WHEN %s::text IS NULL THEN editorial_status<>'archived'
                  ELSE editorial_status=%s END
                AND strpos(lower(title),lower(%s))>0
                ORDER BY hsk_level,title,id OFFSET %s LIMIT %s""",
                (
                    level, level, kind, kind, status, status,
                    query.get("q", "").strip(), offset, limit + 1,
                ),
            )
        return Result(
            200,
            {
                "items": [summary(row) for row in rows[:limit]],
                "next_offset": offset + limit if len(rows) > limit else None,
            },
        )

    @staticmethod
    async def _details(tx, lesson_id, revision=None):
        rows = await many(
            tx,
            "SELECT * FROM app.study_lessons WHERE id=%s ORDER BY revision DESC",
            (lesson_id,),
        )
        selected = next(
            (row for row in rows if revision is None or row["revision"] == revision),
            None,
        )
        if selected is None:
            raise missing()
        return {
            **summary(selected),
            "content": form_of(selected),
            "published_revision": next(
                (row["revision"] for row in rows if row["published"]), None
            ),
            "history": [summary(row) for row in rows],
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
    async def _insert(tx, lesson_id, revision, body):
        exercise, solution = compose(body)
        title = body["title"].strip()
        # Importing the same file twice must not double the lessons.
        same = await one(
            tx,
            """SELECT 1 AS found FROM app.study_lessons l
            WHERE id<>%s AND kind=%s AND hsk_level=%s AND lower(title)=lower(%s)
            AND editorial_status<>'archived' AND NOT EXISTS (
              SELECT 1 FROM app.study_lessons newer
              WHERE newer.id=l.id AND newer.revision>l.revision)
            LIMIT 1""",
            (lesson_id, body["kind"], body["hsk_level"], title),
        )
        if same:
            raise ApiError(
                409,
                "ENTRY_EXISTS",
                f"Đã có bài “{title}” cùng dạng ở HSK {body['hsk_level']}.",
            )
        await tx.execute(
            """INSERT INTO app.study_lessons
            (id,revision,kind,hsk_level,title,explanation,exercise,solution)
            VALUES (%s,%s,%s,%s,%s,%s,%s::jsonb,%s::jsonb)""",
            (
                lesson_id,
                revision,
                body["kind"],
                body["hsk_level"],
                title,
                body["explanation"].strip(),
                json.dumps(exercise, ensure_ascii=False),
                json.dumps(solution, ensure_ascii=False),
            ),
        )

    @staticmethod
    async def _publish(tx, lesson_id, revision, level):
        await tx.execute(
            """UPDATE app.study_lessons SET published=false,editorial_status='withdrawn'
            WHERE id=%s AND published""",
            (lesson_id,),
        )
        used = await one(
            tx,
            "SELECT count(*) AS total FROM app.study_lessons WHERE published AND hsk_level=%s",
            (level,),
        )
        if used["total"] >= MAX_PUBLISHED:
            raise ApiError(
                409,
                "INVALID_STATE",
                f"HSK {level} đã có {MAX_PUBLISHED} bài đang công bố. Hãy thu hồi bớt.",
            )
        await tx.execute(
            """UPDATE app.study_lessons SET editorial_status='published',published=true,
            released_at=clock_timestamp() WHERE id=%s AND revision=%s""",
            (lesson_id, revision),
        )

    async def _write(self, call, change):
        """Run one admin change once, even when the app sends it again."""
        digest = fingerprint(call, call.operation, {**call.path, **call.body})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, call.identity.user_id)
            await self._require_admin(tx, call)
            replay = await AdminPathLessons._replay(tx, call, digest)
            if replay is not None:
                return Result(200, replay, replayed=True)
            await tx.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended('study.lessons',0))"
            )
            response = await change(tx)
            await AdminPathLessons._remember(tx, call, digest, response)
            return Result(200, response)

    async def save(self, call: Call) -> Result:
        lesson_id, body = call.path["lesson_id"], call.body

        async def change(tx):
            latest = await one(
                tx,
                """SELECT revision,kind,editorial_status FROM app.study_lessons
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
            if latest and latest["kind"] != body["content"]["kind"]:
                raise _refuse("Không đổi được dạng của bài đã lưu. Hãy tạo bài mới.")
            if latest and latest["editorial_status"] == "draft":
                await tx.execute(
                    """UPDATE app.study_lessons SET editorial_status='archived'
                    WHERE id=%s AND revision=%s""",
                    (lesson_id, revision),
                )
            await self._insert(tx, lesson_id, revision + 1, body["content"])
            return await self._details(tx, lesson_id)

        return await self._write(call, change)

    async def create_many(self, call: Call) -> Result:
        body = call.body

        async def change(tx):
            created = []
            for number, content in enumerate(body["items"], 1):
                lesson_id = f"lesson-{uuid4()}"
                try:
                    await self._insert(tx, lesson_id, 1, content)
                    if body["publish"]:
                        await self._publish(tx, lesson_id, 1, content["hsk_level"])
                except ApiError as error:
                    error.message = f"Bài thứ {number}: {error.message}"
                    raise
                created.append(lesson_id)
            return {"ids": created}

        return await self._write(call, change)

    async def transition(self, call: Call) -> Result:
        lesson_id, body = call.path["lesson_id"], call.body

        async def change(tx):
            rows = await many(
                tx,
                """SELECT revision,hsk_level,editorial_status FROM app.study_lessons
                WHERE id=%s ORDER BY revision DESC FOR UPDATE""",
                (lesson_id,),
            )
            row = next((r for r in rows if r["revision"] == body["revision"]), None)
            if row is None:
                raise missing()
            previous, target = body["expected_status"], body["status"]
            if (
                row["editorial_status"] != previous
                or (previous, target) not in _ALLOWED
            ):
                raise ApiError(
                    409,
                    "STALE_VERSION",
                    "Trạng thái đã đổi hoặc thao tác không hợp lệ.",
                )
            if target != "withdrawn" and rows[0]["revision"] != body["revision"]:
                raise ApiError(409, "STALE_VERSION", "Chỉ sửa trạng thái bản mới nhất.")
            if target == "published":
                await self._publish(tx, lesson_id, body["revision"], row["hsk_level"])
            else:
                await tx.execute(
                    """UPDATE app.study_lessons SET editorial_status=%s,published=false
                    WHERE id=%s AND revision=%s""",
                    (target, lesson_id, body["revision"]),
                )
            return await self._details(tx, lesson_id, body["revision"])

        return await self._write(call, change)
