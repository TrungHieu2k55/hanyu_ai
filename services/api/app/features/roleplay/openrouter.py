"""Optional text-only fallback for confirmed role-play messages."""
import json
import os
import re

import httpx

from app.core.errors import unavailable
from app.infrastructure.http_client import provider_client

DEFAULT_MODEL = "meta/muse-ember-1.1:free"


class OpenRouterReply:
    def __init__(self, key: str, model: str = DEFAULT_MODEL, *, client: httpx.AsyncClient | None = None):
        if not re.fullmatch(r"[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+:free", model):
            raise ValueError("HANYU_OPENROUTER_MODEL must be a free model")
        self.key = key
        self.model = model
        self.client = client

    async def generate(self, task: str, context: str) -> dict:
        packet = {
            "model": self.model,
            "messages": [
                {"role": "system", "content": task + " Use strings for all text fields. Write feedback in Vietnamese."},
                {"role": "user", "content": context},
            ],
            "provider": {"data_collection": "deny", "max_price": {"prompt": 0, "completion": 0}},
            "response_format": {"type": "json_object"},
            "temperature": 0.2,
            "max_tokens": 2048,
            "reasoning": {"effort": "low"},
        }
        try:
            async with provider_client(self.client, 12) as client:
                response = await client.post(
                    "https://openrouter.ai/api/v1/chat/completions",
                    headers={"Authorization": f"Bearer {self.key}"},
                    json=packet,
                    timeout=12,
                )
                response.raise_for_status()
            choice = response.json()["choices"][0]
            raw = choice["message"]["content"]
            if choice.get("finish_reason") != "stop" or not isinstance(raw, str) or len(raw) > 40000:
                raise ValueError
            result = json.loads(raw)
            if not isinstance(result, dict):
                raise ValueError
            return result
        except (httpx.HTTPError, ValueError, KeyError, IndexError, TypeError, AttributeError):
            raise unavailable(
                "PROVIDER_UNAVAILABLE", "Dịch vụ hội thoại dự phòng đang bận. Hãy thử lại sau."
            ) from None


def fallback_from_env(*, client: httpx.AsyncClient | None = None):
    key = os.getenv("OPENROUTER_API_KEY", "").strip()
    model = os.getenv("HANYU_OPENROUTER_MODEL", "").strip() or DEFAULT_MODEL
    return OpenRouterReply(key, model, client=client) if key else None
