"""Run the dev API with its job consumers and housekeeping tasks together."""
import asyncio
import logging
import os

import psycopg
import uvicorn

from app.features.accounts import deletion_worker
from app.features.ocr import cleanup_ocr, ocr_worker
from app.features.roleplay import conversation
from app.infrastructure.postgres import server_loop_factory


# Health check name, its database setting, the task, and seconds between runs.
HOUSEKEEPING = (
    ("account_deletion_db", "HANYU_DELETION_DATABASE_URL", deletion_worker.main, 60),
    ("media_cleanup_db", "HANYU_CLEANUP_DATABASE_URL", cleanup_ocr.main, 600),
)


async def can_sign_in(dsn):
    """Wait for the database, then tell whether it accepts this login."""
    while True:
        try:
            async with await psycopg.AsyncConnection.connect(dsn, connect_timeout=5):
                return True
        except psycopg.OperationalError as error:
            reason = str(error)
            if "authentication failed" in reason or "not permitted to log in" in reason:
                return False
        await asyncio.sleep(60)


async def repeat(name, task, seconds, failures, login=None):
    """Keep running a task. A failure shows in /health and never stops the API."""
    # Supabase blocks this computer from the whole database after a few wrong
    # passwords, so a refused login is never tried again.
    if login is not None and not await asyncio.shield(login):
        logging.error("Housekeeping %s: database login refused, run its login SQL", name)
        failures[name] = "failed"
        return
    while True:
        try:
            failed = await task() != 0
        except Exception as error:
            logging.error("Housekeeping %s: %s", name, getattr(error, "code", type(error).__name__))
            failed = True
        if failed:
            failures[name] = "failed"
        else:
            failures.pop(name, None)
        await asyncio.sleep(seconds)


async def main() -> int:
    from app.main import app

    app.state.dev_health = True
    failures = app.state.dev_failures = {}
    server = uvicorn.Server(
        uvicorn.Config(app, host="127.0.0.1", port=8000)
    )
    api = asyncio.create_task(server.serve(), name="api")
    workers = [
        asyncio.create_task(ocr_worker.main(), name="ocr"),
        asyncio.create_task(conversation.main(), name="conversation"),
    ]
    # Tasks that share a login check it once.
    logins = {
        dsn: asyncio.create_task(can_sign_in(dsn))
        for _, setting, _, _ in HOUSEKEEPING
        if (dsn := os.getenv(setting, "").strip())
    }
    housekeeping = [
        asyncio.create_task(repeat(name, task, seconds, failures, logins[dsn]), name=name)
        for name, setting, task, seconds in HOUSEKEEPING
        if (dsn := os.getenv(setting, "").strip())
    ]
    try:
        done, _ = await asyncio.wait([api, *workers], return_when=asyncio.FIRST_COMPLETED)
        for worker in workers:
            if worker in done:
                logging.error("Dev worker stopped: %s", worker.get_name())
                server.should_exit = True
                await api
                return worker.result() or 1
        await api
        return 0
    finally:
        for worker in [*workers, *housekeeping, *logins.values()]:
            worker.cancel()
        await asyncio.gather(*workers, *housekeeping, *logins.values(), return_exceptions=True)


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main(), loop_factory=server_loop_factory))
