"""Local smoke for a full review and the real ONNX recognizer."""

import asyncio
import io
import os
import unittest
from pathlib import Path
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient
from PIL import Image, ImageDraw

from app.backend import PostgresBackend
from app.features.writing.cnn import OnnxModel
from app.main import create_app
from app.core.ports import Identity
from app.infrastructure.postgres import Database
from app.cli.register_cnn import register_model
from test_accounts_postgres import POLICIES
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens

ARTIFACTS = os.getenv("HANYU_DEMO_CNN_DIR")
VERSION = "casia-pahcc-d0-e30"
WEIGHTS_SHA = "aa38c318e13f51b3c6ad3bc731039a2eda407531fd464dd9a85cb56f5464ab47"
LABELS_SHA = "564b0aa0b9836703374161b96c0f0821b355d8f6cfb2488373f4a00ae97e5cfb"


def ink_png() -> bytes:
    image = Image.new("RGB", (128, 128), "white")
    draw = ImageDraw.Draw(image)
    draw.line([(70, 18), (63, 50), (48, 78), (22, 107)], fill="black", width=7)
    draw.line([(64, 57), (77, 78), (105, 104)], fill="black", width=7)
    output = io.BytesIO()
    image.save(output, format="PNG")
    return output.getvalue()


@unittest.skipUnless(DSN and ARTIFACTS, "Needs the isolated database and verified ONNX bundle")
class DemoSmoke(unittest.TestCase):
    def test_lesson_review_and_real_onnx(self):
        from hanyu_cnn.data import digest, load_classes

        self.assertIn("@127.0.0.1:", DSN)
        folder = Path(ARTIFACTS)
        model = OnnxModel(VERSION, str(folder / "model.onnx"), WEIGHTS_SHA)
        labels_path = folder / "class_map.json"
        self.assertEqual(digest(labels_path), LABELS_SHA)
        labels = load_classes(labels_path)
        self.assertEqual(len(labels), model.class_count)
        user = Identity(uuid4(), uuid4())
        with psycopg.connect(DSN, autocommit=True) as conn:
            status = register_model(
                conn,
                version=VERSION,
                checksum=WEIGHTS_SHA,
                preprocess_version=model.preprocess_version,
                labels=labels,
                publish=True,
            )
            self.assertEqual(status, "published")
            conn.execute("INSERT INTO auth.users VALUES (%s)", (user.user_id,))
            conn.execute(
                "INSERT INTO auth.sessions VALUES (%s, %s)",
                (user.session_id, user.user_id),
            )

        app = create_app(
            verifier=TestTokens({"learner": user}),
            backend=PostgresBackend(
                Database(DSN, bytes(range(32)), TERMS),
                FixtureImages(),
                policies=POLICIES,
                cnn_model=model,
            ),
        )

        def checked(response, status):
            self.assertEqual(response.status_code, status, response.text)
            return response.json()

        def post(client, path, body=None, **kwargs):
            headers = {"Authorization": "Bearer learner", "Idempotency-Key": str(uuid4())}
            return client.post(path, headers=headers, json=body, **kwargs)

        with TestClient(
            app, backend_options={"loop_factory": asyncio.SelectorEventLoop}
        ) as client:
            headers = {"Authorization": "Bearer learner"}
            checked(post(client, "/v1/me/bootstrap", {
                "display_name": "Demo",
                "terms_version": TERMS,
                "training_policy_version": POLICIES["training_policy_version"],
                "training_opt_in": False,
            }), 201)
            lesson = checked(client.get("/v1/study/lessons/grammar-ma", headers=headers), 200)
            checked(post(client, "/v1/study/lessons/grammar-ma/attempts", {
                "revision": lesson["revision"],
                "answer": "a",
            }), 200)
            checked(post(client, "/v1/learning-items", {
                "source": {
                    "kind": "personal_new",
                    "personal": {
                        "hanzi": "学生",
                        "pinyin": "xuésheng",
                        "vietnamese": "học sinh",
                        "source": {"kind": "manual"},
                    },
                },
            }), 201)
            queue = checked(client.get("/v1/reviews/queue", headers=headers), 200)
            self.assertEqual(queue["due_count"], 1)
            session = checked(post(client, "/v1/reviews/sessions", {"limit": 20}), 201)
            card = session["cards"][0]
            self.assertEqual(card["hanzi"], "学生")
            path = f"/v1/reviews/session-items/{card['session_item_id']}"
            revealed = checked(post(client, path + "/reveal"), 200)
            self.assertEqual(revealed["vietnamese"], "học sinh")
            rated = checked(post(client, path + "/ratings", {
                "quality": 4,
                "expected_schedule_version": card["schedule_version"],
            }), 201)
            self.assertEqual(rated["session"]["status"], "completed")
            self.assertTrue(rated["schedule"]["due_at"])
            dashboard = checked(client.get("/v1/dashboard", headers=headers), 200)
            self.assertEqual(dashboard["studied_words"], 1)

            prediction = checked(post(
                client,
                "/v1/handwriting/predict",
                files={"image": ("ink.png", ink_png(), "image/png")},
            ), 200)
            self.assertEqual(prediction["model_version"], VERSION)
            self.assertGreaterEqual(len(prediction["candidates"]), 3)
            target = next(candidate for candidate in prediction["candidates"] if candidate["hanzi"] == "人")
            result = checked(post(
                client,
                f"/v1/handwriting/predictions/{prediction['id']}/confirm",
                {"character_id": target["character_id"]},
            ), 200)
            self.assertEqual(result["confirmed_character_id"], target["character_id"])
            print("Demo passed: one review, next due date, and ONNX top 3:", [c["hanzi"] for c in prediction["candidates"]], flush=True)
