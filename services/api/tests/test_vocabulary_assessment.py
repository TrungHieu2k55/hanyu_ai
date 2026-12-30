import unittest

from app.core.errors import ApiError
from app.features.vocabulary.vocabulary_path import (
    grade_recall,
    draft_from,
    questions_for,
    assessment_for,
    public_question,
)


class VocabularyAssessmentTests(unittest.TestCase):
    def test_short_lesson_uses_four_distinct_questions(self):
        words = [
            {"entry_id":str(i), "hanzi":str(i), "vietnamese":str(i), "example_hanzi":f"{i}。"}
            for i in range(4)
        ]
        self.assertEqual(questions_for(words[:3]), [])
        questions = questions_for(words, "v3:meaning,fill,fill,fill,meaning:demo")
        self.assertEqual(len(questions), 4)
        self.assertEqual([q.get("kind", "meaning") for q in questions],
                         ["meaning", "fill", "fill", "fill"])
        answers = [q["correct"] for q in questions]
        draft = {"stage":"quiz", "index":3, "answers":answers}
        self.assertEqual(draft_from(draft, 4, 4), draft)
        with self.assertRaises(ApiError):
            draft_from({**draft, "index":4}, 4, 4)
        self.assertEqual(len(questions_for(words + [words[0]])), 4)

    def test_self_practice_modes_use_published_fields(self):
        word = {
            "hanzi":"茶", "vietnamese":"trà", "pinyin":"chá",
            "example_hanzi":"我喝茶。", "example_tokens":["我","喝","茶。"],
            "illustration":{"media_id":"approved"},
        }
        for mode, answer in {
            "meaning":"trà", "matching":"trà", "listening":"茶", "hanzi":"茶",
            "fill":"茶", "pinyin":" Ch Á ", "sentence":"我喝茶。", "image":"茶",
        }.items():
            with self.subTest(mode=mode):
                self.assertEqual(grade_recall(mode, word, answer),"correct")
                self.assertEqual(grade_recall(mode, word, "not the answer"),"incorrect")
                with self.assertRaises(ApiError):
                    grade_recall(mode, word, None)
        self.assertEqual(grade_recall("flashcard",word,None),"seen")
        with self.assertRaises(ApiError):
            grade_recall("flashcard",word,"茶")
        for mode, field in [("image","illustration"),("sentence","example_tokens")]:
            with self.assertRaises(ApiError):
                grade_recall(mode,{**word, field:None},"茶")
        with self.assertRaises(ApiError):
            grade_recall("fill",{**word,"example_hanzi":"我喝水。"},"茶")

    def test_seeded_questions_are_stable_and_feedback_matches_answer_key(self):
        words = [
            {"entry_id": str(i), "hanzi": str(i), "vietnamese": f"meaning {i}"}
            for i in range(10)
        ]
        legacy = questions_for(words)
        self.assertEqual([q["correct"] for q in legacy], [1, 2, 3, 0, 1])
        questions = questions_for(words, "new-revision")
        self.assertEqual(questions, questions_for(words, "new-revision"))
        self.assertNotEqual(questions, questions_for(words, "another-revision"))
        for query in questions:
            self.assertEqual(len(set(query["options"])), 4)
        answers = [q["correct"] for q in questions]
        answers[0] = (answers[0] + 1) % 4
        feedback = assessment_for("lesson-test", 2, questions, answers)
        self.assertEqual(feedback["revision"], 2)
        self.assertNotEqual(
            feedback["items"][0]["selected"], feedback["items"][0]["correct"]
        )
        self.assertTrue(
            all(item["selected"] == item["correct"] for item in feedback["items"][1:])
        )

    def test_versioned_quiz_mixes_fill_and_meaning_without_leaking_answer(self):
        words = [
            {
                "entry_id": str(i),
                "hanzi": hanzi,
                "vietnamese": str(i),
                "example_hanzi": "我学" + hanzi + "。",
            }
            for i, hanzi in enumerate("甲乙丙丁戊己庚辛壬癸")
        ]
        questions = questions_for(words, "v2:fixture")
        fill = [q for q in questions if q.get("kind") == "fill"]
        self.assertEqual(len(fill), 2)
        self.assertEqual(questions, questions_for(words, "v2:fixture"))
        for question in fill:
            public = public_question(question)
            self.assertNotIn("correct", public)
            self.assertNotIn(question["hanzi"], public["prompt"])
            self.assertEqual(
                question["options"][question["correct"]], question["hanzi"]
            )
