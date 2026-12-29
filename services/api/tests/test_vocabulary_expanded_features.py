import asyncio
import time
import unittest
from datetime import date, timedelta

from app.core.contract import validator
from app.core.errors import ApiError
from app.features.vocabulary.learning_plan import placement_questions, placement_version
from app.features.vocabulary.today import card_kind, quiz_options
from app.features.vocabulary.vocabulary_coach import VocabularyCoach
from app.features.admin.admin_packages import validate_package


class ExpandedVocabularyTests(unittest.TestCase):
    def test_placement_is_stable_and_uses_only_levels_with_available_words(self):
        rows = [
            {
                "entry_id": str(i),
                "hsk_level": level,
                "hanzi": str(i),
                "vietnamese": f"nghĩa {i}",
            }
            for level in (1, 4, 6)
            for i in range(5)
        ]
        questions = placement_questions(rows)
        self.assertEqual(len(questions), 9)
        self.assertEqual({q["level"] for q in questions}, {1, 4, 6})
        self.assertEqual(
            placement_version(questions), placement_version(placement_questions(rows))
        )
        self.assertTrue(all(len(set(q["options"])) == 4 for q in questions))

    def test_today_card_rotates_and_needs_four_meanings_for_a_quiz(self):
        days = [date(2026, 12, 1) + timedelta(days=n) for n in range(4)]
        self.assertEqual(
            sorted(card_kind(day, True) for day in days),
            ["hard_word", "hard_word", "quiz", "word"],
        )
        self.assertEqual({card_kind(day, False) for day in days}, {"quiz", "word"})
        word = {"entry_id": "1", "vietnamese": "Bạn bè"}
        others = [{"vietnamese": v} for v in ("bạn bè", "nhà", "nhà", "nước", "sách")]
        options, correct = quiz_options(word, others, days[0])
        self.assertEqual(sorted(options), ["Bạn bè", "nhà", "nước", "sách"])
        self.assertEqual(options[correct], "Bạn bè")
        self.assertEqual(quiz_options(word, others, days[0]), (options, correct))
        self.assertIsNone(quiz_options(word, others[:4], days[0]))

    def test_coach_rejects_invalid_or_wrong_original(self):
        good = {
            "summary_vi": "Giải thích",
            "examples": [],
            "correction": {
                "original": "我学习",
                "suggestion": "我学习。",
                "explanation_vi": "Câu đúng.",
            },
        }
        self.assertEqual(VocabularyCoach._validate(good, "我学习", "correct"), good)
        with self.assertRaises(ApiError):
            VocabularyCoach._validate(good, "别的句子", "correct")
        with self.assertRaises(ApiError):
            VocabularyCoach._validate(
                {"summary_vi": "x", "examples": []}, "", "explain"
            )

    def test_adaptive_exercise_answers_come_from_approved_words(self):
        words = [
            {"entry_id": "one", "hanzi": "你好", "vietnamese": "xin chào"},
            {"entry_id": "two", "hanzi": "谢谢", "vietnamese": "cảm ơn"},
        ]
        exercise = VocabularyCoach._exercise(words, "fixture")
        self.assertEqual(exercise["entry_id"], "one")
        self.assertEqual(exercise["options"][exercise["correct_index"]], "xin chào")
        self.assertIsNone(VocabularyCoach._exercise(words[:1], "fixture"))

    def test_package_preview_reports_invalid_row_and_duplicate(self):
        item = {
            "kind": "word",
            "external_id": "demo",
            "content": {
                "hanzi": "安排",
                "reading_key": "an1pai2",
                "content": {
                    "pinyin_display": "ānpái",
                    "vietnamese": "sắp xếp",
                    "hsk_level": 4,
                    "source_name": "Demo",
                    "source_external_id": "arrange",
                    "source_version": "1",
                    "license": "Own content",
                },
            },
        }
        report = validate_package(
            [item, item, {"kind": "scenario", "external_id": "wrong", "content": {}}]
        )
        self.assertEqual(report[0]["errors"], [])
        self.assertTrue(report[1]["errors"])
        self.assertTrue(report[2]["errors"])

    def test_practice_state_schema_rejects_invalid_mode(self):
        schema = validator({"$ref": "#/components/schemas/PracticeSessionPayload"})
        self.assertTrue(schema.is_valid({"mode": "meaning", "runs": {}}))
        self.assertFalse(schema.is_valid({"mode": "untrusted", "runs": {}}))


class CoachDeadlineTests(unittest.IsolatedAsyncioTestCase):
    async def test_primary_timeout_reaches_fallback_within_budget(self):
        class Slow:
            async def _generate(self, *args, **kwargs):
                await asyncio.sleep(60)

        class Backup:
            model = "fixture-backup"

            async def generate(self, task, context):
                return {"summary_vi": "Thử lại", "examples": [], "correction": None}

        started = time.monotonic()
        output, provider, model = await VocabularyCoach(
            None, None, Slow(), "fixture", Backup()
        )._generate("fixture")
        self.assertEqual(provider, "openrouter")
        self.assertEqual(model, "fixture-backup")
        self.assertEqual(output["summary_vi"], "Thử lại")
        self.assertLess(time.monotonic() - started, 16)
