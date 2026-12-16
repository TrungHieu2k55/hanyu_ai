import hashlib
from uuid import UUID, uuid4

from psycopg.types.json import Jsonb
from starlette.concurrency import run_in_threadpool

from app.core.errors import ApiError, expired_media, invalid_input, not_found
from app.core.ports import Call, Result
from app.features.accounts.accounts import Accounts
from app.features.jobs.service import expire_jobs, job_row
from app.features.media.lifecycle import queue_media_removal
from app.features.ocr.ocr_results import insert_tokens, token_page
from app.features.ocr.ocr_text import OcrLine, make_tokens
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.pagination import cursor_page
from app.infrastructure.postgres import Database, many, one
from app.infrastructure.storage import BUCKET, ImageStorage


SCAN_COLUMNS = """
s.id, s.status, s.image_media_id, s.raw_text, s.current_revision, s.version, s.created_at,
r.text AS corrected_text,
CASE
  WHEN m.state = 'deleted' THEN 'deleted'
  WHEN m.state = 'delete_pending' OR m.expires_at <= clock_timestamp() THEN 'expired'
  WHEN m.state = 'ready' THEN 'ready'
  ELSE 'unavailable'
END AS image_state
"""
SCAN_TABLES = """
FROM app.ocr_scans s
LEFT JOIN app.media_assets m ON m.id = s.image_media_id AND m.owner_id = s.owner_id
LEFT JOIN app.ocr_revisions r ON r.owner_id = s.owner_id AND r.scan_id = s.id
  AND r.revision = s.current_revision
"""


def scan_summary(row: dict) -> dict:
    text = row["corrected_text"]
    return {
        "id": str(row["id"]),
        "status": row["status"],
        "text_preview": text[:200] if text else None,
        "image_state": row["image_state"],
        "revision": row["current_revision"],
        "version": row["version"],
        "created_at": row["created_at"].isoformat(),
    }


