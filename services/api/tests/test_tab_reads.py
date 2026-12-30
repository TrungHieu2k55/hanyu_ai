"""Read performance regressions without requiring a live learner or a writable DB."""
import unittest
from datetime import datetime, timezone
from unittest.mock import AsyncMock, MagicMock, patch
from uuid import uuid4

from psycopg.errors import CheckViolation

from app.core.errors import ApiError
from app.core.ports import Call, Identity
from app.features.accounts import accounts
from app.features.vocabulary import vocabulary


class TabReadTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.db = MagicMock()
        self.db.terms_version = "test"
        self.identity = Identity(uuid4(), uuid4())
        self.call = Call("probe", self.identity, {}, {}, None, None, None, "test")
        self.accounts = accounts.Accounts(self.db)

    def profile(self):
        return {
            "live_session": True,
            "deleting": False,
            "id": self.identity.user_id,
            "avatar_media_id": None,
            "role": "learner",
            "terms_required": True,
        }

    async def test_access_includes_only_the_current_profile_for_a_live_session(self):
        with patch.object(accounts, "one", new=AsyncMock(return_value=self.profile())) as read:
            access = await self.accounts.access(self.identity)
            read.assert_awaited_once()
        self.assertEqual(access.profile["id"], str(self.identity.user_id))
        self.assertNotIn("live_session", access.profile)
        self.assertNotIn("deleting", access.profile)
        self.assertNotIn(str(self.identity.user_id), repr(access))
        for override in ({"live_session": False}, {"deleting": True}, {"id": None}):
            row = {**self.profile(), **override}
            with patch.object(accounts, "one", new=AsyncMock(return_value=row)):
                self.assertIsNone((await self.accounts.access(self.identity)).profile)

    async def test_profile_reuses_validated_row_without_leaking_flags(self):
        with patch.object(accounts, "one", new=AsyncMock(return_value=self.profile())) as read:
            result = await self.accounts.get_me(self.call)
            read.assert_awaited_once()
        self.assertEqual(result.body["id"], str(self.identity.user_id))
        self.assertNotIn("live_session", result.body)
        self.assertNotIn("deleting", result.body)
        self.assertTrue(result.body["terms_required"])

    async def test_one_statement_still_enforces_each_gate(self):
        cases = [
            ({"live_session": False}, {}, 401),
            ({"deleting": True}, {}, 403),
            ({"id": None}, {}, 404),
            ({}, {"admin": True}, 403),
            ({}, {}, 403),
        ]
        for fields, checks, status in cases:
            with self.subTest(fields=fields, checks=checks):
                row = {**self.profile(), **fields}
                with patch.object(accounts, "one", new=AsyncMock(return_value=row)):
                    with self.assertRaises(ApiError) as failure:
                        await self.accounts.require_access(object(), self.identity, **checks)
                    self.assertEqual(failure.exception.status, status)

    async def test_queue_retains_active_session_even_when_no_items_are_due(self):
        service = vocabulary.Vocabulary(self.db, AsyncMock())
        now = datetime.now(timezone.utc)
        active = {"id": str(uuid4()), "status": "paused", "total": 3, "reviewed_count": 1}
        anchor = {"server_time": now, "session_data": active, "id": None}
        with patch.object(vocabulary, "many", new=AsyncMock(return_value=[anchor])) as read:
            result = await service.queue(self.call)
            read.assert_awaited_once()
        self.assertEqual(result.body["due_count"], 0)
        self.assertEqual(result.body["items"], [])
        self.assertEqual(result.body["server_time"], now.isoformat())
        self.assertEqual(result.body["active_session"], active)

    async def test_update_reports_missing_hsk6_profile_migration(self):
        class _TargetViolation(CheckViolation):
            diag = MagicMock(constraint_name="profiles_hsk_target_check")

        tx = MagicMock()
        tx.__aenter__ = AsyncMock(return_value=tx)
        tx.__aexit__ = AsyncMock(return_value=False)
        self.db.transaction.return_value = tx
        call = Call(
            "updateMe",
            self.identity,
            {},
            {},
            uuid4(),
            {"expected_version": 1, "hsk_target": 4},
            None,
            "test",
        )
        with (
            patch.object(accounts, "lock_owner", new=AsyncMock()),
            patch.object(self.accounts, "require_access", new=AsyncMock()),
            patch.object(accounts, "receipt", new=AsyncMock(return_value=None)),
            patch.object(accounts, "one", new=AsyncMock(side_effect=_TargetViolation("violates check constraint"))),
        ):
            with self.assertRaises(ApiError) as failure:
                await self.accounts.update(call)
        self.assertEqual(failure.exception.status, 503)
        self.assertEqual(failure.exception.code, "CONTENT_UNAVAILABLE")
        self.assertIn("202612110001_hsk6_profile_target.sql", failure.exception.message)
