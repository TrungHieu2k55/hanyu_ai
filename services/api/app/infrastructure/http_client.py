from contextlib import asynccontextmanager

import httpx


@asynccontextmanager
async def provider_client(client: httpx.AsyncClient | None, timeout: float):
    if client is not None:
        yield client
    else:
        async with httpx.AsyncClient(timeout=timeout, follow_redirects=False) as owned:
            yield owned
