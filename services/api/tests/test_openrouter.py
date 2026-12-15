import json
import unittest
from unittest.mock import patch

import httpx

from app.features.roleplay.conversation_providers import GeminiConversation, TransientConversationError
from app.core.errors import ApiError
from app.features.roleplay.openrouter import OpenRouterReply
from app.core.ports import Media
from app.features.speech.tts import GeminiSpeech


def response(status, body=None):
    return httpx.Response(status, request=httpx.Request("POST", "https://test.invalid"), json=body)


class FallbackTests(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.provider = GeminiConversation("primary", OpenRouterReply("backup"))
        self.data = dict(scenario={"id": "directions"}, system_prompt="demo",
                         hsk_level=1, history=[], confirmed_text="车站在哪儿？")
        self.post = self.enterContext(patch.object(httpx.AsyncClient, "post"))

    async def test_quota_switch_keeps_route_and_separates_keys(self):
        answer = {"follow_up": "walking", "feedback": {"issues": [], "summary_vi": "Tốt"}}
        self.post.side_effect = [
            response(429),
            response(200, {"choices": [{"finish_reason": "stop", "message": {"content": json.dumps(answer)}}]}),
        ]
        result = await self.provider.reply("primary", self.data)
        self.assertIn("右转", result["reply_hanzi"])
        first, second = self.post.await_args_list
        self.assertEqual(first.kwargs["headers"], {"x-goog-api-key": "primary"})
        self.assertEqual(second.kwargs["headers"], {"Authorization": "Bearer backup"})
        packet = second.kwargs["json"]
        self.assertTrue(packet["model"].endswith(":free"))
        self.assertEqual(packet["provider"]["data_collection"], "deny")
        self.assertEqual(json.loads(packet["messages"][1]["content"])["learner_text"], "车站在哪儿？")

    async def test_no_audio_fallback(self):
        self.post.return_value = response(429)
        with self.assertRaises(TransientConversationError):
            await self.provider.transcribe("audio", Media(b"fake", "audio/wav"))
        self.assertEqual(self.post.await_count, 1)

    async def test_reject_paid(self):
        with self.assertRaises(ValueError):
            OpenRouterReply("backup", "vendor/paid")

    async def test_bad_backup_rejected_without_loop(self):
        for bad in [response(429), response(200, {"choices": []})]:
            self.post.reset_mock()
            self.post.side_effect = [response(429), bad]
            with self.assertRaises(ApiError):
                await self.provider.reply("primary", self.data)
            self.assertEqual(self.post.await_count, 2)

    async def test_primary_success_skips_backup(self):
        self.post.return_value = response(200, {"candidates": [{"content": {"parts": [{"text": "{}"}]}}]})
        await self.provider.reply("primary", self.data)
        self.assertEqual(self.post.await_count, 1)

    async def test_speech_quota_cooldown(self):
        speech = GeminiSpeech("key", "model", "voice")
        self.post.return_value = response(429)
        for _ in range(2):
            with self.assertRaises(ApiError):
                await speech.speak("你好")
        self.assertEqual(self.post.await_count, 1)
