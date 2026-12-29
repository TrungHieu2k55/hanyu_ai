import re
import unittest
from pathlib import Path
from uuid import uuid4

import psycopg
from psycopg.types.json import Jsonb
from test_ocr_postgres import DSN

from app.features.admin.learning_report import build_report

DEMO = Path(__file__).parents[3] / "supabase" / "demo"
TABLES = (
    "auth.users", "app.profiles", "app.operations", "app.learning_items", "app.review_schedules",
    "app.review_sessions", "app.review_session_items", "app.review_events", "app.activity_events",
    "app.test_attempts", "app.test_answers",
)


def script(name):
    """The file without its own transaction, so the test can roll everything back."""
    return re.sub(r"(?m)^(BEGIN|COMMIT);$", "", (DEMO / name).read_text("utf-8"))


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class DemoLearnerTests(unittest.TestCase):
    def test_demo_fills_the_report_and_leaves_no_trace(self):
        with psycopg.connect(DSN, autocommit=True, prepare_threshold=None) as conn:
            with conn.transaction(force_rollback=True):
                self.check(conn.execute)

    def check(self, run):
        # Columns as on Supabase, where a missing token breaks the user list.
        run("""ALTER TABLE auth.users ADD COLUMN email text, ADD COLUMN recovery_token text,
               ADD COLUMN raw_user_meta_data jsonb, ADD COLUMN email_confirmed_at timestamptz""")
        for number in range(12):
            entry, revision = uuid4(), uuid4()
            run("INSERT INTO app.vocabulary(id,hanzi,reading_key,sense_id) VALUES (%s,%s,'zi4',%s)",
                (entry, f"字{number}", uuid4()))
            run("""INSERT INTO app.vocabulary_revisions(id,entry_id,revision,status,pinyin_display,vietnamese,
                   hsk_level,source_name,source_external_id,source_version,license,content_hash,reviewed_at,published_at)
                   VALUES (%s,%s,1,'published','zì','chữ',1,'fixture',%s,'1','test',%s,now(),now())""",
                (revision, entry, str(entry), "0" * 64))
            run("UPDATE app.vocabulary SET published_revision_id=%s WHERE id=%s", (revision, entry))
        test, revision, audio = uuid4(), uuid4(), uuid4()
        run("INSERT INTO app.tests(id,hsk_level,title) VALUES (%s,1,'Đề mẫu')", (test,))
        run("INSERT INTO app.test_revisions(id,test_id,revision,source,license) VALUES (%s,%s,1,'f','f')",
            (revision, test))
        run("INSERT INTO app.learning_audio(id,object_key) VALUES (%s,%s)", (audio, f"exams/{audio}.mp3"))
        for position in range(1, 21):
            question, listening = uuid4(), position <= 10
            run("""INSERT INTO app.questions(id,test_revision_id,position,kind,prompt,options,audio_media_id)
                   VALUES (%s,%s,%s,%s,'Chọn',%s,%s)""",
                (question, revision, position, "listening" if listening else "reading",
                 Jsonb(["a", "b", "c", "d"]), audio if listening else None))
            run("INSERT INTO app_private.answer_keys(question_id,correct_index,explanation) VALUES (%s,1,'x')",
                (question,))
        run("UPDATE app.tests SET published_revision_id=%s WHERE id=%s", (revision, test))
        admin = uuid4()
        run("INSERT INTO auth.users(id) VALUES (%s)", (admin,))
        run("INSERT INTO app.profiles(id,owner_id,display_name,role) VALUES (%s,%s,'Admin','admin')", (admin, admin))

        def counts():
            return {t: run(f"SELECT count(*) FROM {t}").fetchone()[0] for t in TABLES}

        before = counts()
        run(script("demo_learners.sql"))
        first = counts()
        self.assertEqual(first["app.profiles"] - before["app.profiles"], 24)
        self.assertEqual(
            run("SELECT count(*) FROM auth.users WHERE recovery_token='' AND email LIKE 'demo-%'").fetchone()[0], 24
        )
        self.assertEqual(
            run("SELECT count(*) FROM app.activity_events WHERE occurred_at > now()").fetchone()[0], 0
        )
        run("SELECT set_config('app.actor_id', %s, true)", (str(admin),))
        for days in (7, 30, 90):
            raw = run("SELECT app_private.learning_effectiveness(%s)", (days,)).fetchone()[0]
            report = build_report(raw)
            with self.subTest(days=days):
                steps = [step["percent"] for step in report["recall"]["steps"]]
                self.assertNotIn(None, steps)
                self.assertGreater(steps[-1], steps[0])
                self.assertIsNotNone(report["recall"]["percent"])
                self.assertIsNotNone(report["returning"]["month"]["percent"])
                self.assertGreater(report["exams"]["latest_average"], report["exams"]["first_average"])
                self.assertTrue(report["words"] and report["questions"])
        run(script("demo_learners.sql"))
        self.assertEqual(counts(), first, "A second run replaces the first")
        run(script("demo_learners_remove.sql"))
        self.assertEqual(counts(), before)


if __name__ == "__main__":
    unittest.main()
