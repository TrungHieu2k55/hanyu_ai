import asyncio
import json
import unittest
from datetime import UTC, datetime, timedelta
from uuid import uuid4

import psycopg
from fastapi.testclient import TestClient
from psycopg.types.json import Jsonb
from test_accounts_postgres import POLICIES
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens

from app.backend import PostgresBackend
from app.core.ports import Identity
from app.features.admin.learning_report import build_report, percent
from app.infrastructure.postgres import Database
from app.main import create_app

PATH = "/v1/admin/learning-report"


class ReportTests(unittest.TestCase):
    def raw(self, **changes):
        recall = {
            "reviews": 40, "remembered": 30, "learners": 4,
            "previous_reviews": 19, "previous_remembered": 19, "previous_learners": 9,
        }
        return {
            "from": "2026-12-01", "to": "2026-12-30",
            "learners": {"total": 9, "new": 1, "active": 4}, "daily": [],
            "returning": {"week_eligible": 8, "week_back": 3, "month_eligible": 4, "month_back": 4},
            "recall": recall,
            "recall_steps": [{"label": "1", "reviews": 400, "remembered": 1, "learners": 2}],
            "exams": {"takers": 6, "compared": 5, "improved": 4, "first_average": 50.0, "latest_average": 62.5},
            "words": [{"wrong": 2, "total": 3}], "questions": [],
            **changes,
        }

    def test_small_groups_get_no_percentage(self):
        report = build_report(self.raw())
        self.assertEqual(report["returning"]["week"], {"eligible": 8, "percent": 38})
        self.assertEqual(report["returning"]["month"], {"eligible": 4, "percent": None})
        self.assertEqual(report["recall"]["percent"], 75)
        self.assertIsNone(report["recall"]["previous_percent"])
        self.assertIsNone(report["recall"]["steps"][0]["percent"])
        self.assertEqual(report["words"][0]["percent"], 67)
        few = self.raw(exams={**self.raw()["exams"], "compared": 4})
        self.assertEqual(
            build_report(few)["exams"],
            {"takers": 6, "compared": 4, "improved": None, "first_average": None, "latest_average": None},
        )
        self.assertEqual([percent(0, 3), percent(1, 200), percent(3, 3)], [0, 1, 100])


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class ReportApiTests(unittest.TestCase):
    def setUp(self):
        self.conn = psycopg.connect(DSN, autocommit=True, prepare_threshold=None)
        self.addCleanup(self.conn.close)
        self.users = {actor: Identity(uuid4(), uuid4()) for actor in ("a", "b")}
        self.client = TestClient(
            create_app(
                verifier=TestTokens(self.users),
                backend=PostgresBackend(
                    Database(DSN, bytes(range(32)), TERMS), FixtureImages(), policies=POLICIES
                ),
            ),
            backend_options={"loop_factory": asyncio.SelectorEventLoop},
        )
        self.addCleanup(self.client.close)
        for actor, user in self.users.items():
            self.conn.execute("INSERT INTO auth.users VALUES (%s)", (user.user_id,))
            self.conn.execute(
                "INSERT INTO auth.sessions (id,user_id) VALUES (%s,%s)",
                (user.session_id, user.user_id),
            )
            response = self.client.post(
                "/v1/me/bootstrap",
                headers={"Authorization": f"Bearer {actor}", "Idempotency-Key": str(uuid4())},
                json={
                    "display_name": actor, "terms_version": TERMS,
                    "training_policy_version": POLICIES["training_policy_version"],
                    "training_opt_in": False,
                },
            )
            self.assertEqual(response.status_code, 201, response.text)
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s", (self.users["a"].user_id,)
        )

    def get(self, actor, query=""):
        return self.client.get(PATH + query, headers={"Authorization": f"Bearer {actor}"})

    def test_only_an_admin_reads_the_report(self):
        for days in (7, 30, 90):
            response = self.get("a", f"?days={days}")
            self.assertEqual(response.status_code, 200, response.text)
            report = response.json()["report"]
            self.assertEqual(len(report["daily"]), days)
            self.assertNotIn(str(self.users["b"].user_id), response.text)
        self.assertEqual(len(self.get("a").json()["report"]["daily"]), 30)
        self.assertEqual(self.get("b").status_code, 403)
        self.assertEqual(self.get("a", "?days=8").status_code, 422)
        # The function checks the role itself, whoever calls it.
        with self.assertRaises(psycopg.errors.InsufficientPrivilege), self.conn.transaction():
            self.conn.execute(
                "SELECT set_config('app.actor_id', %s, true)", (str(self.users["b"].user_id),)
            )
            self.conn.execute("SELECT app_private.learning_effectiveness(30)")

    def test_page_is_told_when_the_sql_file_is_missing(self):
        self.conn.execute(
            "ALTER FUNCTION app_private.learning_effectiveness(integer) RENAME TO learning_effectiveness_off"
        )
        try:
            response = self.get("a")
        finally:
            self.conn.execute(
                "ALTER FUNCTION app_private.learning_effectiveness_off(integer) RENAME TO learning_effectiveness"
            )
        self.assertEqual(response.json(), {"ready": False, "report": None})

    def test_totals_match_known_learning_history(self):
        """Known rows in a transaction that is rolled back, on the test database."""
        noon = datetime.now(UTC).replace(hour=5, minute=0, second=0, microsecond=0)
        noon -= timedelta(days=1)
        today = datetime.now(UTC) + timedelta(hours=7)
        offset = (today.date() - noon.date()).days

        def ago(days):
            return noon - timedelta(days=days - offset)

        conn = self.conn
        run = conn.execute
        with conn.transaction(force_rollback=True):
            # Skip foreign keys so that only the rows being counted are needed.
            run("SET LOCAL session_replication_role = replica")
            for table in ("activity_events", "review_events", "study_attempts",
                          "vocabulary_path_progress", "test_answers", "test_attempts"):
                run(f"DELETE FROM app.{table}")
            admin = self.users["a"].user_id
            run("DELETE FROM app.profiles WHERE id<>%s", (admin,))

            def learner(joined):
                user = uuid4()
                run("""INSERT INTO app.profiles(id,owner_id,display_name,created_at)
                       VALUES (%s,%s,'Tên riêng',%s)""", (user, user, ago(joined)))
                return user

            def review(user, item, day, quality, minute=0):
                event = uuid4()
                at = ago(day) + timedelta(minutes=minute)
                run("""INSERT INTO app.review_events(id,owner_id,item_id,session_item_id,operation_id,
                       quality,before_state,after_state,accepted_at)
                       VALUES (%s,%s,%s,%s,%s,%s,'{}','{}',%s)""",
                    (event, user, item, uuid4(), uuid4(), quality, at))
                run("INSERT INTO app.activity_events(owner_id,review_event_id,occurred_at) VALUES (%s,%s,%s)",
                    (user, event, at))

            entry, revision = uuid4(), uuid4()
            run("INSERT INTO app.vocabulary(id,hanzi,reading_key,sense_id,published_revision_id) VALUES (%s,'难','nan2',%s,%s)",
                (entry, uuid4(), revision))
            run("""INSERT INTO app.vocabulary_revisions(id,entry_id,revision,status,pinyin_display,vietnamese,
                   hsk_level,source_name,source_external_id,source_version,license,content_hash,reviewed_at,published_at)
                   VALUES (%s,%s,1,'published','nán','khó',1,'fixture',%s,'1','test',%s,now(),now())""",
                (revision, entry, str(entry), "0" * 64))
            test_id, test_revision, question = uuid4(), uuid4(), uuid4()
            level = 1
            run("DELETE FROM app.tests WHERE hsk_level=1")
            run("INSERT INTO app.tests(id,hsk_level,title) VALUES (%s,%s,'Đề mẫu')", (test_id, level))
            run("INSERT INTO app.test_revisions(id,test_id,revision,source,license) VALUES (%s,%s,1,'f','f')",
                (test_revision, test_id))
            run("""INSERT INTO app.questions(id,test_revision_id,position,kind,prompt,options)
                   VALUES (%s,%s,11,'reading','Chọn nghĩa',%s)""",
                (question, test_revision, Jsonb(["a", "b", "c", "d"])))
            run("INSERT INTO app_private.answer_keys(question_id,correct_index,explanation) VALUES (%s,0,'x')",
                (question,))

            def exam(user, day, score, choice, status="submitted"):
                attempt = uuid4()
                at = ago(day)
                run("""INSERT INTO app.test_attempts(id,owner_id,operation_id,test_id,test_revision_id,status,
                       started_at,deadline_at,submitted_at,score,listening_score,reading_score)
                       VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,0,%s)""",
                    (attempt, user, uuid4(), test_id, test_revision, status, at - timedelta(minutes=10),
                     at + timedelta(minutes=10), at, score, score))
                run("""INSERT INTO app.test_answers(owner_id,attempt_id,test_revision_id,question_id,selected_index,
                       answer_version,accepted_at,last_operation_id) VALUES (%s,%s,%s,%s,%s,1,%s,%s)""",
                    (user, attempt, test_revision, question, choice, at, uuid4()))
                if choice is not None:
                    run("INSERT INTO app.activity_events(owner_id,test_attempt_id,occurred_at) VALUES (%s,%s,%s)",
                        (user, attempt, at))

            # Five learners joined 40 days ago. All forget the word twice, then
            # remember it four times. Two come back in week 2 and one in week 5.
            people = [learner(40) for _ in range(5)]
            for number, user in enumerate(people):
                item = uuid4()
                run("""INSERT INTO app.learning_items(id,owner_id,entry_id,vocabulary_revision_id)
                       VALUES (%s,%s,%s,%s)""", (item, user, entry, revision))
                for step, quality in enumerate((0, 0, 4, 4, 4, 5)):
                    review(user, item, 2, quality, step)
                exam(user, 50, 30, 1)
                exam(user, 1, 50 if number < 4 else 20, 1 if number < 3 else 0)
                # Time ran out without an answer: not a real latest score.
                exam(user, 0, 0, None, "timed_out")
            run("INSERT INTO app.study_attempts(owner_id,client_key,payload_hash,lesson_id,revision,correct,feedback,created_at) VALUES (%s,%s,'h','l',1,true,'f',%s)",
                (people[0], uuid4(), ago(40 - 7)))
            run("INSERT INTO app.study_attempts(owner_id,client_key,payload_hash,lesson_id,revision,correct,feedback,created_at) VALUES (%s,%s,'h','l',1,true,'f',%s)",
                (people[1], uuid4(), ago(40 - 13)))
            run("INSERT INTO app.study_attempts(owner_id,client_key,payload_hash,lesson_id,revision,correct,feedback,created_at) VALUES (%s,%s,'h','l',1,true,'f',%s)",
                (people[2], uuid4(), ago(40 - 28)))
            learner(3)  # Joined recently and has not studied.
            review(admin, uuid4(), 1, 0)  # The admin's own study is not counted.
            review(people[0], uuid4(), 45, 0)  # Outside the 30 days.

            run("SELECT set_config('app.actor_id', %s, true)", (str(admin),))
            raw = run("SELECT app_private.learning_effectiveness(30)").fetchone()[0]

        self.assertNotIn("Tên riêng", json.dumps(raw, ensure_ascii=False))
        self.assertEqual(raw["learners"], {"total": 6, "new": 1, "active": 5})
        days = [row["active"] for row in raw["daily"]]
        self.assertEqual(len(days), 30)
        self.assertEqual(days[-3], 5)
        self.assertEqual(days[-2], 5)
        self.assertEqual(sum(days), 5 + 5 + 2)  # One learner on days 27 and 12.
        self.assertEqual(
            raw["returning"],
            {"week_eligible": 5, "week_back": 2, "month_eligible": 5, "month_back": 1},
        )
        self.assertEqual(
            raw["recall"],
            {"reviews": 30, "remembered": 20, "learners": 5,
             "previous_reviews": 1, "previous_remembered": 0, "previous_learners": 1},
        )
        self.assertEqual(
            [(s["label"], s["reviews"], s["remembered"]) for s in raw["recall_steps"]],
            [("1", 5, 0), ("2", 5, 0), ("3", 5, 5), ("4-5", 10, 10), ("6+", 5, 5)],
        )
        self.assertEqual(
            raw["exams"],
            {"takers": 5, "compared": 5, "improved": 4, "first_average": 30.0, "latest_average": 44.0},
        )
        self.assertEqual(
            [(w["hanzi"], w["learners"], w["total"], w["wrong"]) for w in raw["words"]],
            [("难", 5, 30, 10)],
        )
        self.assertEqual(
            [(q["position"], q["learners"], q["total"], q["wrong"]) for q in raw["questions"]],
            [(11, 5, 5, 3)],
        )
