import hashlib
import io
import unittest
from contextlib import asynccontextmanager
from datetime import UTC, datetime
from unittest.mock import AsyncMock, patch
from uuid import uuid4

from fastapi.testclient import TestClient
from PIL import Image, PngImagePlugin

from app.core.errors import ApiError
from app.core.ports import Access, Call, Identity, Media, Result
from app.features.media.learning_images import LearningImages, normalize_image
from app.features.review.reviews import card_dto
from app.main import create_app
from test_api import FixtureBackend, FixtureVerifier, png


class ImageHttpFixture(FixtureBackend):
    async def execute(self, call):
        self.calls.append(call)
        return Result(
            200, {"media_id": str(call.identity.user_id), "width": 16, "height": 16}
        )


class LearningImageTests(unittest.IsolatedAsyncioTestCase):
    def test_normalization_removes_source_metadata(self):
        data = io.BytesIO()
        info = PngImagePlugin.PngInfo()
        info.add_text("private", "metadata to strip")
        Image.new("RGBA", (50, 40), "#0033AA66").save(data, "PNG", pnginfo=info)
        normalized, width, height = normalize_image(Media(data.getvalue(), "image/png"))
        self.assertEqual(
            (normalized.content_type, width, height), ("image/webp", 50, 40)
        )
        with Image.open(io.BytesIO(normalized.data)) as image:
            self.assertEqual(image.size, (50, 40))
            self.assertIn("A", image.getbands())
            self.assertNotIn("private", image.info)

    def test_upload_http_rejects_wrong_type_oversize_and_non_admin(self):
        backend = ImageHttpFixture()
        headers = {"Authorization": "Bearer learner-a", "Idempotency-Key": str(uuid4())}
        endpoint = "/v1/admin/learning-images"
        with TestClient(
            create_app(verifier=FixtureVerifier(), backend=backend)
        ) as client:
            denied = client.post(
                endpoint,
                headers=headers,
                files={"file": ("image.png", png(), "image/png")},
            )
            self.assertEqual(denied.status_code, 403)
            backend.access_state = Access(
                live_session=True, role="admin", terms_required=False
            )
            for data, mime, status in [
                (png(), "image/jpeg", 415),
                (b"x" * (5 * 1024 * 1024 + 1), "image/png", 413),
                (b"not-an-image", "image/png", 422),
            ]:
                response = client.post(
                    endpoint, headers=headers, files={"file": ("image", data, mime)}
                )
                self.assertEqual(response.status_code, status, response.text)
            ok = client.post(
                endpoint,
                headers=headers,
                files={"file": ("image.png", png(), "image/png")},
            )
            self.assertEqual(ok.status_code, 200, ok.text)
            self.assertEqual(len(backend.calls), 1)

    async def test_ready_upload_replays_and_rejects_reused_key_for_different_bytes(
        self,
    ):
        actor, session, key, asset = [uuid4() for _ in range(4)]
        media = Media(png(), "image/png")
        call = Call(
            "uploadLearningImage",
            Identity(actor, session),
            {},
            {},
            key,
            None,
            media,
            "request",
        )
        row = {
            "id": asset,
            "fingerprint": hashlib.sha256(media.data).hexdigest(),
            "state": "ready",
            "width": 16,
            "height": 16,
        }
        service = self._service()
        with (
            patch(
                "app.features.media.learning_images.lock_owner", new_callable=AsyncMock
            ),
            patch(
                "app.features.media.learning_images.one",
                new=AsyncMock(return_value=row),
            ),
        ):
            result = await service.upload(call)
            self.assertTrue(result.replayed)
            self.assertEqual(result.body["media_id"], str(asset))
            row["fingerprint"] = "different"
            with self.assertRaises(ApiError) as error:
                await service.upload(call)
            self.assertEqual(error.exception.status, 409)
        service.storage.store.assert_not_awaited()

    async def test_unavailable_image_never_signs_storage_url(self):
        call = Call(
            "getLearningImage",
            Identity(uuid4(), uuid4()),
            {"media_id": uuid4()},
            {},
            None,
            None,
            None,
            "request",
        )
        service = self._service()
        with patch(
            "app.features.media.learning_images.one", new=AsyncMock(return_value=None)
        ) as query:
            with self.assertRaises(ApiError) as error:
                await service.learner_link(call)
            self.assertEqual(error.exception.status, 404)
            self.assertIn("a.owner_id", query.await_args.args[1])
            self.assertIn(call.identity.user_id, query.await_args.args[2])
        service.storage.sign.assert_not_awaited()

    def test_review_card_keeps_image_off_front(self):
        row = {
            "id": uuid4(),
            "item_id": uuid4(),
            "position": 1,
            "state": "pending",
            "content_snapshot": {
                "hanzi": "你好",
                "pinyin": "nǐ hǎo",
                "vietnamese": "xin chào",
                "note": None,
                "illustration": {
                    "media_id": str(uuid4()),
                    "alt": "Hai người chào nhau",
                },
                "example": {"hanzi": "你好！", "vietnamese": "Xin chào!"},
            },
            "revealed_at": None,
            "schedule_version": 1,
        }
        self.assertIsNone(card_dto(row)["illustration"])
        self.assertIsNone(card_dto(row)["example"])
        shown = card_dto({**row, "revealed_at": datetime.now(UTC)})
        self.assertEqual(shown["example"]["hanzi"], "你好！")

    @staticmethod
    def _service():
        class DatabaseFixture:
            @asynccontextmanager
            async def transaction(self, _identity):
                yield object()

        return LearningImages(DatabaseFixture(), AsyncMock(), AsyncMock())
