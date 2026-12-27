"""GET requests check access once, and no handler can skip that check."""
import asyncio
import unittest
from unittest.mock import AsyncMock, Mock
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient
from psycopg.rows import dict_row
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens

from app.backend import PostgresBackend
from app.core.errors import ApiError
from app.core.ports import Access, Identity, Result, record_access
from app.infrastructure.postgres import Database, together
from app.main import create_app

LEARNER = Access(live_session=True, role="learner", terms_required=False)
ADMIN = Access(live_session=True, role="admin", terms_required=False)
REVOKED = Access(live_session=False)
JOBS = Result(200, {"items": [], "next_cursor": None})


class SingleAccessCheckTests(unittest.TestCase):
    def setUp(self):
        self.backend = PostgresBackend(Mock(spec=Database), FixtureImages())
        self.backend.access = AsyncMock(return_value=LEARNER)
        self.who = Identity(uuid4(), uuid4())
        self.client = TestClient(
            create_app(verifier=TestTokens({"a": self.who}), backend=self.backend)
        )
        self.addCleanup(self.client.close)

    def handler(self, *, checked=None, who=None, result=JOBS, error=None):
        async def execute(_call):
            if checked is not None:
                record_access(who or self.who, checked)
            if error is not None:
                raise error
            return result

        self.backend.execute = AsyncMock(side_effect=execute)

    def get(self, path, status, code=None):
        response = self.client.get(path, headers={"Authorization": "Bearer a"})
        self.assertEqual(response.status_code, status, response.text)
        if code is not None:
            self.assertEqual(response.json()["code"], code)

    def test_check_in_the_handler_is_enough(self):
        self.handler(checked=LEARNER)
        self.get("/v1/jobs", 200)
        self.backend.access.assert_not_awaited()

    def test_handler_without_a_check_does_not_release_its_result(self):
        self.handler()
        self.get("/v1/jobs", 200)
        self.backend.access.assert_awaited_once()
        self.backend.access.return_value = REVOKED
        self.get("/v1/jobs", 401, "SESSION_REVOKED")

    def test_weaker_or_foreign_check_is_not_accepted(self):
        self.backend.access.return_value = LEARNER
        self.handler(checked=LEARNER)
        self.get("/v1/admin/reports", 403, "FORBIDDEN")
        self.backend.access.return_value = REVOKED
        weak = Access(live_session=True, role="learner", terms_required=True)
        self.handler(checked=weak)
        self.get("/v1/jobs", 401, "SESSION_REVOKED")
        self.handler(checked=ADMIN, who=Identity(uuid4(), uuid4()))
        self.get("/v1/jobs", 401, "SESSION_REVOKED")

    def test_a_check_does_not_carry_over_to_the_next_request(self):
        self.handler(checked=LEARNER)
        self.get("/v1/jobs", 200)
        self.handler()
        self.backend.access.return_value = REVOKED
        self.get("/v1/jobs", 401, "SESSION_REVOKED")

    def test_errors_do_not_answer_before_the_access_check(self):
        self.backend.access.return_value = REVOKED
        self.handler(error=ApiError(404, "NOT_FOUND", "x"))
        self.get("/v1/jobs", 401, "SESSION_REVOKED")
        self.get("/v1/jobs?limit=zero", 401, "SESSION_REVOKED")
        self.backend.access.return_value = LEARNER
        self.get("/v1/jobs", 404, "NOT_FOUND")
        self.get("/v1/jobs?limit=zero", 422)


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class FirstStatementTests(unittest.TestCase):
    def setUp(self):
        self.db = Database(DSN, bytes(range(32)), TERMS)

    def run_async(self, work):
        with asyncio.Runner(loop_factory=asyncio.SelectorEventLoop) as runner:
            return runner.run(work())

    def test_first_statement_runs_with_the_restricted_role_and_actor(self):
        who = Identity(uuid4(), uuid4())

        async def work():
            async with self.db.transaction(who) as tx:
                first = await (await tx.execute(
                    "SELECT current_user::text AS who, current_setting('app.actor_id') AS actor,"
                    " current_setting('statement_timeout') AS timeout"
                )).fetchone()
                self.assertEqual(
                    first, {"who": "app_api", "actor": str(who.user_id), "timeout": "5s"}
                )
            async with self.db.transaction(worker=True) as tx:
                roles = await together(
                    tx, ("SELECT current_user::text AS who", ()), ("SELECT %s::int AS n", (2,))
                )
                self.assertEqual(roles, [[{"who": "app_worker"}], [{"n": 2}]])

        self.run_async(work)

    def test_statement_is_skipped_when_the_role_cannot_be_set(self):
        async def work():
            async with self.db._connection() as connection:
                connection.start_with("SELECT set_config('role', %s, true)", ("no_such_role",))
                with self.assertRaises(psycopg.Error):
                    await connection.execute("CREATE TABLE must_not_exist (id int)")
                await connection.rollback()

        self.run_async(work)
        with psycopg.connect(DSN, row_factory=dict_row) as check:
            row = check.execute("SELECT to_regclass('must_not_exist') AS found").fetchone()
        self.assertIsNone(row["found"])

    def test_cursor_cannot_bypass_the_pending_role(self):
        async def work():
            async with self.db.transaction(worker=True) as tx:
                with self.assertRaises(RuntimeError):
                    tx.cursor()
            async with self.db.transaction():
                pass  # An unused transaction leaves nothing behind.

        self.run_async(work)


if __name__ == "__main__":
    unittest.main()
