import base64
import hashlib
import io
import os
from datetime import UTC, datetime, timedelta
from uuid import uuid4

from PIL import Image, ImageOps
from psycopg.types.json import Jsonb
from starlette.concurrency import run_in_threadpool

from app.core.errors import ApiError, invalid_input, missing, unavailable
from app.core.media import MIB, too_large
from app.core.ports import Media, Result
from app.core.validation import clean_text
from app.infrastructure.operations import lock_owner
from app.infrastructure.postgres import one


def image_writes_enabled():
    return os.getenv("HANYU_ENABLE_LEARNING_IMAGE_WRITES", "1") != "0"


def normalize_image(media):
    with Image.open(io.BytesIO(media.data)) as image:
        if max(image.size) > 4096:
            raise invalid_input()
        oriented = ImageOps.exif_transpose(image)
        pixels = oriented.convert(
            "RGBA"
            if "A" in oriented.getbands() or "transparency" in oriented.info
            else "RGB"
        )
        pixels.info.clear()
        buffer = io.BytesIO()
        pixels.save(buffer, format="WEBP", quality=85)
        data = buffer.getvalue()
        if len(data) > 5 * MIB:
            raise too_large()
        return Media(data=data, content_type="image/webp"), pixels.width, pixels.height


def public_illustration(value):
    return {k: value[k] for k in ("media_id", "alt")} if value else None


async def edition_illustration(tx, value):
    if value is None:
        return None
    alt, source = clean_text(value["alt"]), clean_text(value["source"])
    if not alt or not source:
        raise invalid_input()
    image = await one(
        tx,
        "SELECT id, state FROM app.learning_images WHERE id=%s FOR UPDATE",
        (value["media_id"],),
    )
    if not image or image["state"] != "ready":
        raise missing()
    await tx.execute(
        "UPDATE app.learning_images SET expires_at=greatest(expires_at, clock_timestamp()+interval '1 hour') WHERE id=%s",
        (image["id"],),
    )
    return Jsonb({"media_id": str(image["id"]), "alt": alt, "source": source})


