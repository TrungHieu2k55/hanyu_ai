import base64
import hashlib
import asyncio
import os
import unittest
from unittest.mock import patch
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient

from app.backend import PostgresBackend
from app.core.ports import Identity
from app.features.ocr.cleanup_ocr import clean_batch
from app.infrastructure.postgres import Database
from app.main import create_app
from test_api import png
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens


@unittest.skipUnless(
    DSN, "Set HANYU_TEST_DATABASE_URL on an isolated migrated test database"
)
class LearningImagePostgresTests(unittest.TestCase):
    def setUp(self):
        self.storage = FixtureImages()
        self.db = Database(DSN, bytes(range(32)), TERMS)
        self.conn = psycopg.connect(DSN, autocommit=True)
        self.addCleanup(self.conn.close)
        users = {
            role: Identity(uuid4(), uuid4()) for role in ("admin", "learner", "other")
        }
        for name, user in users.items():
            role = "admin" if name == "admin" else "learner"
            self.conn.execute(
                "INSERT INTO auth.users (id) VALUES (%s)", (user.user_id,)
            )
            self.conn.execute(
                "INSERT INTO auth.sessions (id,user_id) VALUES (%s,%s)",
                (user.session_id, user.user_id),
            )
            self.conn.execute(
                "INSERT INTO app.profiles (id,owner_id,display_name,role) VALUES (%s,%s,%s,%s)",
                (user.user_id, user.user_id, name, role),
            )
            op = uuid4()
            self.conn.execute(
                """INSERT INTO app.operations (id,owner_id,operation,client_key,payload_hash,status)
                VALUES (%s,%s,'profile.bootstrap',%s,%s,'completed')""",
                (op, user.user_id, uuid4(), "0" * 64),
            )
            self.conn.execute(
                """INSERT INTO app.consent_events (owner_id,purpose,policy_version,granted,operation_id)
                VALUES (%s,'terms',%s,true,%s)""",
                (user.user_id, TERMS, op),
            )
        self.client = TestClient(
            create_app(
                verifier=TestTokens(users),
                backend=PostgresBackend(
                    self.db,
                    self.storage,
                    illustration_storage=self.storage,
                    learning_storage=self.storage,
                ),
            ),
            backend_options={"loop_factory": asyncio.SelectorEventLoop},
        )
        self.addCleanup(self.client.close)

    def headers(self, role="admin", key=None):
        return {
            "Authorization": f"Bearer {role}",
            "Idempotency-Key": str(key or uuid4()),
        }

    def post(self, route, body, status=201, *, role="admin"):
        response = self.client.post(route, headers=self.headers(role), json=body)
        self.assertEqual(response.status_code, status, response.text)
        return response.json()

    def get(self, route, status=200, *, role="learner"):
        response = self.client.get(route, headers=self.headers(role))
        self.assertEqual(response.status_code, status, response.text)
        return response.json()

    def upload(self, color, key=None):
        response = self.client.post(
            "/v1/admin/learning-images",
            headers=self.headers(key=key),
            files={"file": ("sample.png", png(color), "image/png")},
        )
        self.assertEqual(response.status_code, 200, response.text)
        return {
            "media_id": response.json()["media_id"],
            "alt": f"Ảnh thử {color}",
            "source": "Nội bộ",
        }

    def publish(self, group, revision):
        route = f"/v1/admin/content/{group}/revisions/{revision['id']}/transitions"
        self.post(
            route, {"expected_status": "draft", "target_status": "in_review"}, 200
        )
        self.post(
            route, {"expected_status": "in_review", "target_status": "published"}, 200
        )

    def test_package_checks_media_and_preserves_word_revision(self):
        url = "/v1/admin/content-packages"
        slug = "media-" + uuid4().hex
        content = {
            "pinyin_display": "túhuà",
            "vietnamese": "tranh",
            "hsk_level": 1,
            "source_name": "QA",
            "source_external_id": slug,
            "source_version": "1",
            "license": "fixture",
            "study_details": {"topic": "Hội họa", "radical": "囗"},
            "illustration": {
                "media_id": str(uuid4()),
                "alt": "tranh",
                "source": "fixture",
            },
        }
        item = {
            "kind": "word",
            "external_id": slug,
            "content": {
                "hanzi": "图画",
                "reading_key": "tu2hua4",
                "content": content,
            },
        }
        body = {"package_key": slug, "version": "1", "items": [item]}
        self.assertEqual(self.post(url, body, 200)["status"], "invalid")
        content["illustration"] = self.upload("purple")
        ready = self.post(url, body, 200)
        self.assertEqual(ready["status"], "validated")
        result = self.post(
            url + "/" + ready["id"] + "/commit", {"hash": ready["hash"]}, 200
        )
        revision = result["items"][0]["revision_id"]
        stored = self.conn.execute(
            "SELECT illustration,study_details,status FROM app.vocabulary_revisions WHERE id=%s",
            (revision,),
        ).fetchone()
        self.assertEqual(
            stored, (content["illustration"], content["study_details"], "draft")
        )
        self.publish("vocabulary", {"id": revision})
        related = {"kind": "confusable", "entry_id": result["items"][0]["entry_id"]}
        content["source_external_id"] = slug + "-related"
        content["study_details"]["related"] = [related]
        item["content"].update(hanzi="图书", reading_key="tu2shu1")
        content.update(pinyin_display="túshū", vietnamese="sách")
        linked = self.post("/v1/admin/vocabulary", item["content"])
        self.assertEqual(linked["content"]["study_details"]["related"], [related])
        self.assertEqual(linked["latest"]["status"], "draft")
        content["study_details"]["related"] = [related, related]
        self.post(
            "/v1/admin/vocabulary/" + linked["entry_id"] + "/revisions",
            {"expected_latest_revision": 1, "content": content},
            422,
        )
        content["study_details"]["related"] = [
            {**related, "entry_id": linked["entry_id"]}
        ]
        self.post(
            "/v1/admin/vocabulary/" + linked["entry_id"] + "/revisions",
            {"expected_latest_revision": 1, "content": content},
            422,
        )
        content["study_details"].pop("related")
        content.update(
            pinyin_display="túhuà", vietnamese="tranh", source_external_id=slug
        )
        item["content"].update(hanzi="图画", reading_key="tu2hua4")
        body["version"] = "2"
        content["illustration"] = self.upload("green")
        self.assertEqual(self.post(url, body, 200)["status"], "invalid")

    def test_vocabulary_scenario_and_attempt_images_follow_revisions(self):
        key = uuid4()
        first = self.upload("red", key)
        self.assertEqual(self.upload("red", key), first)
        second = self.upload("blue")
        orphan = self.upload("white")

        def signed(image):
            return "/v1/learning-images/" + image["media_id"]

        self.get(signed(first), 404)
        self.get(signed(first) + "/offline", 404)
        self.get("/v1/admin/learning-images/" + first["media_id"], 403)
        self.get("/v1/admin/learning-images/" + first["media_id"], role="admin")

        slug = "imageqa-" + uuid4().hex[:10]
        word = self.post(
            "/v1/admin/vocabulary",
            {
                "hanzi": "图画",
                "reading_key": "tu2hua4",
                "content": {
                    "pinyin_display": "túhuà",
                    "vietnamese": "Tranh",
                    "hsk_level": 1,
                    "source_name": "QA",
                    "source_external_id": slug,
                    "source_version": "1",
                    "license": "Nội bộ",
                    "illustration": first,
                },
            },
        )
        word_id = word["entry_id"]
        first_revision = word["latest"]
        self.publish("vocabulary", first_revision)
        self.get(signed(first))
        offline = self.get(signed(first) + "/offline")
        self.assertEqual(offline["mime"], "image/webp")
        self.assertEqual(
            hashlib.sha256(base64.b64decode(offline["data"])).hexdigest(),
            offline["sha256"],
        )
        draft = self.post(
            f"/v1/admin/vocabulary/{word_id}/revisions",
            {
                "expected_latest_revision": 1,
                "content": {**word["content"], "illustration": second},
            },
        )
        self.get(signed(second), 404)
        self.assertEqual(
            self.get(f"/v1/vocabulary/{word_id}")["illustration"]["media_id"],
            first["media_id"],
        )
        self.publish("vocabulary", draft["latest"])
        self.get(signed(first), 404)
        self.get(signed(second))
        historical = self.get(
            f"/v1/admin/catalog/vocabulary/{word_id}/revisions/{first_revision['id']}",
            role="admin",
        )
        self.assertEqual(historical["content"]["illustration"], first)

        scenario = self.post(
            "/v1/admin/scenarios",
            {
                "title": "Ảnh bìa QA",
                "scenario_id": slug,
                "content": {
                    "learner_role": "Khách",
                    "ai_role": "Người bán",
                    "goal": "Tập chào",
                    "opening": {
                        "hanzi": "你好",
                        "pinyin": "nǐ hǎo",
                        "vietnamese": "Xin chào",
                    },
                    "system_prompt": "Chào khách.",
                    "source": "QA",
                    "license": "Nội bộ",
                    "vocabulary_entry_ids": [],
                    "hsk_level": 1,
                    "illustration": second,
                },
            },
        )
        self.publish("scenarios", scenario["latest"])
        listed = self.get("/v1/roleplay/scenarios")["items"]
        self.assertEqual(
            next(s for s in listed if s["id"] == slug)["illustration"]["media_id"],
            second["media_id"],
        )

        audio = uuid4()
        self.conn.execute(
            "INSERT INTO app.learning_audio (id,object_key) VALUES (%s,%s)",
            (audio, f"exams/{slug}.wav"),
        )
        questions = [
            {
                "position": n,
                "kind": "listening" if n <= 10 else "reading",
                "prompt": f"Câu {n}",
                "options": ["A", "B", "C", "D"],
                "correct_index": 0,
                "explanation": "Đáp án A",
                "audio_media_id": str(audio) if n <= 10 else None,
                **(
                    {"illustration": first, "illustration_required": True}
                    if n == 11
                    else {}
                ),
            }
            for n in range(1, 21)
        ]
        content = {
            "source": "QA",
            "license": "Nội bộ",
            "duration_seconds": 1200,
            "questions": questions,
        }
        exam = self.post(
            "/v1/admin/tests", {"title": slug, "hsk_level": 1, "content": content}
        )
        with patch.dict(os.environ, {"HANYU_ENABLE_REQUIRED_EXAM_IMAGES": "1"}):
            self.publish("tests", exam["latest"])
        self.get(signed(first), 404)
        attempt = self.post(
            "/v1/test-attempts", {"test_id": exam["test_id"]}, role="learner"
        )
        self.get(signed(first))
        self.get(signed(first), 404, role="other")
        removed = self.post(
            f"/v1/admin/tests/{exam['test_id']}/revisions",
            {
                "expected_latest_revision": 1,
                "content": {
                    **content,
                    "questions": [
                        {**q, "illustration": None, "illustration_required": False}
                        for q in questions
                    ],
                },
            },
        )
        self.publish("tests", removed["latest"])
        resumed = self.get(f"/v1/test-attempts/{attempt['id']}")
        self.assertEqual(
            resumed["questions"][10]["illustration"]["media_id"], first["media_id"]
        )
        self.get(signed(first))

        self.conn.execute(
            "UPDATE app.learning_images SET expires_at=clock_timestamp()-interval '1 hour' WHERE id IN (%s,%s,%s)",
            tuple(img["media_id"] for img in (first, second, orphan)),
        )
        asyncio.run(
            clean_batch(self.db, self.storage, illustration_storage=self.storage),
            loop_factory=asyncio.SelectorEventLoop,
        )
        self.get(signed(first))
        self.get(signed(second))
        self.get("/v1/admin/learning-images/" + orphan["media_id"], 404, role="admin")
