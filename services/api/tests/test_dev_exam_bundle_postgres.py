
import os
import unittest
from datetime import datetime, timedelta
from pathlib import Path

from app.cli.import_dev_exams import import_drafts, read_drafts
import test_exam_postgres as exam_fixture
from test_ocr_postgres import DSN


@unittest.skipUnless(
    DSN and os.getenv("HANYU_DEV_EXAM_MANIFEST"),
    "Requires the isolated PostgreSQL fixture and the exported dev exam bundle.",
)
class DevExamBundleTests(unittest.TestCase):
    def test_bundle_import_publication_and_attempts(self):
        manifest = Path(os.environ["HANYU_DEV_EXAM_MANIFEST"])
        root = Path(__file__).resolve().parents[3]
        audio = root / "apps/hanyu_app/assets/dev_exam_audio"
        drafts = read_drafts(manifest, audio)
        fixture = exam_fixture.ExamTests("test_exam_projection_resumption_revision_and_score")
        fixture.dsn = os.getenv("HANYU_BUNDLE_TEST_DATABASE_URL") or DSN
        self.addCleanup(fixture.doCleanups)
        fixture.setUp()
        fixture.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (fixture.users["b"].user_id,),
        )
        seed = root / "supabase/seed/dev-exam-drafts.sql"
        fixture.conn.execute(seed.read_text(encoding="utf-8"))

        client = fixture.client
        client.headers["Authorization"] = "Bearer b"
        import_drafts(client, drafts)
        count = fixture.conn.execute(
            "SELECT count(*) FROM app.admin_media_uploads WHERE kind='learning_audio'"
        ).fetchone()[0]
        self.assertEqual(count, 60)
        messages = []
        import_drafts(client, drafts, report=messages.append)
        self.assertEqual(len(messages), 6)
        self.assertTrue(all("already imported" in line for line in messages))
        self.assertEqual(
            fixture.conn.execute("SELECT count(*) FROM app.test_revisions").fetchone()[0],
            12,
        )

        def request(method, path, status=200, actor="a", **kwargs):
            res = client.request(method, path, headers=fixture.headers(actor), **kwargs)
            self.assertEqual(res.status_code, status, res.text)
            return res.json()

        visible = request("GET", "/v1/tests")
        self.assertEqual([item["hsk_level"] for item in visible["items"]], [1])
        admin_items = request("GET", "/v1/admin/tests", actor="b")["items"]
        self.assertEqual(len(admin_items), 6)
        for item in admin_items:
            self.assertEqual(item["latest"]["status"], "draft")
            path = f"/v1/admin/content/tests/revisions/{item['latest']['id']}/transitions"
            for before, target in (("draft", "in_review"), ("in_review", "published")):
                request(
                    "POST", path, actor="b",
                    json={"expected_status": before, "target_status": target},
                )

        catalog = request("GET", "/v1/tests")["items"]
        self.assertEqual([item["hsk_level"] for item in catalog], list(range(1, 7)))
        for draft, exam in zip(drafts, catalog, strict=True):
            attempt = request(
                "POST", "/v1/test-attempts", 201, json={"test_id": exam["id"]}
            )
            path = f"/v1/test-attempts/{attempt['id']}"
            questions = attempt["questions"]
            self.assertEqual(len(questions), 20)
            self.assertEqual(
                datetime.fromisoformat(attempt["deadline_at"])
                - datetime.fromisoformat(attempt["started_at"]),
                timedelta(minutes=20),
            )
            for position, question in enumerate(questions, 1):
                self.assertNotIn("correct_index", question)
                self.assertNotIn("explanation", question)
                if position <= 10:
                    media = question["audio_media_id"]
                    self.assertIsNotNone(media)
                    request("GET", f"/v1/media/{media}/url")
                else:
                    self.assertIsNone(question["audio_media_id"])
            for offset in (0, 10):
                request(
                    "PUT",
                    f"{path}/answers/{questions[offset]['id']}",
                    json={
                        "selected_index": draft.questions[offset]["correct_index"],
                        "expected_answer_version": 0,
                    },
                )
            resumed = request("GET", path)
            self.assertEqual(len(resumed["answers"]), 2)
            payload = {"expected_version": resumed["version"], "confirm": True}
            result = request("POST", path + "/submit", json=payload)
            self.assertEqual((result["score"], result["listening_score"], result["reading_score"]), (10, 5, 5))
            self.assertEqual(sum(row["selected_index"] is None for row in result["answers"]), 18)
            self.assertEqual(result["answers"][0]["options"], draft.questions[0]["options"])
            self.assertEqual(result, request("POST", path + "/submit", json=payload))
            self.assertEqual(result, request("GET", path + "/result"))
