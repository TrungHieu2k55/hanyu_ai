from datetime import UTC, datetime, timedelta
from uuid import UUID

from app.core.errors import ApiError, expired_media, not_found, unavailable
from app.core.ports import Call, Result
from app.features.accounts.accounts import Accounts
from app.features.jobs.service import expire_jobs
from app.features.media.lifecycle import queue_media_removal
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.postgres import Database, one
from app.infrastructure.storage import BUCKET, ImageStorage


class MediaService:
    def __init__(
        self,
        db: Database,
        accounts: Accounts,
        storage: ImageStorage,
        learning_storage: ImageStorage | None,
    ):
        self.db = db
        self.accounts = accounts
        self.storage = storage
        self.learning_storage = learning_storage

    async def delete_media(self, call: Call) -> Result:
        owner, media = call.identity.user_id, call.path["media_id"]
        operation = "media.delete"
        digest = fingerprint(call, operation, call.path)
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            row = await one(
                tx,
                """SELECT id, state, kind FROM app.media_assets WHERE id = %s
                                   AND owner_id = %s AND scope = 'personal'""",
                (media, owner),
            )
            if row is None:
                raise not_found()
            linked = await one(
                tx,
                "SELECT id FROM app.profiles WHERE owner_id=%s AND avatar_media_id=%s",
                (owner, media),
            )
            if linked is not None:
                raise ApiError(
                    409, "RESOURCE_IN_USE", "Hãy gỡ liên kết của tệp trước khi xóa."
                )
            if prior is None:
                await expire_jobs(tx, owner)
                active = await one(
                    tx,
                    """SELECT j.id FROM app.ai_jobs j
                    JOIN app.ocr_scans s ON s.id = j.scan_id AND s.owner_id = j.owner_id
                    WHERE s.image_media_id = %s AND j.owner_id = %s AND j.status IN ('queued','processing')
                    LIMIT 1 FOR UPDATE OF j""",
                    (media, owner),
                )
                if active is None:
                    active = await one(
                        tx,
                        """SELECT id FROM app.ai_jobs WHERE owner_id=%s AND input_media_id=%s
                        AND status IN ('queued','processing') FOR UPDATE""",
                        (owner, media),
                    )
                if active is not None:
                    raise ApiError(
                        409, "RESOURCE_IN_USE", "Tác vụ OCR đang sử dụng ảnh này."
                    )
                await queue_media_removal(tx, owner, row["id"])
                await write_receipt(tx, call, operation, digest, row["id"], "media")
            current = await one(
                tx,
                "SELECT state FROM app.media_assets WHERE id = %s AND owner_id = %s",
                (media, owner),
            )
        return Result(
            202,
            {"media_id": str(row["id"]), "state": current["state"]},
            replayed=prior is not None,
        )

    async def preview_exam_audio(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=True)
            row = await one(
                tx,
                """SELECT m.id, m.object_key FROM app.learning_audio m
                   LEFT JOIN app.admin_media_uploads u ON u.id=m.id
                   WHERE m.id=%s AND (u.id IS NULL OR u.state='ready')""",
                (call.path["media_id"],),
            )
        if row is None:
            raise not_found()
        if self.learning_storage is None:
            raise unavailable("CONTENT_UNAVAILABLE", "Kho audio học liệu chưa được cấu hình.")
        ttl = 300
        url = await self.learning_storage.sign(row["object_key"], ttl)
        return Result(200, {
            "media_id": str(row["id"]),
            "url": url,
            "expires_at": (datetime.now(UTC) + timedelta(seconds=ttl)).isoformat(),
        })

    async def sign_media(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            row = await one(
                tx,
                """
                SELECT id, object_key, expires_at, state FROM app.media_assets m
                WHERE m.id = %s AND m.owner_id = %s AND m.bucket = %s AND (
                    (m.kind = 'ocr_image' AND EXISTS (
                        SELECT FROM app.ocr_scans s WHERE s.image_media_id = m.id AND s.owner_id = m.owner_id))
                    OR (m.kind = 'avatar' AND EXISTS (
                        SELECT FROM app.profiles p WHERE p.avatar_media_id = m.id AND p.owner_id = m.owner_id))
                    OR (m.kind='roleplay_input' AND EXISTS (
                        SELECT FROM app.transcription_drafts d WHERE d.audio_media_id=m.id AND d.owner_id=m.owner_id))
                    OR (m.kind='roleplay_audio' AND EXISTS (
                        SELECT FROM app.roleplay_turns t WHERE t.audio_media_id=m.id AND t.owner_id=m.owner_id))
                  )
                """,
                (UUID(call.path["media_id"]), call.identity.user_id, BUCKET),
            )
            audio = None
            if row is None and self.learning_storage is not None:
                audio = await one(
                    tx,
                    """SELECT m.id, m.object_key FROM app.learning_audio m
                       WHERE m.id = %s AND EXISTS (
                         SELECT FROM app.questions q JOIN app.test_attempts a
                           ON a.test_revision_id = q.test_revision_id
                         WHERE a.owner_id = %s AND a.status <> 'legacy_unverified'
                           AND q.audio_media_id = m.id
                       )""",
                    (call.path["media_id"], call.identity.user_id),
                )
        if audio is not None:
            now = datetime.now(UTC)
            url = await self.learning_storage.sign(audio["object_key"], 300)
            return Result(
                200,
                {
                    "media_id": str(audio["id"]),
                    "url": url,
                    "expires_at": (now + timedelta(seconds=300)).isoformat(),
                },
            )
        if row is None:
            raise not_found()
        now = datetime.now(UTC)
        ttl = (
            min(300, int((row["expires_at"] - now).total_seconds()))
            if row["expires_at"]
            else 300
        )
        if row["state"] != "ready" or ttl <= 0:
            raise expired_media()
        url = await self.storage.sign(row["object_key"], ttl)
        return Result(
            200,
            {
                "media_id": str(row["id"]),
                "url": url,
                "expires_at": (now + timedelta(seconds=ttl)).isoformat(),
            },
        )
