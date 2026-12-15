import hashlib
import os
import re
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.core.errors import ApiError, missing, unavailable
from app.core.ports import Call, Result
from app.features.accounts.accounts import Accounts
from app.features.roleplay.roleplay import Roleplay, guard_new_draft
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.postgres import Database, one
from app.infrastructure.storage import BUCKET, ImageStorage


_KIND = {
    "transcribeAudio": ("transcription", 15),
    "submitTurn": ("turn", 45),
    "retryTurnAudio": ("turn_audio", 18),
}


def conversation_models():
    if not os.getenv("GEMINI_API_KEY", "").strip():
        return {}
    setup = {
        key: os.getenv(env, "").strip()
        for key, env in (
            ("transcription", "HANYU_STT_MODEL"),
            ("turn", "HANYU_ROLEPLAY_MODEL"),
            ("turn_audio", "HANYU_TTS_MODEL"),
            ("tts_voice", "HANYU_TTS_VOICE"),
        )
    }
    models = {
        k: v for k, v in setup.items() if re.fullmatch(r"[a-zA-Z0-9_.-]{1,100}", v)
    }
    if "tts_voice" not in models:
        models.pop("turn_audio", None)
    return models


class ConversationJobs:
    def __init__(
        self,
        db: Database,
        accounts: Accounts,
        roleplay: Roleplay,
        storage: ImageStorage,
        models: dict | None,
    ):
        self.db, self.accounts, self.roleplay, self.storage = (
            db,
            accounts,
            roleplay,
            storage,
        )
        self.models = models or {}

    async def create(self, call: Call) -> Result:
        owner, session = call.identity.user_id, call.path["session_id"]
        kind, budget = _KIND[call.operation]
        operation = f"roleplay.{kind}" if kind != "turn_audio" else "roleplay.audio"
        payload = {**call.path, **(call.body or {})}
        audio_id = None
        if call.media is not None:
            payload["sha"] = hashlib.sha256(call.media.data).hexdigest()
            payload["type"] = call.media.content_type
        digest = fingerprint(call, operation, payload)
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            previous = await receipt(tx, call, operation, digest)
            if previous is not None:
                return await self._job(tx, owner, previous, replay=True)
            await self._guard(tx, owner, session, kind)
            model = self.models.get(kind)
            if model is None:
                raise unavailable(
                    "PROVIDER_UNAVAILABLE", "Nhà cung cấp hội thoại chưa cấu hình."
                )
            if call.media is not None:
                audio_id = uuid4()
                path = f"roleplay/{audio_id}"
                await tx.execute(
                    """INSERT INTO app.media_assets
                    (id,owner_id,kind,bucket,object_key,mime_type,size_bytes,sha256,expires_at)
                    VALUES (%s,%s,'roleplay_input',%s,%s,%s,%s,%s,clock_timestamp()+interval '10 minutes')""",
                    (
                        audio_id,
                        owner,
                        BUCKET,
                        path,
                        call.media.content_type,
                        len(call.media.data),
                        payload["sha"],
                    ),
                )
        if audio_id is not None:
            await self.storage.store(path, call.media)
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            previous = await receipt(tx, call, operation, digest)
            if previous is not None:
                return await self._job(tx, owner, previous, replay=True)
            await self._expire_session(tx, owner, session)
            await self._guard(tx, owner, session, kind)
            active = await one(
                tx,
                "SELECT id FROM app.ai_jobs WHERE owner_id=%s AND session_id=%s AND status IN ('queued','processing')",
                (owner, session),
            )
            if kind == 'transcription':
                if active is not None:
                    raise ApiError(409, 'DRAFT_IN_PROGRESS', 'Phiên đang xử lý. Hãy mở lại lượt hiện tại.')
                await guard_new_draft(tx, owner, session, replace_empty_audio=True)
            elif active is not None:
                raise ApiError(409, "TURN_IN_PROGRESS", "Phiên đang có một tác vụ.")
            identifier = uuid4()
            op_id = await write_receipt(tx, call, operation, digest, identifier, "job")
            draft, turn = await self._source(tx, call, kind, session, op_id, audio_id)
            await tx.execute(
                """INSERT INTO app.ai_jobs
                (id,owner_id,operation_id,kind,session_id,draft_id,turn_id,input_media_id,budget_seconds,provider_config)
                VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s)""",
                (
                    identifier,
                    owner,
                    op_id,
                    kind,
                    session,
                    draft,
                    turn,
                    audio_id,
                    budget,
                    Jsonb(
                        {
                            "model": model,
                            "tts_model": self.models.get("turn_audio"),
                            "tts_voice": self.models.get("tts_voice"),
                        }
                    ),
                ),
            )
            return await self._job(tx, owner, identifier)

    async def _guard(self, tx, owner, session, kind):
        row = await self.roleplay._session(tx, owner, session)
        if kind != "turn_audio":
            if row["completed_turns"] >= 8:
                raise ApiError(409, "TURN_LIMIT_REACHED", "Phiên đã đủ tám lượt.")
            if row["status"] != "active":
                raise ApiError(409, "INVALID_STATE", "Phiên đã kết thúc.")

    @staticmethod
    async def _expire_session(tx, owner, session):
        await tx.execute(
            """UPDATE app.ai_jobs SET status='failed',safe_error_code='JOB_TIMEOUT',
            completed_at=clock_timestamp(),lease_token=NULL,locked_until=NULL
            WHERE owner_id=%s AND session_id=%s AND (
              (status='queued' AND queue_deadline<=clock_timestamp())
              OR (status='processing' AND (processing_deadline<=clock_timestamp()
                 OR (execution_attempts>=2 AND locked_until<=clock_timestamp()))))""",
            (owner, session),
        )

    async def _source(self, tx, call, kind, session, op_id, audio_id):
        owner = call.identity.user_id
        if kind == "transcription":
            ready = await one(
                tx,
                """UPDATE app.media_assets SET state='ready',expires_at=clock_timestamp()+interval '7 days',
                    version=version+1 WHERE id=%s AND owner_id=%s AND state='staging' AND expires_at>clock_timestamp() RETURNING id""",
                (audio_id, owner),
            )
            if ready is None:
                raise ApiError(410, "MEDIA_EXPIRED", "Bản thu không còn khả dụng.")
            draft = uuid4()
            await tx.execute(
                """INSERT INTO app.transcription_drafts(id,owner_id,session_id,operation_id,audio_media_id)
                           VALUES (%s,%s,%s,%s,%s)""",
                (draft, owner, session, op_id, audio_id),
            )
            return draft, None
        if kind == "turn":
            draft = await self.roleplay._draft(
                tx, owner, session, call.body["draft_id"]
            )
            if draft["version"] != call.body["expected_draft_version"]:
                raise ApiError(409, "STALE_VERSION", "Bản nháp đã thay đổi.")
            if draft["status"] != "confirmed":
                raise ApiError(
                    409, "DRAFT_NOT_CONFIRMED", "Hãy xác nhận bản nháp trước khi gửi."
                )
            return draft["id"], None
        turn = await one(
            tx,
            "SELECT id,text_version FROM app.roleplay_turns WHERE id=%s AND owner_id=%s AND session_id=%s",
            (call.path["turn_id"], owner, session),
        )
        if turn is None:
            raise missing()
        if turn["text_version"] != call.body["text_version"]:
            raise ApiError(409, "STALE_VERSION", "Nội dung lượt nói đã thay đổi.")
        return None, turn["id"]

    @staticmethod
    async def _job(tx, owner, identifier, *, replay=False):
        row = await one(
            tx,
            "SELECT id,created_at FROM app.ai_jobs WHERE owner_id=%s AND id=%s",
            (owner, identifier),
        )
        if row is None:
            raise ApiError(410, "RESOURCE_GONE", "Tác vụ đã được xóa.")
        return Result(
            202,
            {
                "job_id": str(row["id"]),
                "status": "queued",
                "created_at": row["created_at"].isoformat(),
            },
            replayed=replay,
        )
