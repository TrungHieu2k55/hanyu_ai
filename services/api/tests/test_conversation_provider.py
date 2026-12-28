import json
import unittest
from unittest.mock import AsyncMock, patch

import httpx

from app.features.roleplay.conversation_providers import (
    GeminiConversation,
    TransientConversationError,
    transcription_hints,
)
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
        for choice, phrase in [("redirect", "想问"), ("thanks", "不客气"), ("distance", "十分钟")]:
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
            {"follow_up": "route", "feedback": feedback},
            {"follow_up": "route", "feedback": feedback},
            {"follow_up": "repeat", "feedback": feedback},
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

    async def test_direction_conversation_moves_on_and_ends(self):
        provider = GeminiConversation("test")
        data = {
            "scenario": {"id": "directions"}, "system_prompt": "",
            "hsk_level": 1, "history": [], "confirmed_text": "嗯",
        }
        said = []
        for choice in ["understood", "transport", "understood", "understood", "thanks"]:
            response = {"follow_up": choice, "feedback": {"summary_vi": "OK", "issues": []}}
            with patch.object(provider, "_generate", AsyncMock(return_value=response)):
                reply = await provider.reply("test", data)
            said.append(reply["reply_hanzi"])
            data["history"] = [*data["history"], {"transcript": "嗯", **reply}]
        self.assertIn("直走", said[0])
        self.assertFalse(any("直走" in line for line in said[1:]))
        self.assertIn("一路顺风", said[2])
        self.assertIn("再见", said[-1])
        self.assertEqual(len(set(said)), len(said))

    async def test_reply_names_each_speaker_and_the_real_level(self):
        provider = GeminiConversation("test")
        answer = {"reply_hanzi": "十元。", "feedback": {"summary_vi": "OK", "issues": [
            {"original": "多少", "suggestion": "多少钱", "explanation_vi": "Thiếu 钱"},
            {"original": "我要买苹果", "suggestion": "我想买苹果", "explanation_vi": "Câu cũ"},
            {"original": "这个多少", "suggestion": "这个多少。", "explanation_vi": "Dấu câu"},
        ]}}
        generate = AsyncMock(return_value=answer)
        with patch.object(provider, "_generate", generate):
            result = await provider.reply("test", {
                "scenario": {
                    "id": "taobao", "ai_role": "Người bán", "learner_role": "Khách mua",
                    "opening": {"hanzi": "你好！"}, "max_turns": 2, "hsk_level": 5,
                },
                "system_prompt": "", "hsk_level": 3, "confirmed_text": "这个多少？",
                "history": [{"transcript": "我要买苹果", "reply_hanzi": "好的。"}],
            })
        context = json.loads(generate.await_args.args[1][0]["text"])
        self.assertEqual(context["you_play"], "Người bán")
        self.assertTrue(context["last_turn"])
        self.assertEqual(
            [(line["speaker"], line["text"]) for line in context["conversation"]],
            [("you", "你好！"), ("learner", "我要买苹果"), ("you", "好的。")],
        )
        self.assertIn("HSK 5", generate.await_args.args[2])
        self.assertEqual(
            [issue["original"] for issue in result["feedback"]["issues"]], ["多少"]
        )

    async def test_repeated_sentence_is_asked_for_once_more(self):
        provider = GeminiConversation("test")
        feedback = {"summary_vi": "OK", "issues": []}
        old = "你想看什么颜色的衣服？"
        data = {
            "scenario": {"id": "taobao"}, "system_prompt": "", "hsk_level": 1,
            "history": [{"transcript": "你好", "reply_hanzi": old}],
            "confirmed_text": "红色",
        }
        again = {"reply_hanzi": "好的。" + old, "feedback": feedback}
        fresh = {"reply_hanzi": "好的，你要多大的？", "feedback": feedback}
        for second, expected in [(fresh, fresh), (TransientConversationError(), again)]:
            generate = AsyncMock(side_effect=[again, second])
            with patch.object(provider, "_generate", generate):
                result = await provider.reply("test", data)
            self.assertEqual(result["reply_hanzi"], expected["reply_hanzi"])
        with patch.object(provider, "_generate", AsyncMock(return_value=again)) as generate:
            await provider.reply("test", {**data, "confirmed_text": "请再说一遍"})
        self.assertEqual(generate.await_count, 1)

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
