"""Regression tests for admin read batching and permission gates."""

import unittest
from unittest.mock import AsyncMock, MagicMock, patch
from uuid import uuid4

from app.core.ports import Call, Identity
from app.features.admin import admin_content as admin


def exam():
    return {
        "id": uuid4(), "test_id": uuid4(), "revision": 1, "status": "draft",
        "published_at": None, "published_revision_id": None, "published_revision": None,
        "title": "HSK", "archived_at": None, "hsk_level": 2,
        "duration_seconds": 420, "source": "internal", "license": "own",
    }


def question(item, position):
    return {
        "test_revision_id": item["id"], "position": position,
        "kind": "reading", "prompt": "例", "options": ["一", "二"],
        "correct_index": 0, "explanation": "test", "audio_media_id": None,
    }


class AdminReadTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        db = MagicMock()
        db.read_cursor.return_value = (None, None)
        db.cursor.return_value = "after"
        self.accounts = AsyncMock()
        self.content = admin.AdminContent(db, self.accounts)
        self.call = Call("admin", Identity(uuid4(), uuid4()), {}, {}, None, None, None, "qa")

    async def test_overview_is_one_read_with_empty_categories_and_reports(self):
        counts = [
            {"kind": "vocabulary", "status": "draft", "total": 8},
            {"kind": "tests", "status": "draft", "total": 3},
            {"kind": "lessons", "status": "in_review", "total": 2},
            {"kind": "reports", "status": "open", "total": 5},
        ]
        with patch.object(admin, "many", new=AsyncMock(return_value=counts)) as read:
            data = (await self.content.overview(self.call)).body
            read.assert_awaited_once()
        self.accounts.require_access.assert_awaited_once()
        self.assertTrue(self.accounts.require_access.await_args.kwargs["admin"])
        self.assertEqual((data["draft"], data["in_review"], data["open_reports"]), (11, 2, 5))
        self.assertEqual(data["by_kind"]["scenarios"], {"draft": 0, "in_review": 0})

    async def test_question_reads_are_bounded_and_match_only_the_page_revisions(self):
        tests = [exam() for _ in range(21)]
        rows = [
            question(tests[9], 1), question(tests[9], 2), question(tests[3], 1),
        ]
        with patch.object(admin, "many", new=AsyncMock(side_effect=[tests, rows])) as read:
            data = (await self.content.tests(self.call)).body
        self.assertTrue(self.accounts.require_access.await_args.kwargs["admin"])
        self.assertEqual(read.await_count, 2)
        self.assertEqual(read.await_args.args[2], ([r["id"] for r in tests[:20]],))
        self.assertEqual(data["next_cursor"], "after")
        self.assertEqual([w["test_id"] for w in data["items"]], [str(r["test_id"]) for r in tests[:20]])
        lengths = [len(t["content"]["questions"]) for t in data["items"]]
        self.assertEqual((lengths[3], lengths[9], sum(lengths)), (1, 2, 3))

    async def test_no_query_for_an_empty_page(self):
        with patch.object(admin, "many", new=AsyncMock(return_value=[])) as read:
            result = await self.content.tests(self.call)
        self.assertEqual(result.body["items"], [])
        self.assertEqual(read.await_count, 1)

    async def test_denied_admin_never_reads_the_catalog(self):
        self.accounts.require_access.side_effect = PermissionError
        with patch.object(admin, "many", new=AsyncMock()) as read:
            for handler in (self.content.overview, self.content.tests):
                with self.assertRaises(PermissionError):
                    await handler(self.call)
        read.assert_not_awaited()
