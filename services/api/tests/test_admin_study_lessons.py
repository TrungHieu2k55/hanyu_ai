import unittest
from uuid import uuid4

import test_study_postgres as study
from test_ocr_postgres import DSN

from app.core.errors import ApiError
from app.features.admin.admin_study_lessons import compose, form_of

ADMIN = "/v1/admin/study-lessons"
LEARNER = "/v1/study/lessons"


def lesson(kind="grammar", **changes):
    texts = {
        "reading": "小明是学生。他每天去学校。",
        "listening": "我想喝茶。",
        "sentence_order": "我 / 每天 / 去 / 学校",
        "pinyin": "妈/麻",
        "pronunciation": "你好。",
        "dictation": "我喝茶。",
    }
    choice = kind in {"grammar", "radical", "reading", "listening", "pinyin"}
    return {
        "kind": kind,
        "hsk_level": 5,
        "title": f"{kind} {uuid4().hex[:8]}",
        "explanation": "Giải thích",
        "prompt": "Câu hỏi?",
        "text": texts.get(kind, ""),
        "pinyin": "Nǐ hǎo." if kind == "pronunciation" else "",
        "options": ["một", "hai"] if choice else [],
        "correct_index": 1 if choice else None,
        "feedback": "Vì vậy.",
        **changes,
    }


KINDS = (
    "pinyin", "radical", "grammar", "reading", "listening",
    "sentence_order", "pronunciation", "dictation",
)