class OcrService:
    def __init__(
        self,
        db: Database,
        accounts: Accounts,
        storage: ImageStorage,
        models: dict[str, str],
    ):
        self.db = db
        self.accounts = accounts
        self.storage = storage
        self.models = models.copy()

    @staticmethod
    async def _check_ocr_quota(tx, user: UUID) -> None:
        row = await one(
            tx,
            """
            SELECT count(*) AS total FROM app.operations
            WHERE owner_id = %s AND operation = 'ocr.create'
              AND created_at > clock_timestamp() - interval '1 minute'
            """,
            (user,),
        )
        if row["total"] >= 5:
            raise ApiError(
                429, "QUOTA_EXCEEDED", "Đã đủ lượt OCR trong phút này.", retryable=True
            )

    async def create(self, call: Call) -> Result:
        assert call.media is not None and call.idempotency_key is not None
        user = call.identity.user_id
        media = call.media
        sha = hashlib.sha256(media.data).hexdigest()
        fingerprint = hashlib.sha256(
            f"ocr.create\n{user}\n{media.content_type}\n{sha}".encode()
        ).hexdigest()
        media_id = uuid4()
        object_key = f"ocr/{media_id}"
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            existing = await receipt(tx, call, "ocr.create", fingerprint)
            if existing is not None:
                return await self._created_response(tx, user, existing)
            await self._check_ocr_quota(tx, user)
            await tx.execute(
                """
                INSERT INTO app.media_assets (id, owner_id, scope, kind, bucket, object_key,
                                              mime_type, size_bytes, sha256, expires_at)
                VALUES (%s, %s, 'personal', 'ocr_image', %s, %s, %s, %s, %s,
                        clock_timestamp() + interval '10 minutes')
                """,
                (
                    media_id,
                    user,
                    BUCKET,
                    object_key,
                    media.content_type,
                    len(media.data),
                    sha,
                ),
            )

        await self.storage.store(object_key, media)
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, user)
            await self.accounts.require_access(tx, call.identity)
            existing = await receipt(tx, call, "ocr.create", fingerprint)
            if existing is not None:
                return await self._created_response(tx, user, existing)
            await self._check_ocr_quota(tx, user)
            stage = await one(
                tx,
                """
                UPDATE app.media_assets SET state = 'ready', version = version + 1,
                                            expires_at = clock_timestamp() + interval '7 days'
                WHERE id = %s AND owner_id = %s AND state = 'staging' AND expires_at > clock_timestamp()
                RETURNING id
                """,
                (media_id, user),
            )
            if stage is None:
                raise expired_media()
            job_id = uuid4()
            receipt_id = await write_receipt(
                tx, call, "ocr.create", fingerprint, job_id
            )
            scan = await one(
                tx,
                """
                INSERT INTO app.ocr_scans (owner_id, operation_id, image_media_id)
                VALUES (%s, %s, %s) RETURNING id
                """,
                (user, receipt_id, media_id),
            )
            job = await one(
                tx,
                """
                INSERT INTO app.ai_jobs (id, owner_id, operation_id, kind, scan_id, provider_config)
                VALUES (%s, %s, %s, 'ocr', %s, %s) RETURNING created_at
                """,
                (job_id, user, receipt_id, scan["id"], Jsonb(self.models)),
            )
        return Result(
            202,
            {
                "job_id": str(job_id),
                "status": "queued",
                "created_at": job["created_at"].isoformat(),
            },
        )

    async def _created_response(self, tx, owner: UUID, id_: UUID) -> Result:
        row = await job_row(tx, owner, id_)
        if row is None:
            raise ApiError(410, "RESOURCE_GONE", "Tác vụ đã được xóa.")
        return Result(
            202,
            {
                "job_id": str(id_),
                "status": "queued",
                "created_at": row["created_at"].isoformat(),
            },
            replayed=True,
        )


    async def list_scans(self, call: Call) -> Result:
        user = call.identity.user_id
        scope = f"scans:{user}"
        date, id_ = self.db.read_cursor(scope, call.query.get("cursor"))
        limit = call.query["limit"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            await expire_jobs(tx, user)
            rows = await many(
                tx,
                f"""
                SELECT {SCAN_COLUMNS} {SCAN_TABLES}
                WHERE s.owner_id = %(owner)s AND (%(date)s::timestamptz IS NULL
                    OR (s.created_at, s.id) < (%(date)s::timestamptz, %(id)s::uuid))
                ORDER BY s.created_at DESC, s.id DESC LIMIT %(limit)s
                """,
                {"owner": user, "date": date, "id": id_, "limit": limit + 1},
            )
        return cursor_page(self.db, rows, scope, limit, scan_summary)


    async def _scan_row(self, tx, owner: UUID, scan: UUID) -> dict:
        row = await one(
            tx,
            f"""
            SELECT {SCAN_COLUMNS} {SCAN_TABLES} WHERE s.owner_id = %s AND s.id = %s
            """,
            (owner, scan),
        )
        if row is None:
            raise not_found()
        return row

    @staticmethod
    async def _revision(tx, owner: UUID, scan: UUID, revision: int) -> dict | None:
        if revision > 2147483647:
            return None
        return await one(
            tx,
            """
            SELECT id, revision, text FROM app.ocr_revisions
            WHERE owner_id = %s AND scan_id = %s AND revision = %s
            """,
            (owner, scan, revision),
        )

    async def _scan_details(
        self, tx, owner, row, *, revision=None, version=None
    ) -> dict:
        if revision is None and row["status"] == "completed":
            revision = await self._revision(
                tx, owner, row["id"], row["current_revision"]
            )
        tokens = {"items": [], "next_cursor": None}
        if revision is not None:
            tokens = await token_page(tx, self.db, owner, row["id"], revision)
        summary = scan_summary(row)
        summary.pop("text_preview")
        if revision is not None:
            summary["revision"] = revision["revision"]
        if version is not None:
            summary["version"] = version
        return {
            **summary,
            "image_media_id": str(row["image_media_id"])
            if row["image_media_id"]
            else None,
            "raw_text": row["raw_text"],
            "corrected_text": revision["text"] if revision is not None else None,
            "tokens": tokens["items"],
            "tokens_next_cursor": tokens["next_cursor"],
            "revision_id": str(revision["id"]) if revision is not None else None,
        }

    async def get_scan(self, call: Call) -> Result:
        user, scan = call.identity.user_id, UUID(call.path["scan_id"])
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            await expire_jobs(tx, user)
            row = await self._scan_row(tx, user, scan)
            return Result(200, await self._scan_details(tx, user, row))

    async def list_scan_tokens(self, call: Call) -> Result:
        user, scan = call.identity.user_id, UUID(call.path["scan_id"])
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            row = await self._scan_row(tx, user, scan)
            if row["status"] != "completed":
                raise ApiError(409, "RESULT_NOT_READY", "Scan chưa có kết quả để tra.")
            revision = await self._revision(tx, user, scan, call.query["revision"])
            if revision is None:
                raise not_found()
            return Result(
                200,
                await token_page(
                    tx,
                    self.db,
                    user,
                    scan,
                    revision,
                    call.query["limit"],
                    call.query.get("cursor"),
                ),
            )

    async def edit_scan(self, call: Call) -> Result:
        assert call.body is not None and call.idempotency_key is not None
        user, scan = call.identity.user_id, UUID(call.path["scan_id"])
        text, expected = call.body["text"], int(call.body["expected_version"])
        try:
            if "\0" in text:
                raise ValueError("invalid codepoint")
            text_hash = hashlib.sha256(text.encode()).hexdigest()
        except ValueError as exc:
            raise invalid_input() from exc
        fingerprint = hashlib.sha256(
            f"ocr.edit\n{user}\n{scan}\n{expected}\n{text_hash}".encode()
        ).hexdigest()
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, user)
            await self.accounts.require_access(tx, call.identity)
            previous = await receipt(tx, call, "ocr.edit", fingerprint)
            row = await self._scan_row(tx, user, scan)
            if previous is not None:
                revision = await one(
                    tx,
                    """
                    SELECT id, revision, text FROM app.ocr_revisions
                    WHERE id = %s AND scan_id = %s AND owner_id = %s
                    """,
                    (previous, scan, user),
                )
                if revision is None:
                    raise ApiError(410, "RESOURCE_GONE", "Bản sửa đã được xóa.")
                snapshot = await self._scan_details(
                    tx, user, row, revision=revision, version=expected + 1
                )
                return Result(200, snapshot, replayed=True)
            if row["status"] != "completed":
                raise ApiError(409, "RESULT_NOT_READY", "Scan chưa có kết quả để sửa.")
            if row["version"] != expected:
                raise ApiError(
                    409,
                    "STALE_VERSION",
                    "Kết quả đã thay đổi. Hãy tải lại trước khi sửa.",
                )
            revision = await one(
                tx,
                """
                INSERT INTO app.ocr_revisions (owner_id, scan_id, revision, text, text_hash, origin)
                VALUES (%s, %s, %s, %s, %s, 'user') RETURNING id, revision, text
                """,
                (user, scan, row["current_revision"] + 1, text, text_hash),
            )
            lexicon = {
                row["hanzi"]
                for row in await many(tx, "SELECT hanzi FROM app_private.ocr_lexicon()")
            }
            await insert_tokens(
                tx,
                user,
                revision["id"],
                await run_in_threadpool(make_tokens, [OcrLine(text)], lexicon),
            )
            await tx.execute(
                """
                UPDATE app.ocr_scans SET current_revision = %s, version = version + 1
                WHERE id = %s AND owner_id = %s
                """,
                (revision["revision"], scan, user),
            )
            await write_receipt(
                tx, call, "ocr.edit", fingerprint, revision["id"], "ocr_revision"
            )
            return Result(
                200,
                await self._scan_details(
                    tx,
                    user,
                    row,
                    revision=revision,
                    version=expected + 1,
                ),
            )


    async def delete_scan(self, call: Call) -> Result:
        owner, scan = call.identity.user_id, call.path["scan_id"]
        operation = "ocr.delete"
        digest = fingerprint(call, operation, {**call.path, **call.query})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                return Result(204, replayed=True)
            # The worker takes the job lock before committing scan results.
            await tx.execute(
                "SELECT id FROM app.ai_jobs WHERE owner_id = %s AND scan_id = %s FOR UPDATE",
                (owner, scan),
            )
            row = await self._scan_row(tx, owner, scan)
            if row["version"] != call.query["expected_version"]:
                raise ApiError(
                    409, "STALE_VERSION", "Lượt quét đã thay đổi. Hãy tải lại."
                )
            await queue_media_removal(tx, owner, row["image_media_id"])
            await tx.execute(
                "DELETE FROM app.ai_jobs WHERE owner_id = %s AND scan_id = %s",
                (owner, scan),
            )
            await tx.execute(
                """DELETE FROM app.ocr_tokens WHERE owner_id = %s AND revision_id IN (
                SELECT id FROM app.ocr_revisions WHERE owner_id = %s AND scan_id = %s)""",
                (owner, owner, scan),
            )
            await tx.execute(
                "DELETE FROM app.ocr_revisions WHERE owner_id = %s AND scan_id = %s",
                (owner, scan),
            )
            await tx.execute(
                "DELETE FROM app.ocr_scans WHERE owner_id = %s AND id = %s",
                (owner, scan),
            )
            await write_receipt(tx, call, operation, digest, row["id"], "ocr_scan")
        return Result(204)
