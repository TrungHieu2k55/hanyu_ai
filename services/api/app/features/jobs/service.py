import hashlib
from uuid import UUID

from app.core.errors import ApiError, not_found
from app.core.ports import Call, Result
from app.features.accounts.accounts import Accounts
from app.infrastructure.operations import lock_owner, receipt, write_receipt
from app.infrastructure.pagination import cursor_page
from app.infrastructure.postgres import Database, many, one


ACTIVE = {"queued", "processing"}


JOB_COLUMNS = """
id, scan_id, session_id, draft_id, turn_id, status, kind, created_at, queue_deadline, processing_deadline, warnings, safe_error_code
"""


def job_dto(row: dict, request_id: str) -> dict:
    return {
        "job_id": str(row["id"]),
        "kind": row["kind"],
        "status": row["status"],
        "created_at": row["created_at"].isoformat(),
        "queue_deadline": row["queue_deadline"].isoformat(),
        "processing_deadline": (
            row["processing_deadline"].isoformat()
            if row["processing_deadline"]
            else None
        ),
        "target": {
            field: str(row[field]) if row.get(field) else None
            for field in ("scan_id", "session_id", "draft_id", "turn_id")
        },
        "warnings": row["warnings"],
        "error": {
            "code": row["safe_error_code"],
            "message": "Tác vụ đã vượt thời gian xử lý."
            if row["safe_error_code"] == "JOB_TIMEOUT"
            else "Tác vụ không hoàn tất.",
            "retryable": row["safe_error_code"]
            in {"JOB_TIMEOUT", "PROVIDER_UNAVAILABLE"},
            "request_id": request_id,
        }
        if row["safe_error_code"]
        else None,
    }


async def expire_jobs(tx, user: UUID) -> None:
    await tx.execute(
        """
        WITH expired AS (
          UPDATE app.ai_jobs SET status = 'failed', safe_error_code = 'JOB_TIMEOUT',
                                completed_at = clock_timestamp(), lease_token = NULL, locked_until = NULL
          WHERE owner_id = %s AND (
            (status = 'queued' AND queue_deadline <= clock_timestamp())
            OR (status = 'processing' AND (
              processing_deadline <= clock_timestamp()
              OR (execution_attempts >= 2 AND locked_until <= clock_timestamp())
            ))
          )
          RETURNING scan_id
        )
        UPDATE app.ocr_scans SET status = 'failed', version = version + 1
        WHERE owner_id = %s AND status IN ('queued', 'processing') AND id IN (SELECT scan_id FROM expired)
        """,
        (user, user),
    )


async def job_row(tx, user: UUID, job: UUID) -> dict | None:
    return await one(
        tx,
        f"""
        SELECT {JOB_COLUMNS} FROM app.ai_jobs WHERE id = %s AND owner_id = %s
        """,
        (job, user),
    )


class JobService:
    def __init__(self, db: Database, accounts: Accounts):
        self.db = db
        self.accounts = accounts

    async def get_job(self, call: Call) -> Result:
        user = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            await expire_jobs(tx, user)
            row = await job_row(tx, user, UUID(call.path["job_id"]))
        if row is None:
            raise not_found()
        return Result(200, job_dto(row, call.request_id))

    async def cancel(self, call: Call) -> Result:
        user = call.identity.user_id
        id_ = UUID(call.path["job_id"])
        fingerprint = hashlib.sha256(f"job.cancel\n{user}\n{id_}".encode()).hexdigest()
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, user)
            await self.accounts.require_access(tx, call.identity)
            previous = await receipt(tx, call, "job.cancel", fingerprint)
            await expire_jobs(tx, user)
            row = await job_row(tx, user, id_)
            if row is None:
                if previous is not None:
                    raise ApiError(410, "RESOURCE_GONE", "Tác vụ đã được xóa.")
                raise not_found()
            if previous is not None:
                return Result(200, job_dto(row, call.request_id), replayed=True)
            if row["status"] in ACTIVE:
                changed = await one(
                    tx,
                    """
                    UPDATE app.ai_jobs
                    SET status = 'canceled', completed_at = clock_timestamp(),
                        lease_token = NULL, locked_until = NULL
                    WHERE owner_id = %s AND id = %s AND status IN ('queued', 'processing')
                    RETURNING scan_id
                    """,
                    (user, id_),
                )
                if changed is not None:
                    await tx.execute(
                        """
                        UPDATE app.ocr_scans SET status = 'canceled', version = version + 1
                        WHERE owner_id = %s AND id = %s AND status IN ('queued', 'processing')
                        """,
                        (user, changed["scan_id"]),
                    )
                row = await job_row(tx, user, id_)
            await write_receipt(tx, call, "job.cancel", fingerprint, id_)
        return Result(200, job_dto(row, call.request_id))

    async def list_jobs(self, call: Call) -> Result:
        user = call.identity.user_id
        state = call.query.get("status")
        scope = f"jobs:{user}:{state or 'all'}"
        date, id_ = self.db.read_cursor(scope, call.query.get("cursor"))
        limit = call.query["limit"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            await expire_jobs(tx, user)
            rows = await many(
                tx,
                f"""
                SELECT {JOB_COLUMNS} FROM app.ai_jobs
                WHERE owner_id = %(owner)s
                  AND (%(state)s::text IS NULL OR status = %(state)s::text
                       OR (%(state)s::text = 'active' AND status IN ('queued', 'processing')))
                  AND (%(date)s::timestamptz IS NULL
                       OR (created_at, id) < (%(date)s::timestamptz, %(id)s::uuid))
                ORDER BY created_at DESC, id DESC LIMIT %(limit)s
                """,
                {
                    "owner": user,
                    "state": state,
                    "date": date,
                    "id": id_,
                    "limit": limit + 1,
                },
            )
        return cursor_page(self.db, rows, scope, limit, lambda row: job_dto(row, call.request_id))
