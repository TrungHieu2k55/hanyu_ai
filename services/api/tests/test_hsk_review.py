import unittest
from unittest.mock import AsyncMock

from app.core.contract import CONTRACT, validator
from app.core.errors import ApiError
from app.features.vocabulary.vocabulary_coach import VocabularyCoach


class ExamReviewTests(unittest.IsolatedAsyncioTestCase):
    async def test_review(self):
        provider = AsyncMock()
        coach = VocabularyCoach(None, None, provider, "test")
        operation = CONTRACT["paths"]["/v1/exams/review"]["post"]
        request = validator(operation["requestBody"]["content"]["application/json"]["schema"])
        response = validator(operation["responses"]["200"]["content"]["application/json"]["schema"])
        task = dict(item="游泳", reference="他会游泳。", answer="我喜欢游泳。", level=3, minimum=1)
        request.validate(task)
        self.assertFalse(request.is_valid(dict(task, level=7)))
        provider._generate.return_value = dict(score=90, feedback="Đúng ngữ pháp.")
        result = await coach._review_exam(task)
        response.validate(result)
        self.assertEqual(result["score"], 90)
        self.assertIsNone((await coach._review_exam(dict(task, minimum=0)))["score"])
        provider._generate.return_value = dict(score=101, feedback="x")
        with self.assertRaises(ApiError):
            await coach._review_exam(task)