class LearningImages:
    def __init__(self, db, accounts, storage):
        self.db, self.accounts, self.storage = db, accounts, storage

    def _storage(self):
        if self.storage is None:
            raise unavailable(
                "CONTENT_UNAVAILABLE", "Kho ảnh học liệu chưa được cấu hình."
            )
        return self.storage

    async def upload(self, call):
        if not image_writes_enabled():
            raise unavailable("CONTENT_UNAVAILABLE", "Tạm dừng tải ảnh học liệu.")
        storage = self._storage()
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=True)
        raw = call.media
        digest = hashlib.sha256(raw.data).hexdigest()
        normalized, width, height = await run_in_threadpool(normalize_image, raw)
        owner = call.identity.user_id
        try:
            retention = int(os.getenv("HANYU_LEARNING_IMAGE_RETENTION_HOURS", "168"))
        except ValueError:
            retention = 0
        if not 1 <= retention <= 720:
            raise unavailable(
                "CONTENT_UNAVAILABLE",
                "Thời hạn giữ ảnh học liệu chưa được cấu hình đúng.",
            )
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity, admin=True)
            row = await one(
                tx,
                "SELECT * FROM app.learning_images WHERE owner_id=%s AND operation_id=%s FOR UPDATE",
                (owner, call.idempotency_key),
            )
            if row:
                if row["fingerprint"] != digest:
                    raise ApiError(
                        409, "IDEMPOTENCY_CONFLICT", "Yêu cầu này đã dùng cho ảnh khác."
                    )
                if row["state"] == "ready":
                    return self._uploaded(row, replayed=True)
                if row["state"] != "staging":
                    raise ApiError(410, "RESOURCE_GONE", "Phiên tải ảnh đã hết hạn.")
            else:
                identifier = uuid4()
                row = await one(
                    tx,
                    """INSERT INTO app.learning_images
                    (id, owner_id, operation_id, fingerprint, object_key, mime_type, byte_size, width, height, expires_at)
                    VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,clock_timestamp()+interval '1 hour') RETURNING *""",
                    (
                        identifier,
                        owner,
                        call.idempotency_key,
                        digest,
                        f"illustrations/{identifier}.webp",
                        normalized.content_type,
                        len(normalized.data),
                        width,
                        height,
                    ),
                )
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=True)
            row = await one(
                tx,
                "SELECT * FROM app.learning_images WHERE id=%s FOR UPDATE",
                (row["id"],),
            )
            if row["state"] == "ready":
                return self._uploaded(row, replayed=True)
            if row["state"] != "staging":
                raise ApiError(410, "RESOURCE_GONE", "Phiên tải ảnh đã hết hạn.")
            try:
                await storage.store(row["object_key"], normalized)
            except ApiError as error:
                # A retry may follow a successful storage write whose database commit failed.
                try:
                    existing = await storage.fetch(row["object_key"])
                except ApiError:
                    raise error from None
                if existing != normalized.data:
                    raise error
            saved = await one(
                tx,
                """UPDATE app.learning_images SET state='ready',
                expires_at=clock_timestamp()+%s WHERE id=%s
                RETURNING id, width, height""",
                (timedelta(hours=retention), row["id"]),
            )
            return self._uploaded(saved)

    @staticmethod
    def _uploaded(row, *, replayed=False):
        return Result(
            200,
            {
                "media_id": str(row["id"]),
                "width": row["width"],
                "height": row["height"],
            },
            replayed=replayed,
        )

    async def admin_preview(self, call):
        return await self._link(call, admin=True)

    async def learner_link(self, call):
        return await self._link(call, admin=False)

    async def learner_offline(self, call):
        row = await self._authorized_image(call, admin=False)
        data = await self._storage().fetch(row["object_key"])
        if len(data) > 5 * MIB or len(data) != row["byte_size"]:
            raise unavailable("CONTENT_UNAVAILABLE", "Ảnh học liệu không còn hợp lệ.")
        return Result(
            200,
            {
                "data": base64.b64encode(data).decode("ascii"),
                "sha256": hashlib.sha256(data).hexdigest(),
                "mime": row["mime_type"],
            },
        )

    async def _authorized_image(self, call, *, admin):
        image_id = call.path["media_id"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=admin)
            scope = ""
            params = (image_id,)
            if not admin:
                scope = """AND (
                    EXISTS (SELECT FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
                            WHERE v.archived_at IS NULL AND r.status='published' AND r.illustration_id=m.id)
                    OR EXISTS (SELECT FROM app.scenarios s JOIN app.scenario_revisions r ON r.id=s.published_revision_id
                               WHERE s.archived_at IS NULL AND r.status='published' AND r.illustration_id=m.id)
                    OR EXISTS (SELECT FROM app.test_attempts a JOIN app.questions q ON q.test_revision_id=a.test_revision_id
                               WHERE a.owner_id=%s AND a.status != 'legacy_unverified' AND q.illustration_id=m.id)
                    OR EXISTS (SELECT FROM app.review_session_items c WHERE c.owner_id=%s
                               AND c.revealed_at IS NOT NULL AND c.content_snapshot->'illustration'->>'media_id'=m.id::text)
                    OR EXISTS (SELECT FROM app.roleplay_sessions s WHERE s.owner_id=%s
                               AND s.scenario_snapshot->'illustration'->>'media_id'=m.id::text)
                )"""
                params += (call.identity.user_id,) * 3
            row = await one(
                tx,
                "SELECT object_key,byte_size,mime_type FROM app.learning_images m WHERE m.id=%s AND m.state='ready' "
                + scope,
                params,
            )
        if row is None:
            raise missing()
        return row

    async def _link(self, call, *, admin):
        row = await self._authorized_image(call, admin=admin)
        image_id = call.path["media_id"]
        ttl = 300
        url = await self._storage().sign(row["object_key"], ttl)
        return Result(
            200,
            {
                "media_id": str(image_id),
                "url": url,
                "expires_at": (datetime.now(UTC) + timedelta(seconds=ttl)).isoformat(),
            },
        )
