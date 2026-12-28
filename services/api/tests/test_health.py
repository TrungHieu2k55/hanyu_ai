import asyncio
import unittest
from contextlib import asynccontextmanager
from types import SimpleNamespace
from unittest.mock import AsyncMock, Mock, patch

import psycopg
from fastapi.testclient import TestClient

from app.backend import PostgresBackend
from app.core.contract import CONTRACT, validator
from app.core.errors import ApiError
from app.infrastructure.health import HealthProbe, SCHEMAS, ready
from app.dev_backend import can_sign_in, repeat
from app.main import create_app


class HealthTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        @asynccontextmanager
        async def transaction(receipt):
            self.assertTrue(receipt)
            yield Mock()

        self.db = SimpleNamespace(transaction=transaction)
        self.cnn = SimpleNamespace(model=True, published=AsyncMock(return_value={"id": 1}))
        self.tables = [name for names in SCHEMAS.values() for name in names.split()]
        self.probe = HealthProbe(self.db, self.cnn, {"account_deletion": True})
        query = patch("app.infrastructure.health.one", new_callable=AsyncMock)
        self.one = query.start()
        self.addCleanup(query.stop)
        self.one.return_value = {"names": self.tables, "lexicon": True, "details_insert": True}

    async def test_disabled_deletion_does_not_mask_other_checks(self):
        self.probe.settings["account_deletion"] = False
        self.tables.remove("tests")
        checks = await self.probe.checks()
        self.assertFalse(ready(checks))
        self.assertEqual(checks["database"], "ok")
        self.assertEqual(checks["cnn_registry"], "ok")
        self.assertEqual(checks["exams_schema"], "missing")
        self.assertEqual(checks["account_deletion"], "missing")

    async def test_editorial_column_grant_is_checked_separately_from_schema(self):
        self.one.return_value["details_insert"] = False
        report = await self.probe.checks()
        self.assertEqual(report["database"], "ok")
        self.assertEqual(report["vocabulary_details_insert"], "missing")
        self.assertFalse(ready(report))

    async def test_cache_is_bounded_and_isolated(self):
        checks = await self.probe.checks()
        self.assertTrue(ready(checks))
        checks.clear()
        self.assertTrue(ready(await self.probe.checks()))
        self.one.assert_awaited_once()
        self.probe.expires = 0
        self.cnn.published.return_value = None
        self.assertEqual((await self.probe.checks())["cnn_registry"], "missing")

    async def test_database_failure_preserves_configuration(self):
        self.one.side_effect = ApiError(503, "DB_ERROR", "private")
        checks = await self.probe.checks()
        self.assertEqual(checks["database"], "failed")
        self.assertEqual(checks["cnn_registry"], "unknown")
        self.assertNotIn("private", str(checks))

    def test_local_only_details_and_contract(self):
        backend = Mock(spec=PostgresBackend)
        backend.health = self.probe
        app = create_app(backend=backend, verifier=SimpleNamespace(configured=True))
        with TestClient(app) as client:
            self.assertEqual(client.get("/health").json(), {"api_version": "1", "status": "ok"})
            app.state.dev_health = True
            with patch.dict("os.environ", {"HANYU_CLEANUP_DATABASE_URL": "",
                                          "HANYU_WORKER_DATABASE_URL": "private"}):
                response = client.get("/health")
            self.assertEqual(response.status_code, 200)
            self.assertEqual(response.json()["status"], "degraded")
            self.assertEqual(response.json()["checks"]["media_cleanup_db"], "missing")
            self.assertNotIn("private", response.text)
            validator(CONTRACT["components"]["schemas"]["Health"]).validate(response.json())
            app.state.dev_failures = {"media_cleanup_db": "failed"}
            response = client.get("/health")
            self.assertEqual(response.json()["checks"]["media_cleanup_db"], "failed")
            validator(CONTRACT["components"]["schemas"]["Health"]).validate(response.json())

    async def test_housekeeping_failure_is_reported_until_it_recovers(self):
        outcomes = iter([ApiError(503, "DB_TIMEOUT", "private"), 1, 0])
        seen, failures = [], {}

        async def task():
            result = next(outcomes)
            if isinstance(result, Exception):
                raise result
            return result

        async def sleep(_):
            seen.append(dict(failures))
            if len(seen) == 3:
                raise asyncio.CancelledError

        with patch("app.dev_backend.asyncio.sleep", sleep), self.assertLogs(level="ERROR"):
            with self.assertRaises(asyncio.CancelledError):
                await repeat("cleanup", task, 1, failures)
        self.assertEqual(seen, [{"cleanup": "failed"}, {"cleanup": "failed"}, {}])

    async def test_a_refused_login_is_tried_only_once(self):
        # Supabase blocks the whole database after a few wrong passwords.
        connect = AsyncMock(side_effect=[
            psycopg.OperationalError("connection timeout expired"),
            psycopg.OperationalError('FATAL: password authentication failed for user "x"'),
        ])
        task, failures = AsyncMock(return_value=0), {}
        with patch("app.dev_backend.psycopg.AsyncConnection.connect", connect), \
                patch("app.dev_backend.asyncio.sleep", AsyncMock()), \
                self.assertLogs(level="ERROR"):
            login = asyncio.ensure_future(can_sign_in("private"))
            await asyncio.gather(*(repeat(name, task, 1, failures, login) for name in ("a", "b")))
        self.assertEqual(connect.await_count, 2)
        self.assertEqual(failures, {"a": "failed", "b": "failed"})
        task.assert_not_awaited()
