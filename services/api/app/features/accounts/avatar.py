import hashlib
from uuid import uuid4

from app.core.errors import ApiError, expired_media
from app.core.ports import Call, Result
from app.features.accounts.accounts import Accounts
from app.features.media.lifecycle import queue_media_removal
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.postgres import Database, one
from app.infrastructure.storage import BUCKET, ImageStorage


class AvatarService:
    def __init__(self, db: Database, accounts: Accounts, storage: ImageStorage):
        self.db = db
        self.accounts = accounts
        self.storage = storage

    async def update_avatar(self, call: Call) -> Result:
        owner, media = call.identity.user_id, call.media
        sha = hashlib.sha256(media.data).hexdigest()
        operation = "profile.avatar"
        digest = fingerprint(
            call, operation, {**call.body, "sha256": sha, "type": media.content_type}
        )
        identifier = uuid4()
        object_key = f"avatars/{identifier}"
        expected = call.body["expected_version"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            profile = await self.accounts._profile(tx, owner)
            if prior is not None:
                return Result(200, profile, replayed=True)
            if profile["version"] != expected:
                raise ApiError(409, "STALE_VERSION", "Hồ sơ đã thay đổi. Hãy tải lại.")
            await tx.execute(
                """INSERT INTO app.media_assets
                (id,owner_id,kind,bucket,object_key,mime_type,size_bytes,sha256,expires_at)
                VALUES (%s,%s,'avatar',%s,%s,%s,%s,%s,clock_timestamp() + interval '10 minutes')""",
                (
                    identifier,
                    owner,
                    BUCKET,
                    object_key,
                    media.content_type,
                    len(media.data),
                    sha,
                ),
            )
        await self.storage.store(object_key, media)
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            profile = await self.accounts._profile(tx, owner)
            if prior is not None:
                return Result(200, profile, replayed=True)
            if profile["version"] != expected:
                raise ApiError(409, "STALE_VERSION", "Hồ sơ đã thay đổi. Hãy tải lại.")
            stage = await one(
                tx,
                """UPDATE app.media_assets SET state='ready',expires_at=NULL,version=version+1
                WHERE owner_id=%s AND id=%s AND state='staging' AND expires_at>clock_timestamp()
                RETURNING id""",
                (owner, identifier),
            )
            if stage is None:
                raise expired_media()
            await tx.execute(
                """UPDATE app.profiles SET avatar_media_id=%s,version=version+1,updated_at=clock_timestamp()
                WHERE owner_id=%s AND id=%s""",
                (identifier, owner, owner),
            )
            if profile["avatar_media_id"] is not None:
                await queue_media_removal(tx, owner, profile["avatar_media_id"])
            await write_receipt(tx, call, operation, digest, owner, "profile")
            return Result(200, await self.accounts._profile(tx, owner))
