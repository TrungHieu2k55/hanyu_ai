import unittest
from uuid import uuid4

import test_study_postgres as study
from test_admin_study_lessons import lesson
from test_ocr_postgres import DSN

ROOT = "/v1/admin/catalog"


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class AdminDeleteTests(unittest.TestCase):
    call = study.StudyApiTests.call

    def setUp(self):
        study.StudyApiTests.setUp(self)
        self.admin = self.users["a"].user_id
        self.conn.execute("UPDATE app.profiles SET role='admin' WHERE id=%s", (self.admin,))

    def count(self, table, column, key):
        return self.conn.execute(
            f"SELECT count(*) FROM {table} WHERE {column}=%s", (key,)
        ).fetchone()[0]

    def remove(self, kind, item, status=200, **kwargs):
        return self.call("DELETE", f"{ROOT}/{kind}/{item}", status, **kwargs).json()

    def word(self, *, published=False):
        entry, revision = uuid4(), uuid4()
        self.conn.execute(
            "INSERT INTO app.vocabulary(id,hanzi,reading_key,sense_id) VALUES (%s,'删','shan1',%s)",
            (entry, uuid4()),
        )
        self.conn.execute(
            """INSERT INTO app.vocabulary_revisions(id,entry_id,revision,status,pinyin_display,vietnamese,
            hsk_level,source_name,source_external_id,source_version,license,content_hash,reviewed_at,published_at)
            VALUES (%s,%s,1,%s,'shān','xóa',1,'fixture',%s,'1','test',%s,
              CASE WHEN %s THEN now() END,CASE WHEN %s THEN now() END)""",
            (revision, entry, "published" if published else "draft", str(entry), "0" * 64,
             published, published),
        )
        if published:
            self.conn.execute(
                "UPDATE app.vocabulary SET published_revision_id=%s WHERE id=%s", (revision, entry)
            )
        return entry, revision

    def test_draft_word_disappears_and_the_request_can_repeat(self):
        entry, revision = self.word()
        self.remove("vocabulary", entry, 403, actor="b")
        self.assertEqual(self.count("app.vocabulary", "id", entry), 1)
        key = uuid4()
        self.assertEqual(self.remove("vocabulary", entry, key=key), {"result": "deleted"})
        self.assertEqual(self.remove("vocabulary", entry, key=key), {"result": "deleted"})
        self.assertEqual(self.count("app.vocabulary", "id", entry), 0)
        self.assertEqual(
            self.count("app_private.admin_audit_logs", "target_id", revision), 1
        )
        self.remove("vocabulary", entry, 404)
        self.remove("vocabulary", "not-an-id", 404)

    def test_public_word_is_hidden_and_can_be_restored(self):
        entry, _ = self.word(published=True)
        item = self.call(
            "POST", "/v1/learning-items", 201, actor="b", json={"source": {"kind": "canonical", "entry_id": str(entry)}}
        ).json()
        self.assertEqual(self.remove("vocabulary", entry), {"result": "archived"})
        self.call("GET", f"/v1/vocabulary/{entry}", 404, actor="b")
        # The learner's saved word survives.
        self.call("GET", f"/v1/learning-items/{item['id']}", actor="b")
        hidden = self.call(
            "GET", "/v1/admin/vocabulary", params={"status": "archived", "q": "shān"}
        ).json()["items"]
        self.assertIn(str(entry), [row["entry_id"] for row in hidden])
        self.call("POST", f"{ROOT}/vocabulary/{entry}/archive", json={"archived": False})
        self.assertEqual(
            self.call("GET", f"/v1/admin/vocabulary/{entry}").json()["latest"]["status"],
            "withdrawn",
        )

    def test_word_in_a_live_lesson_is_refused(self):
        entry, revision = self.word(published=True)
        name = f"live-{uuid4().hex}"
        self.conn.execute("ALTER TABLE app.vocabulary_path_lessons DISABLE TRIGGER validate_vocabulary_path_release")
        self.addCleanup(
            self.conn.execute,
            "ALTER TABLE app.vocabulary_path_lessons ENABLE TRIGGER validate_vocabulary_path_release",
        )
        self.conn.execute(
            """INSERT INTO app.vocabulary_path_lessons(id,revision,hsk_level,title,position,published,reviewed_at)
            VALUES (%s,1,6,'Live',90,true,now())""", (name,),
        )
        self.conn.execute(
            """INSERT INTO app.vocabulary_path_words(lesson_id,revision,position,entry_id,vocabulary_revision_id)
            VALUES (%s,1,1,%s,%s)""", (name, entry, revision),
        )
        self.assertEqual(
            self.remove("vocabulary", entry, 409)["code"], "RESOURCE_IN_USE"
        )
        # Lessons: hidden when public, gone when never public.
        self.assertEqual(self.remove("lessons", name), {"result": "archived"})
        path = "/v1/admin/path-lessons"
        for archived in (False, True):
            rows = self.call(
                "GET", path, params={"hsk_level": 6, "limit": 100, **({"status": "archived"} if archived else {})}
            ).json()["items"]
            self.assertEqual(name in [row["id"] for row in rows], archived)
        self.conn.execute(
            "INSERT INTO app.vocabulary_path_lessons(id,revision,hsk_level,title,position) VALUES (%s,1,6,'Draft',91)",
            (name + "d",),
        )
        self.assertEqual(self.remove("lessons", name + "d"), {"result": "deleted"})
        self.assertEqual(self.remove("vocabulary", entry), {"result": "archived"})
        self.conn.execute("DELETE FROM app.vocabulary_path_words WHERE lesson_id=%s", (name,))
        self.conn.execute("DELETE FROM app.vocabulary_path_lessons WHERE id=%s", (name,))

    def test_exam_with_questions_and_scenario(self):
        for used in (False, True):
            test, revision, question = uuid4(), uuid4(), uuid4()
            self.conn.execute(
                "INSERT INTO app.tests(id,hsk_level,title) VALUES (%s,1,'Xóa')", (test,)
            )
            self.conn.execute(
                "INSERT INTO app.test_revisions(id,test_id,revision,source,license) VALUES (%s,%s,1,'f','f')",
                (revision, test),
            )
            self.conn.execute(
                """INSERT INTO app.questions(id,test_revision_id,position,kind,prompt,options)
                VALUES (%s,%s,1,'reading','?','["a","b","c","d"]')""", (question, revision),
            )
            self.conn.execute(
                "INSERT INTO app_private.answer_keys(question_id,correct_index,explanation) VALUES (%s,1,'x')",
                (question,),
            )
            if used:
                self.conn.execute(
                    "UPDATE app.test_revisions SET status='withdrawn',published_at=now() WHERE id=%s",
                    (revision,),
                )
            self.assertEqual(
                self.remove("tests", test), {"result": "archived" if used else "deleted"}
            )
            self.assertEqual(self.count("app.questions", "id", question), int(used))
            self.assertEqual(
                self.count("app_private.answer_keys", "question_id", question), int(used)
            )
        # Other tests expect to find only their own exam here.
        self.conn.execute("DELETE FROM app_private.answer_keys WHERE question_id=%s", (question,))
        self.conn.execute("DELETE FROM app.questions WHERE id=%s", (question,))
        self.conn.execute("DELETE FROM app.test_revisions WHERE id=%s", (revision,))
        self.conn.execute("DELETE FROM app.tests WHERE id=%s", (test,))
        name = "gone-" + uuid4().hex[:12]
        self.conn.execute("INSERT INTO app.scenarios(id,title) VALUES (%s,'Xóa')", (name,))
        self.conn.execute(
            "INSERT INTO app.scenario_revisions(id,scenario_id,revision,status,content) VALUES (%s,%s,1,'draft','{}')",
            (uuid4(), name),
        )
        self.assertEqual(self.remove("scenarios", name), {"result": "deleted"})
        self.assertEqual(self.count("app.scenarios", "id", name), 0)

    def test_skill_lesson_with_attempts_is_hidden(self):
        base = "/v1/admin/study-lessons"
        draft, live = (
            self.call("POST", base, json={"publish": publish, "items": [lesson()]}).json()["ids"][0]
            for publish in (False, True)
        )
        self.assertEqual(self.remove("study-lessons", draft), {"result": "deleted"})
        self.call("GET", f"{base}/{draft}", 404)
        self.call(
            "POST", f"/v1/study/lessons/{live}/attempts", actor="b",
            json={"revision": 1, "answer": "b"},
        )
        self.assertEqual(self.remove("study-lessons", live), {"result": "archived"})
        self.call("GET", f"/v1/study/lessons/{live}", 404, actor="b")
        for params, shown in (({}, False), ({"status": "archived"}, True)):
            rows = self.call("GET", base, params={"limit": 100, **params}).json()["items"]
            self.assertEqual(live in [row["id"] for row in rows], shown)
        self.assertEqual(self.count("app.study_attempts", "lesson_id", live), 1)
        self.conn.execute("DELETE FROM app.study_attempts WHERE lesson_id=%s", (live,))
        self.conn.execute("DELETE FROM app.study_lessons WHERE id=%s", (live,))


if __name__ == "__main__":
    unittest.main()
