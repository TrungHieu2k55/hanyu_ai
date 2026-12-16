"""Run the dev API and the two interactive job consumers together."""
import asyncio
import logging

import uvicorn

from app.features.ocr import ocr_worker
from app.features.roleplay import conversation
from app.infrastructure.postgres import server_loop_factory


async def main() -> int:
    from app.main import app

    app.state.dev_health = True
    server = uvicorn.Server(
        uvicorn.Config(app, host="127.0.0.1", port=8000)
    )
    api = asyncio.create_task(server.serve(), name="api")
    workers = [
        asyncio.create_task(ocr_worker.main(), name="ocr"),
        asyncio.create_task(conversation.main(), name="conversation"),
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
        for worker in workers:
            worker.cancel()
        await asyncio.gather(*workers, return_exceptions=True)


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main(), loop_factory=server_loop_factory))