class LessonFormTests(unittest.TestCase):
    def test_every_kind_opens_again_as_it_was_written(self):
        for kind in KINDS:
            with self.subTest(kind=kind):
                body = lesson(kind)
                exercise, solution = compose(body)
                form = form_of({**body, "exercise": exercise, "solution": solution})
                expected = {**body, "text": body["text"].replace(" / ", "/")}
                self.assertEqual(form, expected)

    def test_sentence_pieces_are_not_shown_in_order(self):
        for text in ("我/去", "我/去/学校", "他/昨天/在/家/看书"):
            exercise, solution = compose(lesson("sentence_order", text=text))
            shown = [option["id"] for option in exercise["options"]]
            self.assertNotEqual(shown, solution["accepted"][0])
            self.assertCountEqual(shown, solution["accepted"][0])

    def test_unusable_lessons_are_refused_with_a_reason(self):
        for body, reason in (
            (lesson("reading", text=" "), "đoạn văn"),
            (lesson("listening", text="xin chào"), "chữ Hán"),
            (lesson("dictation", text="我" * 201), "quá dài"),
            (lesson(options=["một"]), "hai đáp án"),
            (lesson(options=["một", " "]), "hai đáp án"),
            (lesson(options=["một", "một"]), "giống nhau"),
            (lesson(correct_index=None), "đáp án đúng"),
            (lesson(correct_index=2), "đáp án đúng"),
            (lesson("pinyin", text="妈"), "mỗi đáp án".capitalize()),
            (lesson("sentence_order", text="我"), "2–15"),
            (lesson("sentence_order", text="我/去/我"), "giống nhau"),
            (lesson(feedback=" "), "nhận xét"),
        ):
            with self.subTest(reason=reason), self.assertRaises(ApiError) as caught:
                compose(body)
            self.assertIn(reason, caught.exception.message)


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class AdminStudyLessonTests(unittest.TestCase):
    call = study.StudyApiTests.call

    def setUp(self):
        study.StudyApiTests.setUp(self)
        self.lesson_ids = []
        self.addCleanup(self.remove_lessons)
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["a"].user_id,),
        )

    def remove_lessons(self):
        for table, column in (("study_attempts", "lesson_id"), ("study_lessons", "id")):
            self.conn.execute(
                f"DELETE FROM app.{table} WHERE {column}=ANY(%s)", (self.lesson_ids,)
            )

    def move(self, path, revision, *steps):
        for before, after in steps:
            result = self.call(
                "PUT",
                f"{path}/status",
                json={"revision": revision, "expected_status": before, "status": after},
            ).json()
        return result

    def test_draft_review_publish_edit_and_withdraw(self):
        lesson_id = f"lesson-{uuid4()}"
        self.lesson_ids.append(lesson_id)
        path, public = f"{ADMIN}/{lesson_id}", f"{LEARNER}/{lesson_id}"
        body = {"expected_revision": 0, "content": lesson("reading")}
        self.call("PUT", f"{path}/draft", 403, actor="b", json=body)
        self.call("GET", ADMIN, 403, actor="b")
        self.call("GET", path, 404)
        key = uuid4()
        draft = self.call("PUT", f"{path}/draft", key=key, json=body).json()
        self.assertEqual((draft["revision"], draft["status"]), (1, "draft"))
        self.assertEqual(draft["content"], body["content"])
        self.assertEqual(
            self.call("PUT", f"{path}/draft", key=key, json=body).json(), draft
        )
        self.call("PUT", f"{path}/draft", 409, json=body)
        self.call("GET", public, 404, actor="b")
        self.move(path, 1, ("draft", "in_review"))
        self.call(
            "PUT", f"{path}/draft", 409, json={**body, "expected_revision": 1}
        )
        self.move(path, 1, ("in_review", "published"))

        shown = self.call("GET", public, actor="b").json()
        self.assertEqual(shown["exercise"]["passage"], body["content"]["text"])
        self.assertNotIn("solution", shown)
        listed = self.call(
            "GET", LEARNER, actor="b", params={"level": 5, "kind": "reading"}
        ).json()["items"]
        self.assertIn(lesson_id, [row["id"] for row in listed])
        for answer, correct in (("a", False), ("b", True)):
            result = self.call(
                "POST", f"{public}/attempts", actor="b",
                json={"revision": 1, "answer": answer},
            ).json()
            self.assertEqual(result["correct"], correct)
        pack = self.call("GET", "/v1/study/offline-packs/5", actor="b").json()
        self.assertIn(lesson_id, [row["id"] for row in pack["items"]])

        # Learners keep the old text until the edited one is published.
        edited = {**body["content"], "prompt": "Câu mới?"}
        self.call(
            "PUT", f"{path}/draft",
            json={"expected_revision": 1, "content": edited},
        )
        self.assertEqual(
            self.call("GET", public, actor="b").json()["exercise"]["prompt"], "Câu hỏi?"
        )
        done = self.move(path, 2, ("draft", "in_review"), ("in_review", "published"))
        self.assertEqual(done["published_revision"], 2)
        self.assertEqual(
            [row["status"] for row in done["history"]], ["published", "withdrawn"]
        )
        self.assertEqual(
            self.call("GET", public, actor="b").json()["exercise"]["prompt"], "Câu mới?"
        )
        old = self.call("GET", path, params={"revision": 1}).json()
        self.assertEqual(old["content"]["prompt"], "Câu hỏi?")
        self.move(path, 2, ("published", "withdrawn"))
        self.call("GET", public, 404, actor="b")

        change = {**edited, "kind": "grammar", "text": ""}
        self.call(
            "PUT", f"{path}/draft", 400,
            json={"expected_revision": 2, "content": change},
        )

    def test_many_lessons_are_saved_together_or_not_at_all(self):
        items = [lesson(kind) for kind in KINDS]
        broken = [*items[:2], lesson(correct_index=None)]
        error = self.call(
            "POST", ADMIN, 400, json={"publish": False, "items": broken}
        ).json()
        self.assertIn("Bài thứ 3", error["message"])
        find = {"q": items[0]["title"]}
        self.assertEqual(self.call("GET", ADMIN, params=find).json()["items"], [])

        self.call(
            "POST", ADMIN, 403, actor="b", json={"publish": True, "items": items}
        )
        ids = self.call("POST", ADMIN, json={"publish": True, "items": items}).json()[
            "ids"
        ]
        self.lesson_ids.extend(ids)
        self.assertEqual(
            self.call("GET", ADMIN, params=find).json()["items"][0]["status"],
            "published",
        )
        for lesson_id, item in zip(ids, items):
            with self.subTest(kind=item["kind"]):
                shown = self.call("GET", f"{LEARNER}/{lesson_id}", actor="b").json()
                self.assertNotIn("audio_text", shown["exercise"])
                if item["kind"] in {"listening", "dictation", "pronunciation"}:
                    self.call(
                        "POST", f"{LEARNER}/{lesson_id}/audio", actor="b",
                        json={"revision": 1},
                    )
        order = self.call("GET", f"{ADMIN}/{ids[5]}").json()
        self.assertEqual(order["content"]["text"], "我/每天/去/学校")

        again = self.call(
            "POST", ADMIN, 409, json={"publish": False, "items": items[:1]}
        ).json()
        self.assertIn("Đã có bài", again["message"])

    def test_lessons_loaded_by_sql_can_be_opened(self):
        rows = self.call("GET", ADMIN, params={"limit": 100}).json()["items"]
        self.assertTrue(rows)
        for row in rows:
            detail = self.call("GET", f"{ADMIN}/{row['id']}").json()
            compose(detail["content"])


if __name__ == "__main__":
    unittest.main()
