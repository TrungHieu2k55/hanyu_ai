import unittest
from contextlib import asynccontextmanager
from unittest.mock import patch

from psycopg_pool import PoolClosed, PoolTimeout, TooManyRequests

from app.core.errors import ApiError
from app.infrastructure.postgres import Database


class DatabasePoolTest(unittest.IsolatedAsyncioTestCase):
    async def test_checkout_errors_are_retryable(self):
        db = Database("unused", b"test", "")
        for error in (PoolTimeout, PoolClosed, TooManyRequests):
            @asynccontextmanager
            async def unavailable_connection():
                raise error("unavailable")
                yield

            with patch.object(db, "_connection", unavailable_connection):
                for auth, code in ((True, "AUTH_UNAVAILABLE"), (False, "CONTENT_UNAVAILABLE")):
                    with self.assertRaises(ApiError) as context:
                        async with db.transaction(auth=auth):
                            self.fail("checkout must fail")
                    self.assertEqual(context.exception.code, code)
                    self.assertTrue(context.exception.retryable)
