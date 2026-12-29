"""Account-scoped self-practice drafts and mistake snapshots."""

import json
import hashlib
from app.core.contract import validator
from datetime import datetime, timedelta, timezone

from app.core.errors import ApiError, unavailable
from app.core.ports import Call, Result
from app.infrastructure.operations import lock_owner
from app.infrastructure.postgres import many, one


def state_dto(row):
    return {
        "key": row["state_key"],
        "payload": row["payload"],
        "at": row["client_updated_at"].isoformat(),
    }


def mistake_key(payload):
    parts = [
        payload["kind"], payload["word"]["entry_id"],
        payload["word"]["hanzi"], payload["correct"],
    ]
    if "lesson_revision" in payload:
        parts.append(payload["lesson_revision"])
    identity = json.dumps(parts, ensure_ascii=False, separators=(",", ":"))
    return hashlib.sha256(identity.encode()).hexdigest()


async def save_assessment_mistakes(tx, owner, assessment, words, at):
    """Called inside the locked submit transaction, never on a receipt replay."""
    wrong = [q for q in assessment["items"] if q["correct"] != q["selected"]]
    if not wrong:
        return
    ready = await one(tx, "SELECT to_regclass('app.vocabulary_practice_state') IS NOT NULL AS ready")
    if not ready["ready"]:
        return  # Pre-sync installations can still retrieve their original assessment.
    by_id = {word["entry_id"]: word for word in words}
    schema = validator({"$ref": "#/components/schemas/PracticeMistakePayload"})
    for item in wrong:
        payload = {
            "lesson_revision": f"{assessment['lesson_id']}:v{assessment['revision']}",
            "kind": "fill" if item.get("kind") == "fill" else "meaning",
            "word": by_id[item["entry_id"]],
            "options": item["options"],
            "chosen": item["options"][item["selected"]],
            "correct": item["options"][item["correct"]],
            "at": at.isoformat(),
            "resolved": False,
        }
        if not schema.is_valid(payload):
            raise ApiError(400, "INVALID_INPUT", "Không thể lưu câu sai của bài học này.")
        await tx.execute(
            """INSERT INTO app.vocabulary_practice_state(owner_id,kind,state_key,payload,client_updated_at)
               VALUES (%s,'mistake',%s,%s::jsonb,%s)
               ON CONFLICT(owner_id,kind,state_key) DO UPDATE SET
                 payload=EXCLUDED.payload,client_updated_at=EXCLUDED.client_updated_at,
                 updated_at=clock_timestamp()
               WHERE app.vocabulary_practice_state.client_updated_at < EXCLUDED.client_updated_at""",
            (owner, mistake_key(payload), json.dumps(payload,ensure_ascii=False), at),
        )


class PracticeSync:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def _access(self, tx, call):
        await self.accounts.require_access(tx, call.identity)
        ready = await one(
            tx,
            "SELECT to_regclass('app.vocabulary_practice_state') IS NOT NULL AS ready",
        )
        if not ready["ready"]:
            raise unavailable(
                "CONTENT_UNAVAILABLE", "Chưa bật đồng bộ luyện từ trên máy chủ."
            )

    async def list(self, call: Call) -> Result:
        owner, kind = call.identity.user_id, call.path["kind"]
        limit, offset = call.query.get("limit", 100), call.query.get("offset", 0)
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            rows = await many(
                tx,
                """SELECT state_key,payload,client_updated_at
                  FROM app.vocabulary_practice_state WHERE owner_id=%s AND kind=%s
                  ORDER BY state_key OFFSET %s LIMIT %s""",
                (owner, kind, offset, limit + 1),
            )
        return Result(
            200,
            {
                "items": [state_dto(row) for row in rows[:limit]],
                "next_offset": offset + limit if len(rows) > limit else None,
            },
        )

    async def get(self, call: Call) -> Result:
        owner, kind, key = (
            call.identity.user_id,
            call.path["kind"],
            call.path["state_key"],
        )
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            row = await one(
                tx,
                """SELECT state_key,payload,client_updated_at
                  FROM app.vocabulary_practice_state WHERE owner_id=%s AND kind=%s AND state_key=%s""",
                (owner, kind, key),
            )
        return Result(200, {"state": state_dto(row) if row else None})

    async def put(self, call: Call) -> Result:
        owner, kind, key = (
            call.identity.user_id,
            call.path["kind"],
            call.path["state_key"],
        )
        payload, at = call.body["payload"], datetime.fromisoformat(call.body["at"])
        if at.tzinfo is None or at > datetime.now(timezone.utc) + timedelta(minutes=5):
            raise ApiError(
                400, "INVALID_INPUT", "Thời gian trên thiết bị không hợp lệ."
            )
        schema = {
            "$ref": "#/components/schemas/PracticeMistakePayload"
            if kind == "mistake"
            else "#/components/schemas/PracticeSessionPayload"
        }
        if not validator(schema).is_valid(payload):
            raise ApiError(
                400, "INVALID_INPUT", "Dữ liệu luyện từ không đúng định dạng."
            )
        if kind == "mistake":
            if datetime.fromisoformat(payload["at"]) != at:
                raise ApiError(
                    400,
                    "INVALID_INPUT",
                    "Thời gian câu sai không khớp dữ liệu đồng bộ.",
                )
            if mistake_key(payload) != key:
                raise ApiError(400, "INVALID_INPUT", "Mã câu sai không khớp dữ liệu.")
        packed = json.dumps(payload, ensure_ascii=False)
        if len(packed.encode()) > 60000:
            raise ApiError(400, "INVALID_INPUT", "Bản luyện quá lớn.")
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            await lock_owner(tx, owner)
            old = await one(
                tx,
                """SELECT state_key,payload,client_updated_at FROM app.vocabulary_practice_state
                  WHERE owner_id=%s AND kind=%s AND state_key=%s""",
                (owner, kind, key),
            )
            if old and old["client_updated_at"] == at and old["payload"] != payload:
                raise ApiError(
                    409, "STALE_VERSION", "Có hai bản luyện khác nhau cùng thời điểm."
                )
            if old and old["client_updated_at"] >= at:
                return Result(200, state_dto(old), replayed=True)
            if old is None:
                total = await one(
                    tx,
                    "SELECT count(*) AS total FROM app.vocabulary_practice_state WHERE owner_id=%s AND kind=%s",
                    (owner, kind),
                )
                if total["total"] >= 5000:
                    raise unavailable(
                        "CONTENT_UNAVAILABLE", "Bộ lưu luyện từ đã đạt giới hạn."
                    )
            row = await one(
                tx,
                """INSERT INTO app.vocabulary_practice_state(owner_id,kind,state_key,payload,client_updated_at)
                VALUES (%s,%s,%s,%s::jsonb,%s)
                ON CONFLICT(owner_id,kind,state_key) DO UPDATE SET payload=EXCLUDED.payload,
                    client_updated_at=EXCLUDED.client_updated_at,updated_at=clock_timestamp()
                RETURNING state_key,payload,client_updated_at""",
                (owner, kind, key, packed, at),
            )
        return Result(200, state_dto(row))
