import unittest
from unittest.mock import AsyncMock, patch

import httpx

from app.features.roleplay.conversation_providers import GeminiConversation, transcription_hints
from app.core.ports import Media


class GeminiConversationTests(unittest.IsolatedAsyncioTestCase):
    def test_transcription_hints(self):
        hints = transcription_hints("directions")
        self.assertIn("我叫", hints)
        self.assertIn("火车站", hints)
        self.assertNotIn("小明", hints)
        self.assertNotIn("火车站", transcription_hints("commerce"))

    async def test_direction_redirect_and_thanks_do_not_repeat_route(self):
        provider = GeminiConversation("test")
        for choice, phrase in [("redirect", "想问"), ("thanks", "不客气")]:
            response = {"follow_up": choice, "feedback": {"summary_vi": "OK", "issues": []}}
            with patch.object(provider, "_generate", AsyncMock(return_value=response)):
                result = await provider.reply("test", {
                    "scenario": {"id": "directions"}, "system_prompt": "",
                    "history": [], "hsk_level": 1, "confirmed_text": "你好",
                })
            self.assertIn(phrase, result["reply_hanzi"])
            self.assertNotIn("直走", result["reply_hanzi"])

    async def test_direction_preserves_first_route_across_turns(self):
        provider = GeminiConversation("test")
        feedback = {"summary_vi": "", "issues": []}
        data = {
            "scenario": {"id": "directions"},
            "system_prompt": "",
            "hsk_level": 1,
            "history": [],
            "confirmed_text": "车站在哪儿？",
        }
        responses = [
            {"follow_up": "walking", "feedback": feedback},
            {"follow_up": "repeat", "feedback": feedback},
            {"follow_up": "other", "feedback": feedback},
        ]
        with patch.object(provider, "_generate", AsyncMock(side_effect=responses)):
            first = await provider.reply("gemini-3.1-flash-lite", data)
            self.assertIn("右转", first["reply_hanzi"])
            self.assertIn("rẽ phải", first["reply_vietnamese"])
            data["history"] = [first]
            second = await provider.reply("gemini-3.1-flash-lite", data)
            self.assertIn("右转", second["reply_hanzi"])
            self.assertIn("rẽ phải", second["reply_vietnamese"])
            self.assertIn("nhắc lại", second["reply_vietnamese"])
            data["history"] = [
                {"reply_hanzi": "请向左转。"},
                {"reply_hanzi": "向右转。"},
            ]
            existing = await provider.reply("gemini-3.1-flash-lite", data)
            self.assertIn("左转", existing["reply_hanzi"])
            self.assertIn("rẽ trái", existing["reply_vietnamese"])
            self.assertNotIn("右转", existing["reply_hanzi"])

    async def test_dedicated_model_uses_mandarin_verbatim_transcription(self):
        provider = GeminiConversation("test")
        with patch("app.features.roleplay.conversation_providers.httpx.AsyncClient") as client:
            post = client.return_value.__aenter__.return_value.post
            post.return_value = httpx.Response(
                200,
                request=httpx.Request(
                    "POST", "https://generativelanguage.googleapis.com/v1beta/interactions"
                ),
                json={
                    "steps": [
                        {"type": "model_output", "content": [
                            {"type": "text", "text": "请问，车站在哪儿？"}
                        ]}
                    ]
                },
            )
            result = await provider.transcribe(
                "gemini-3.5-transcribe", Media(b"wav", "audio/wav"), vocabulary=["车站"]
            )
        self.assertEqual(result, {"transcript": "请问，车站在哪儿？"})
        payload = post.await_args.kwargs["json"]
        self.assertFalse(payload["store"])
        self.assertEqual(payload["generation_config"]["transcription_config"], {
            "language_codes": ["zh-CN"],
            "mode": "verbatim",
            "custom_vocabulary": ["车站"],
        })
