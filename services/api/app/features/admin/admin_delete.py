"""Deleting content: for good when unused, otherwise hidden from learners."""

from app.core.errors import ApiError, missing, unavailable
from app.core.ports import Call, Result
from app.features.admin.admin_content import AdminContent
from app.features.admin.admin_path_lessons import AdminPathLessons
from app.infrastructure.operations import (
    fingerprint,
    lock_owner,
    lock_vocabulary_writes,
    write_receipt,
)
from app.infrastructure.postgres import one

# Kinds with an audit trail: versions table, its link to the item, receipt type.
_AUDITED = {
    "vocabulary": ("vocabulary_revisions", "entry_id", "vocabulary_revision"),
    "tests": ("test_revisions", "test_id", "test_revision"),
    "scenarios": ("scenario_revisions", "scenario_id", "scenario_revision"),
}


class AdminDelete:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def delete(self, call: Call) -> Result:
        owner = call.identity.user_id
        kind, key = call.path["kind"], call.path["item_id"]
        digest = fingerprint(call, "content.delete", dict(call.path))
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity, admin=True)
            ready = await one(
                tx,
                """SELECT to_regprocedure('app_private.admin_delete_content(text,text)')
                IS NOT NULL AS ready""",
            )
            if not ready["ready"]:
                raise unavailable(
                    "CONTENT_UNAVAILABLE",
                    "Cần chạy file 202612280002_admin_delete_content.sql trên database.",
                )
            replay = await AdminPathLessons._replay(tx, call, digest)
            if replay is not None:
                return Result(200, replay, replayed=True)
            if kind in ("vocabulary", "lessons"):
                await lock_vocabulary_writes(tx)
            latest = None
            if kind in _AUDITED:
                table, column, resource = _AUDITED[kind]
                latest = await one(
                    tx,
                    f"""SELECT id,status FROM app.{table} WHERE {column}::text=%s
                    ORDER BY revision DESC LIMIT 1""",
                    (key,),
                )
            row = await one(
                tx, "SELECT app_private.admin_delete_content(%s,%s) AS result", (kind, key)
            )
            result = row["result"]
            if result is None:
                raise missing()
            if result == "in_use":
                raise ApiError(
                    409,
                    "RESOURCE_IN_USE",
                    "Từ này đang nằm trong bài HSK đang công bố. Bỏ từ khỏi bài đó trước.",
                )
            if latest:
                operation = await write_receipt(
                    tx, call, "content.archive", digest, latest["id"], resource
                )
                await AdminContent._audit(
                    tx, owner, operation, "content.delete", kind,
                    latest["id"], latest["status"], result,
                )
            response = {"result": result}
            await AdminPathLessons._remember(tx, call, digest, response)
            return Result(200, response)
