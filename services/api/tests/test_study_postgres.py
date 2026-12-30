import asyncio
import hashlib
import json
import unittest
from unittest.mock import patch
from datetime import UTC, datetime, time, timedelta
from uuid import uuid4
from zoneinfo import ZoneInfo

import psycopg
from psycopg.types.json import Jsonb
from fastapi.testclient import TestClient
from test_accounts_postgres import POLICIES
from test_api import wav
from test_exam_postgres import FixtureVoice
from test_ocr_postgres import DSN, TERMS, FixtureImages, TestTokens

from app.backend import PostgresBackend
from app.main import create_app
from app.core.ports import Identity
from app.core.errors import ApiError
from app.infrastructure.postgres import Database
from app.features.study.study_tools import next_reminder

BASE = "/v1/study"


class Speech:
    def __init__(self):
        self.calls = 0

    async def _generate(self, *args, **kwargs):
        raise ApiError(429, "QUOTA_EXCEEDED", "Fixture quota")

    async def transcribe(self, model, media):
        self.calls += 1
        assert model == "test-stt" and media.content_type == "audio/wav"
        return {"transcript": "你好，我叫小明。"}


class CoachFallback:
    model = "fixture-free"

    def __init__(self):
        self.calls = 0

    async def generate(self, task, context):
        self.calls += 1
        return {
            "summary_vi": "Lời chào thường dùng.",
            "examples": [
                {"hanzi": "你好", "pinyin": "nǐ hǎo", "vietnamese": "xin chào"}
            ],
            "correction": None,
        }


class ReminderTests(unittest.TestCase):
    def test_missing_dst_hour_skips_to_next_week(self):
        next_at = next_reminder(
            datetime(2026, 3, 7, tzinfo=UTC),
            ZoneInfo("America/New_York"),
            time(2, 30),
            [7],
        )
        self.assertEqual(next_at, datetime(2026, 3, 15, 6, 30, tzinfo=UTC))


@unittest.skipUnless(DSN, "Set HANYU_TEST_DATABASE_URL with migrations installed")
class StudyApiTests(unittest.TestCase):
    def setUp(self):
        conn = psycopg.connect(DSN, autocommit=True, prepare_threshold=None)
        self.addCleanup(conn.close)
        self.conn = conn
        users = {actor: Identity(uuid4(), uuid4()) for actor in ("a", "b")}
        self.stt = Speech()
        self.coach_fallback = CoachFallback()
        self.client = TestClient(
            create_app(
                verifier=TestTokens(users),
                backend=PostgresBackend(
                    Database(DSN, bytes(range(32)), TERMS),
                    FixtureImages(),
                    policies=POLICIES,
                    learning_storage=FixtureImages(),
                    speech_provider=FixtureVoice(),
                    study_transcriber=self.stt,
                    live_conversation_models={
                        "transcription": "test-stt",
                        "turn": "test-coach",
                    },
                    coach_fallback=self.coach_fallback,
                ),
            ),
            backend_options={"loop_factory": asyncio.SelectorEventLoop},
        )
        self.addCleanup(self.client.close)
        for actor, user in users.items():
            conn.execute("INSERT INTO auth.users VALUES (%s)", (user.user_id,))
            conn.execute(
                "INSERT INTO auth.sessions (id,user_id) VALUES (%s,%s)",
                (user.session_id, user.user_id),
            )
            self.call(
                "POST",
                "/v1/me/bootstrap",
                201,
                actor=actor,
                json={
                    "display_name": actor,
                    "terms_version": TERMS,
                    "training_policy_version": POLICIES["training_policy_version"],
                    "training_opt_in": False,
                },
            )
        self.users = users

    def call(self, method, path, status=200, *, actor="a", key=None, **kwargs):
        response = self.client.request(
            method,
            path,
            headers={
                "Authorization": f"Bearer {actor}",
                "Idempotency-Key": str(key or uuid4()),
            },
            **kwargs,
        )
        self.assertEqual(response.status_code, status, response.text)
        return response

    def test_content_package_resume_commit_and_owner_scope(self):
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["a"].user_id,),
        )
        url = "/v1/admin/content-packages"
        tag = uuid4().hex
        word = {
            "external_id": "word",
            "kind": "word",
            "content": {
                "hanzi": "学习",
                "reading_key": "xue2xi2",
                "content": {
                    "pinyin_display": "xuéxí",
                    "vietnamese": "học tập",
                    "hsk_level": 1,
                    "source_name": "fixture-package",
                    "source_external_id": tag,
                    "source_version": "1",
                    "license": "test",
                },
            },
        }
        scenario = {
            "external_id": "scene",
            "kind": "scenario",
            "content": {
                "scenario_id": "fixture-" + tag,
                "title": "Thực hành",
                "content": {
                    "learner_role": "Học viên",
                    "ai_role": "Bạn",
                    "goal": "Nói lời chào",
                    "opening": {
                        "hanzi": "你好",
                        "pinyin": "nǐ hǎo",
                        "vietnamese": "Xin chào",
                    },
                    "system_prompt": "Greet in Mandarin.",
                    "source": "Fixture",
                    "license": "Test",
                    "vocabulary_entry_ids": [],
                },
            },
        }
        package = {"package_key": tag, "version": "1", "items": [word, scenario]}
        self.call("POST", url, 403, actor="b", json=package)
        stage = self.call("POST", url, json=package).json()
        self.assertEqual(stage["status"], "validated")
        batch = f"{url}/{stage['id']}"
        self.assertEqual(self.call("GET", batch).json()["payload"], package)
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["b"].user_id,),
        )
        self.call("GET", batch, 404, actor="b")
        self.assertEqual(self.call("GET", url, actor="b").json()["items"], [])
        commit = self.call(
            "POST", batch + "/commit", json={"hash": stage["hash"]}
        ).json()
        self.assertEqual(commit["status"], "completed")
        bulk = [
            {
                "kind": "vocabulary" if row["kind"] == "word" else "scenarios",
                "revision_id": row["revision_id"],
            }
            for row in commit["items"]
        ]
        route = "/v1/admin/content/bulk-transitions"
        body = {"items": bulk, "expected_status": "draft", "target_status": "in_review"}
        before = self.call("GET", "/v1/admin/overview").json()
        self.conn.execute(
            """INSERT INTO app.vocabulary_path_lessons(id,revision,hsk_level,title,position)
            VALUES (%s,1,1,'Overview',9000)""",
            ("overview-" + tag,),
        )
        transition_key = uuid4()
        review = self.call("POST", route, key=transition_key, json=body).json()
        after = self.call("GET", "/v1/admin/overview").json()
        self.conn.execute(
            "DELETE FROM app.vocabulary_path_lessons WHERE id=%s", ("overview-" + tag,)
        )
        for kind, draft, in_review in (
            ("vocabulary", -1, 1), ("scenarios", -1, 1), ("tests", 0, 0), ("lessons", 1, 0),
        ):
            old, new = before["by_kind"][kind], after["by_kind"][kind]
            self.assertEqual(new["draft"] - old["draft"], draft, kind)
            self.assertEqual(new["in_review"] - old["in_review"], in_review, kind)
        self.assertEqual(
            after["draft"], sum(kind["draft"] for kind in after["by_kind"].values())
        )
        self.assertEqual({item["status"] for item in review["items"]}, {"in_review"})
        self.assertEqual(
            self.call("POST", route, key=transition_key, json=body).json(), review
        )

        self.assertEqual(
            self.call("POST", batch + "/commit", json={"hash": stage["hash"]}).json(),
            commit,
        )
        self.assertEqual(
            self.conn.execute(
                "SELECT count(*) FROM app.vocabulary_revisions WHERE source_external_id=%s",
                (tag,),
            ).fetchone()[0],
            1,
        )
        self.assertEqual(
            self.conn.execute(
                "SELECT status FROM app.scenario_revisions WHERE scenario_id=%s",
                ("fixture-" + tag,),
            ).fetchone()[0],
            "in_review",
        )

        self.conn.execute(
            "UPDATE app.profiles SET role='learner' WHERE id=%s",
            (self.users["b"].user_id,),
        )
        publish = {**body, "expected_status": "in_review", "target_status": "published"}
        self.call("POST", route, 403, actor="b", json=publish)
        wrong = [*bulk, {"kind": "vocabulary", "revision_id": str(uuid4())}]
        self.call("POST", route, 404, json={**publish, "items": wrong})
        self.assertEqual(
            self.conn.execute(
                "SELECT status FROM app.scenario_revisions WHERE scenario_id=%s",
                ("fixture-" + tag,),
            ).fetchone()[0],
            "in_review",
        )
        self.assertEqual(
            self.conn.execute(
                "SELECT status FROM app.vocabulary_revisions WHERE source_external_id=%s",
                (tag,),
            ).fetchone()[0],
            "in_review",
        )
        pub_key = uuid4()
        approved = self.call("POST", route, key=pub_key, json=publish).json()
        self.assertEqual({item["status"] for item in approved["items"]}, {"published"})
        self.assertEqual(
            self.call("POST", route, key=pub_key, json=publish).json(), approved
        )
        self.assertEqual(
            self.conn.execute(
                """SELECT count(*) FROM app_private.admin_audit_logs WHERE admin_id=%s
            AND target_id=ANY(%s::uuid[]) AND state_before='in_review' AND state_after='published'""",
                (self.users["a"].user_id, [item["revision_id"] for item in bulk]),
            ).fetchone()[0],
            2,
        )
        self.call(
            "POST",
            route,
            json={**body, "expected_status": "published", "target_status": "withdrawn"},
        )

    def test_practice_mistake_resolve_conflict_rollback_and_account_scope(self):
        word = {
            "entry_id": "example",
            "hanzi": "你好",
            "pinyin": "nǐ hǎo",
            "vietnamese": "xin chào",
            "example_hanzi": "你好！",
            "example_vietnamese": "Xin chào!",
        }
        stamp = datetime.now(UTC)
        payload = {
            "kind": "meaning",
            "word": word,
            "options": ["xin chào", "cảm ơn"],
            "chosen": "cảm ơn",
            "correct": "xin chào",
            "at": stamp.isoformat(),
            "resolved": False,
        }
        digest = hashlib.sha256(
            json.dumps(
                ["meaning", "example", "你好", "xin chào"],
                ensure_ascii=False,
                separators=(",", ":"),
            ).encode()
        ).hexdigest()
        base = f"{BASE}/practice-state/mistake"
        path = f"{base}/{digest}"
        first = self.call(
            "PUT", path, json={"payload": payload, "at": stamp.isoformat()}
        ).json()
        self.assertEqual(
            self.call(
                "PUT", path, json={"payload": payload, "at": stamp.isoformat()}
            ).json(),
            first,
        )
        self.assertEqual(self.call("GET", base, actor="b").json()["items"], [])
        modified = {**payload, "resolved": True}
        self.call("PUT", path, 409, json={"payload": modified, "at": stamp.isoformat()})
        self.assertFalse(self.call("GET", path).json()["state"]["payload"]["resolved"])
        later = (stamp + timedelta(seconds=1)).isoformat()
        resolved = {**modified, "at": later}
        self.call("PUT", path, json={"payload": resolved, "at": later})
        self.assertTrue(
            self.call(
                "PUT", path, json={"payload": payload, "at": stamp.isoformat()}
            ).json()["payload"]["resolved"]
        )
        self.assertEqual(len(self.call("GET", base).json()["items"]), 1)
        self.call("PUT", path, 400, json={"payload": resolved, "at": stamp.isoformat()})

    def check_today(self):
        """The caller has published ten HSK 6 words with different meanings."""
        self.conn.execute(
            "UPDATE app.profiles SET hsk_target=6 WHERE id=%s",
            (self.users["a"].user_id,),
        )
        today = f"{BASE}/today"
        with patch("app.features.vocabulary.today.card_kind", return_value="quiz"):
            quiz = self.call("GET", today).json()
        self.assertFalse(quiz["lesson_done"])
        card = quiz["card"]
        self.assertEqual(card["kind"], "quiz")
        self.assertEqual(len(set(card["options"])), 4)
        self.assertEqual(card["options"][card["correct"]], card["vietnamese"])
        self.assertFalse(card["saved"])
        # Saving the word must not swap the card for another one that day.
        self.call(
            "POST",
            "/v1/learning-items",
            201,
            json={"source": {"kind": "canonical", "entry_id": card["entry_id"]}},
        )
        with patch("app.features.vocabulary.today.card_kind", return_value="word"):
            word = self.call("GET", today).json()["card"]
        self.assertEqual(
            (word["kind"], word["entry_id"], word["saved"], word["hsk_level"]),
            ("word", card["entry_id"], True, 6),
        )
        self.assertEqual(word["example"]["vietnamese"], "Ví dụ")
        for table in ("review_schedules", "learning_items"):
            self.conn.execute(
                f"DELETE FROM app.{table} WHERE owner_id=%s", (self.users["a"].user_id,)
            )

    def test_vocabulary_preferences_practice_sync_and_speech(self):
        goals = f"{BASE}/vocabulary-plan"
        self.assertEqual(self.call("GET", goals).json()["target"], 10)
        self.assertEqual(
            self.call("PUT", goals, json={"target": 24}).json()["target"], 24
        )
        self.assertEqual(self.call("GET", goals, actor="b").json()["target"], 10)
        sync = f"{BASE}/practice-state/session/" + "a" * 64
        payload = {"mode": "meaning", "runs": {}}
        stamp = datetime.now(UTC).isoformat()
        self.call("PUT", sync, json={"payload": payload, "at": stamp})
        self.assertEqual(self.call("GET", sync).json()["state"]["payload"], payload)
        self.assertIsNone(self.call("GET", sync, actor="b").json()["state"])
        self.call("PUT", sync, json={"payload": payload, "at": stamp})
        entry, revision = uuid4(), uuid4()
        self.conn.execute(
            "INSERT INTO app.vocabulary(id,hanzi,reading_key,sense_id) VALUES (%s,'你好','ni3hao3',%s)",
            (entry, uuid4()),
        )
        self.conn.execute(
            """INSERT INTO app.vocabulary_revisions
            (id,entry_id,revision,status,pinyin_display,vietnamese,hsk_level,examples,
             source_name,source_external_id,source_version,license,content_hash,reviewed_at,published_at)
            VALUES (%s,%s,1,'published','nǐ hǎo','xin chào',1,%s,'fixture',%s,'1','test',%s,now(),now())""",
            (
                revision,
                entry,
                Jsonb(
                    [
                        {
                            "hanzi": "你好，我叫小明。",
                            "pinyin": "Nǐ hǎo, wǒ jiào Xiǎomíng.",
                            "vietnamese": "Xin chào, tôi tên Tiểu Minh.",
                        }
                    ]
                ),
                str(entry),
                "0" * 64,
            ),
        )
        self.conn.execute(
            "UPDATE app.vocabulary SET published_revision_id=%s WHERE id=%s",
            (revision, entry),
        )
        url = f"{BASE}/vocabulary/{entry}/transcriptions"
        fields = {"reference": "你好，我叫小明。", "consent": "accepted"}
        files = {"audio": ("sample.wav", wav(1), "audio/wav")}
        self.call("POST", url, 422, data={**fields, "consent": "declined"}, files=files)
        key = uuid4()
        first = self.call("POST", url, key=key, data=fields, files=files).json()
        self.assertEqual(first["feedback_type"], "transcript_match")
        self.assertTrue(first["matches"])
        self.assertEqual(
            self.call("POST", url, key=key, data=fields, files=files).json(), first
        )
        self.assertEqual(self.stt.calls, 1)
        mismatch = self.call(
            "POST", url, data={**fields, "reference": "你好"}, files=files
        ).json()
        self.assertFalse(mismatch["matches"])
        coach = f"{BASE}/vocabulary-coach"
        request = {"mode": "example", "entry_ids": [str(entry)], "hsk_level": 1}
        key = uuid4()
        output = self.call("POST", coach, key=key, json=request).json()
        self.assertEqual(output["provider"], "openrouter")
        self.assertEqual(self.call("POST", coach, key=key, json=request).json(), output)
        self.assertEqual(self.coach_fallback.calls, 1)
        for _ in range(19):
            self.call("POST", coach, json=request)
        self.call("POST", coach, 429, json=request)
        self.assertEqual(self.coach_fallback.calls, 20)
        self.call("POST", coach, actor="b", json=request)
        self.assertEqual(self.coach_fallback.calls, 21)
        admin_ai = "/v1/admin/vocabulary-coach"
        self.call("POST", admin_ai, 403, actor="b", json=request)
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["b"].user_id,),
        )
        draft_key = uuid4()
        draft = self.call(
            "POST", admin_ai, actor="b", key=draft_key, json=request
        ).json()
        self.assertTrue(draft["generated"])
        self.assertEqual(draft["provider"], "openrouter")
        self.assertEqual(
            self.call("POST", admin_ai, actor="b", key=draft_key, json=request).json(),
            draft,
        )
        self.assertEqual(self.coach_fallback.calls, 22)
        self.assertEqual(
            self.conn.execute(
                "SELECT published_revision_id FROM app.vocabulary WHERE id=%s", (entry,)
            ).fetchone()[0],
            revision,
        )

        origin = {
            "kind": "ai",
            "provider": draft["provider"],
            "model": draft["model"],
            "request_key": str(draft_key),
        }
        latest = self.call("GET", f"/v1/admin/vocabulary/{entry}", actor="b").json()
        item = {
            **latest["content"],
            "examples": [
                *latest["content"]["examples"],
                {**draft["output"]["examples"][0], "provenance": origin},
            ],
        }
        proposed = self.call(
            "POST",
            f"/v1/admin/vocabulary/{entry}/revisions",
            201,
            actor="b",
            json={"content": item, "expected_latest_revision": 1},
        ).json()
        self.assertEqual(proposed["latest"]["status"], "draft")
        self.assertEqual(proposed["content"]["examples"][-1]["provenance"], origin)
        self.assertEqual(proposed["published_revision_id"], str(revision))
        self.assertEqual(
            self.conn.execute(
                "SELECT count(*) FROM app_private.admin_audit_logs WHERE target_id=%s AND state_after='draft'",
                (proposed["latest"]["id"],),
            ).fetchone()[0],
            1,
        )

    def test_vocabulary_path_resumes_privately_and_submits_once(self):
        lesson_id = f"words-{uuid4().hex}"
        base = f"{BASE}/vocabulary-path"
        path = f"{base}/{lesson_id}"
        self.conn.execute(
            "INSERT INTO app.vocabulary_path_lessons VALUES (%s,1,6,'Fixture',1,NULL,false)",
            (lesson_id,),
        )
        fixture_words = []

        def cleanup_path():
            self.conn.execute(
                "DELETE FROM app.vocabulary_path_progress WHERE lesson_id=%s",
                (lesson_id,),
            )
            self.conn.execute(
                "DELETE FROM app.vocabulary_path_words WHERE lesson_id=%s", (lesson_id,)
            )
            self.conn.execute(
                "DELETE FROM app.vocabulary_path_lessons WHERE id=%s", (lesson_id,)
            )
            for entry in fixture_words:
                self.conn.execute(
                    "UPDATE app.vocabulary SET published_revision_id=NULL WHERE id=%s",
                    (entry,),
                )
                self.conn.execute(
                    "DELETE FROM app.vocabulary_revisions WHERE entry_id=%s", (entry,)
                )
                self.conn.execute("DELETE FROM app.vocabulary WHERE id=%s", (entry,))

        self.addCleanup(cleanup_path)
        with self.assertRaises(psycopg.errors.CheckViolation):
            self.conn.execute(
                "UPDATE app.vocabulary_path_lessons SET reviewed_at=now(),published=true WHERE id=%s",
                (lesson_id,),
            )
        for slot, hanzi in enumerate("甲乙丙丁戊己庚辛壬癸", start=1):
            entry, revision = uuid4(), uuid4()
            fixture_words.append(entry)
            self.conn.execute(
                "INSERT INTO app.vocabulary (id,hanzi,reading_key,sense_id) VALUES (%s,%s,%s,%s)",
                (entry, hanzi, f"fixture{slot}", uuid4()),
            )
            self.conn.execute(
                """
                INSERT INTO app.vocabulary_revisions
                (id,entry_id,revision,status,pinyin_display,vietnamese,hsk_level,examples,
                 source_name,source_external_id,source_version,license,content_hash,reviewed_at,published_at)
                VALUES (%s,%s,1,'published','jiǎ',%s,6,%s,'fixture',%s,'1','test',%s,now(),now())
                """,
                (
                    revision,
                    entry,
                    f"Nghĩa {slot}",
                    Jsonb([{"hanzi": hanzi, "pinyin": "jiǎ", "vietnamese": "Ví dụ"}]),
                    str(entry),
                    "0" * 64,
                ),
            )
            self.conn.execute(
                "UPDATE app.vocabulary SET published_revision_id=%s WHERE id=%s",
                (revision, entry),
            )
            self.conn.execute(
                "INSERT INTO app.vocabulary_path_words VALUES (%s,1,%s,%s,%s)",
                (lesson_id, slot, entry, revision),
            )
        self.check_today()
        self.call("GET", path, 404)
        self.conn.execute(
            "UPDATE app.vocabulary_path_lessons SET reviewed_at=now(),published=true WHERE id=%s",
            (lesson_id,),
        )
        recall = path + "/recall"
        key = uuid4()
        attempt = {
            "revision": 1,
            "mode": "meaning",
            "at": datetime.now(UTC).isoformat(),
            "answers": [{"entry_id": str(fixture_words[0]), "answer": "Nghĩa 1"}],
        }
        self.assertEqual(
            self.call("POST", recall, key=key, json=attempt).json(), {"accepted": 1}
        )
        retry = self.call("POST", recall, key=key, json=attempt)
        self.assertEqual(retry.headers["Idempotency-Replayed"], "true")
        self.assertEqual(retry.json(), {"accepted": 1})
        self.call("POST", recall, 409, key=key, json={**attempt, "mode": "pinyin"})
        self.call("POST", recall, 422, json={**attempt, "mode": "flashcard"})
        self.call(
            "POST", recall, 422, json={**attempt, "answers": attempt["answers"] * 2}
        )
        self.call(
            "POST",
            recall,
            422,
            json={
                **attempt,
                "answers": [
                    *attempt["answers"],
                    {"entry_id": str(uuid4()), "answer": "Nghĩa 2"},
                ],
            },
        )
        self.call("POST", recall, 404, json={**attempt, "revision": 2})
        self.call(
            "POST",
            recall,
            json={
                **attempt,
                "mode": "flashcard",
                "answers": [{"entry_id": str(fixture_words[0]), "answer": None}],
            },
        )
        self.call(
            "POST",
            recall,
            json={
                **attempt,
                "answers": [{"entry_id": str(fixture_words[0]), "answer": "Nghĩa 2"}],
            },
        )
        self.call(
            "POST",
            recall,
            422,
            json={
                **attempt,
                "mode": "image",
            },
        )
        self.call(
            "POST",
            recall,
            422,
            json={
                **attempt,
                "answers": [{"entry_id": str(fixture_words[0]), "outcome": "correct"}],
            },
        )
        self.assertNotIn(
            "Nghĩa 1",
            json.dumps(
                self.conn.execute(
                    "SELECT response FROM app.vocabulary_path_requests WHERE owner_id=%s AND request_key=%s",
                    (self.users["a"].user_id, key),
                ).fetchone()[0],
                ensure_ascii=False,
            ),
        )
        first = self.call("GET", recall).json()["items"][0]
        self.assertEqual(
            (first["seen"], first["correct"], first["incorrect"]), (3, 1, 1)
        )
        self.assertIsNone(first["due_at"])
        self.assertEqual(
            self.call("GET", recall, actor="b").json()["items"][0]["seen"], 0
        )
        self.assertIsNone(self.call("GET", path).json()["draft"])
        self.call(
            "PUT",
            path + "/draft",
            json={
                "revision": 1,
                "version": 0,
                "stage": "words",
                "index": 3,
                "answers": [],
            },
        )
        self.assertEqual(self.call("GET", base).json()["resume"], lesson_id)
        other = self.call("GET", path, actor="b").json()
        self.assertIsNone(other["draft"])
        self.assertIsNone(self.call("GET", base, actor="b").json()["resume"])
        resumed = self.call("GET", path).json()
        self.assertEqual(resumed["draft"]["index"], 3)
        self.assertNotIn("correct", resumed["questions"][0])
        outdated = self.call(
            "PUT",
            path + "/draft",
            409,
            json={
                "revision": 1,
                "version": 0,
                "stage": "words",
                "index": 5,
                "answers": [],
            },
        )
        self.assertEqual(outdated.json()["code"], "PATH_PROGRESS_CONFLICT")
        answers = [1, 2, 3, 0, 1]
        self.call(
            "PUT",
            path + "/draft",
            json={
                "revision": 1,
                "version": 1,
                "stage": "quiz",
                "index": 4,
                "answers": answers,
            },
        )
        payload = {"revision": 1, "version": 2, "answers": answers}
        key = uuid4()
        result = self.call("POST", path + "/submit", key=key, json=payload).json()
        self.assertEqual(
            {k: result[k] for k in ("version", "draft", "score")},
            {"version": 3, "draft": None, "score": 5},
        )
        self.assertEqual(len(result["assessment"]["items"]), 5)
        self.assertEqual(
            self.call("GET", path).json()["assessment"], result["assessment"]
        )
        self.assertNotIn("assessment", self.call("GET", path, actor="b").json())
        self.assertTrue(self.call("GET", f"{BASE}/today").json()["lesson_done"])
        self.assertFalse(
            self.call("GET", f"{BASE}/today", actor="b").json()["lesson_done"]
        )
        replay = self.call("POST", path + "/submit", key=key, json=payload)
        self.assertEqual(replay.headers["Idempotency-Replayed"], "true")
        self.assertEqual(replay.json(), result)
        results = self.call("GET", recall).json()["items"]
        self.assertEqual(sum(item["correct"] for item in results), 6)
        self.assertEqual(sum(item["seen"] for item in results), 8)
        self.assertEqual(sum(item["incorrect"] for item in results), 1)
        self.assertIsNotNone(results[0]["last_attempt"])
        mistake_url = f"{BASE}/practice-state/mistake"
        self.assertEqual(self.call("GET", mistake_url).json()["items"], [])
        self.call(
            "PUT",
            path + "/draft",
            json={
                "revision": 1,
                "version": 3,
                "stage": "quiz",
                "index": 4,
                "answers": [0] * 5,
            },
        )
        failed_key = uuid4()
        failed_body = {"revision": 1, "version": 4, "answers": [0] * 5}
        # A failure after writing the score must roll back all owner state.
        with patch(
            "app.features.vocabulary.vocabulary_path.save_assessment_mistakes",
            side_effect=ApiError(409, "STALE_VERSION", "fixture"),
        ):
            self.call("POST", path + "/submit", 409, key=failed_key, json=failed_body)
        previous = self.call("GET", path).json()
        self.assertEqual(previous["version"], 4)
        self.assertEqual(previous["draft"]["answers"], [0] * 5)
        self.assertEqual(self.call("GET", mistake_url).json()["items"], [])
        self.assertEqual(
            sum(i["seen"] for i in self.call("GET", recall).json()["items"]), 8
        )
        missed = self.call(
            "POST", path + "/submit", key=failed_key, json=failed_body
        ).json()
        self.assertEqual(missed["score"], 1)
        self.assertEqual(
            self.call(
                "POST", path + "/submit", key=failed_key, json=failed_body
            ).json(),
            missed,
        )
        saved = self.call("GET", mistake_url).json()["items"]
        self.assertEqual(len(saved), 4)
        self.assertEqual(self.call("GET", mistake_url, actor="b").json()["items"], [])
        self.assertTrue(
            all(x["payload"]["lesson_revision"] == f"{lesson_id}:v1" for x in saved)
        )
        choice = saved[0]
        new_at = (datetime.now(UTC) + timedelta(seconds=1)).isoformat()
        fixed = {**choice["payload"], "resolved": True, "at": new_at}
        self.call(
            "PUT",
            mistake_url + "/" + choice["key"],
            json={"payload": fixed, "at": new_at},
        )
        self.call("POST", path + "/submit", key=failed_key, json=failed_body)
        self.assertTrue(
            self.call("GET", mistake_url + "/" + choice["key"]).json()["state"][
                "payload"
            ]["resolved"]
        )
        self.assertEqual(
            sum(r["incorrect"] for r in self.call("GET", recall).json()["items"]), 5
        )

        self.conn.execute(
            "UPDATE app.vocabulary_path_lessons SET published=false WHERE id=%s",
            (lesson_id,),
        )
        self.call("GET", path, 404)
        self.assertEqual(self.call("GET", base).json()["history"][0]["score"], 1)

        # The Admin editor writes the same lesson tables the learner reads.
        managed_id = f"managed-{uuid4().hex}"
        admin_path = f"/v1/admin/path-lessons/{managed_id}"

        def cleanup_managed():
            self.conn.execute(
                "DELETE FROM app.vocabulary_path_words WHERE lesson_id=%s",
                (managed_id,),
            )
            self.conn.execute(
                "DELETE FROM app.vocabulary_path_lessons WHERE id=%s", (managed_id,)
            )

        self.addCleanup(cleanup_managed)
        body = {
            "expected_revision": 0,
            "title": "Managed lesson",
            "hsk_level": 6,
            "position": 3,
            "entry_ids": [str(entry) for entry in fixture_words],
        }
        self.call("PUT", admin_path + "/draft", 403, actor="b", json=body)
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["a"].user_id,),
        )
        self.call(
            "PUT",
            admin_path + "/draft",
            422,
            json={**body, "entry_ids": []},
        )
        self.call(
            "PUT",
            admin_path + "/draft",
            422,
            json={**body, "entry_ids": [body["entry_ids"][0]] * 10},
        )
        self.call("PUT", admin_path + "/draft", 400, json={**body, "hsk_level": 2})
        self.call(
            "PUT", admin_path + "/draft", 422, json={**body, "quiz_modes": ["auto"] * 4}
        )
        self.call("GET", admin_path, 404)
        partial = self.call(
            "PUT", admin_path + "/draft",
            json={**body, "entry_ids": body["entry_ids"][:3]},
        ).json()
        self.assertEqual(partial["word_count"], 3)
        self.assertEqual(partial["preview"], [])
        self.call(
            "PUT", admin_path + "/status", 409,
            json={"revision": 1, "expected_status": "draft", "status": "in_review"},
        )
        self.call("GET", f"{base}/{managed_id}", 404, actor="b")
        short = self.call(
            "PUT", admin_path + "/draft",
            json={**body, "expected_revision": 1, "entry_ids": body["entry_ids"][:4]},
        ).json()
        self.assertEqual(len(short["preview"]), 4)
        for old, new in (("draft", "in_review"), ("in_review", "published")):
            self.call("PUT", admin_path + "/status",
                      json={"revision": 2, "expected_status": old, "status": new})
        self.assertEqual(len(self.call("GET", f"{base}/{managed_id}", actor="b").json()["questions"]), 4)
        cleanup_managed()
        key = uuid4()
        draft = self.call("PUT", admin_path + "/draft", key=key, json=body).json()
        self.assertEqual(draft["status"], "draft")
        self.assertEqual(draft["revision"], 1)
        self.call(
            "PUT",
            admin_path + "/status",
            409,
            json={"revision": 1, "expected_status": "draft", "status": "published"},
        )
        self.assertEqual(
            self.call("PUT", admin_path + "/draft", key=key, json=body).json(), draft
        )
        self.call("GET", f"{base}/{managed_id}", 404, actor="b")
        self.call(
            "PUT",
            admin_path + "/status",
            403,
            actor="b",
            json={"revision": 1, "expected_status": "draft", "status": "in_review"},
        )
        self.call(
            "GET", "/v1/admin/path-words", 403, actor="b", params={"hsk_level": 6}
        )
        self.call(
            "PUT",
            admin_path + "/status",
            json={"revision": 1, "expected_status": "draft", "status": "in_review"},
        )
        self.call(
            "PUT",
            admin_path + "/status",
            json={"revision": 1, "expected_status": "in_review", "status": "published"},
        )
        self.assertEqual(
            len(self.call("GET", f"{base}/{managed_id}", actor="b").json()["words"]), 10
        )
        self.call(
            "PUT",
            admin_path + "/status",
            json={"revision": 1, "expected_status": "published", "status": "withdrawn"},
        )
        self.call("GET", f"{base}/{managed_id}", 404, actor="b")
        for old, new in (("withdrawn", "archived"), ("archived", "draft")):
            changed = self.call(
                "PUT",
                admin_path + "/status",
                json={"revision": 1, "expected_status": old, "status": new},
            ).json()
            self.assertEqual(changed["status"], new)
        newer = {**body, "expected_revision": 1, "title": "Fixture edited lesson"}
        modes = ["fill", "meaning", "fill", "auto", "meaning"]
        newer["quiz_modes"] = modes
        second = self.call("PUT", admin_path + "/draft", json=newer).json()
        self.assertEqual(second["quiz_modes"], modes)
        self.assertEqual(second["words"][0]["example_hanzi"], "甲")
        self.assertEqual(second["preview"][0]["kind"], "fill")
        self.assertNotIn("correct", second["preview"][0])
        self.assertEqual(
            self.call("GET", admin_path).json()["preview"], second["preview"]
        )
        for old, new in (("draft", "in_review"), ("in_review", "published")):
            self.call(
                "PUT",
                admin_path + "/status",
                json={"revision": 2, "expected_status": old, "status": new},
            )
        online = self.call("GET", f"{base}/{managed_id}", actor="b").json()
        self.assertEqual(online["questions"], second["preview"])
        self.call("GET", admin_path, 403, actor="b")
        self.call(
            "PUT",
            admin_path + "/status",
            409,
            json={"revision": 2, "expected_status": "draft", "status": "in_review"},
        )
        self.assertEqual(
            self.call("GET", admin_path, params={"revision": 1}).json()["status"],
            "archived",
        )
        self.assertEqual(
            self.call("GET", admin_path, params={"revision": 1}).json()[
                "published_revision"
            ],
            2,
        )
        self.call("GET", admin_path, 404, params={"revision": 3})
        self.assertEqual(
            len(
                self.call(
                    "GET",
                    "/v1/admin/path-words",
                    params={"hsk_level": 6, "limit": 3, "offset": 3},
                ).json()["items"]
            ),
            3,
        )
        self.assertEqual(second["revision"], 2)
        self.assertEqual(
            self.call("GET", admin_path, params={"revision": 1}).json()["preview"],
            draft["preview"],
        )
        self.call("PUT", admin_path + "/draft", 409, json=newer)
        imported_id = "pack-" + uuid4().hex
        package = {
            "package_key": imported_id,
            "version": "1",
            "items": [
                {
                    "kind": "lesson",
                    "external_id": "lesson",
                    "content": {**body, "lesson_id": imported_id},
                }
            ],
        }
        copied_lesson = {
            **package["items"][0],
            "external_id": "different-source-same-lesson",
        }
        duplicate = self.call(
            "POST",
            "/v1/admin/content-packages",
            json={**package, "items": [package["items"][0], copied_lesson]},
        ).json()
        self.assertEqual(duplicate["status"], "invalid")
        self.assertTrue(duplicate["items"][1]["errors"])
        stage = self.call("POST", "/v1/admin/content-packages", json=package).json()
        self.assertEqual(stage["status"], "validated")
        result = self.call(
            "POST",
            f"/v1/admin/content-packages/{stage['id']}/commit",
            json={"hash": stage["hash"]},
        ).json()
        self.assertEqual(result["status"], "completed")
        self.assertEqual(result["items"][0]["entry_id"], imported_id)
        self.call("GET", f"{base}/{imported_id}", 404, actor="b")
        self.conn.execute(
            "DELETE FROM app.vocabulary_path_words WHERE lesson_id=%s", (imported_id,)
        )
        self.conn.execute(
            "DELETE FROM app.vocabulary_path_lessons WHERE id=%s", (imported_id,)
        )

    def test_six_level_import_review_and_path_visibility(self):
        # Disposable test DB only. Bundled samples are drafts; this does not approve them for dev.
        from pathlib import Path
        import csv

        folder = (
            Path(__file__).resolve().parents[3]
            / "openspec/changes/improve-vocabulary-learning-and-admin/demo-packs"
        )
        if not folder.is_dir():
            self.skipTest(
                "Internal editorial fixtures not included in source-only checkout"
            )
        from app.features.admin.admin_packages import validate_package

        for template in (
            "exam-scenario-draft.json",
            "word-draft.json",
            "lesson-draft.json",
        ):
            packet = json.loads((folder / template).read_text(encoding="utf8"))
            if template == "lesson-draft.json":
                # References are assigned by the server during import, not portable UUIDs.
                packet["items"][0]["content"]["entry_ids"] = [
                    str(uuid4()) for _ in range(10)
                ]
            for report in validate_package(packet["items"]):
                self.assertEqual(
                    report["errors"], [], (template, report["external_id"])
                )
        self.conn.execute(
            "UPDATE app.profiles SET role='admin' WHERE id=%s",
            (self.users["a"].user_id,),
        )
        import_url = "/v1/admin/imports"
        tag = uuid4().hex[:9]
        for level in range(1, 7):
            with self.subTest(hsk=level):
                csv_file = (folder / f"hsk-{level}-draft.csv").read_bytes()
                rows = list(csv.DictReader(csv_file.decode("utf-8-sig").splitlines()))
                self.assertEqual(len(rows), 10)
                media = self.call(
                    "POST",
                    "/v1/admin/media",
                    files={"file": (f"hsk-{level}.csv", csv_file, "text/csv")},
                    data={"kind": "import_file"},
                ).json()
                created = self.call(
                    "POST", import_url, 201, json={"file_media_id": media["media_id"]}
                ).json()
                target = f"{import_url}/{created['id']}"
                self.call(
                    "PATCH",
                    target + "/mapping",
                    json={
                        "expected_mapping_version": 1,
                        "columns": {k: k for k in rows[0]},
                    },
                )
                staged = self.call("POST", target + "/validate").json()
                self.assertEqual(staged["valid_rows"], 10)
                commit = {
                    "expected_mapping_version": 2,
                    "validated_hash": staged["validated_hash"],
                }
                key = uuid4()
                self.call("POST", target + "/confirm", key=key, json=commit)
                self.call("POST", target + "/confirm", key=key, json=commit)
                entries = self.call("GET", target + "/rows").json()["items"]
                self.assertEqual(len({w["entry_id"] for w in entries}), 10)
                revisions = self.conn.execute(
                    """SELECT entry_id,status,id FROM app.vocabulary_revisions
                       WHERE entry_id=ANY(%s::uuid[]) AND source_version='demo-1' """,
                    ([row["entry_id"] for row in entries],),
                ).fetchall()
                self.assertEqual(len(revisions), 10)
                self.assertEqual({r[1] for r in revisions}, {"draft"})
                transitions = "/v1/admin/content/bulk-transitions"
                for before, after in (
                    ("draft", "in_review"),
                    ("in_review", "published"),
                ):
                    self.call(
                        "POST",
                        transitions,
                        json={
                            "items": [
                                {"kind": "vocabulary", "revision_id": str(row[2])}
                                for row in revisions
                            ],
                            "expected_status": before,
                            "target_status": after,
                        },
                    )
                if level == 1:
                    self.assertEqual(
                        self.call(
                            "GET",
                            "/v1/admin/path-words",
                            params={"hsk_level": 1, "q": rows[0]["hanzi"]},
                        ).json()["items"][0]["example_hanzi"],
                        rows[0]["example_hanzi"],
                    )
                    self.call(
                        "GET",
                        "/v1/admin/path-words",
                        403,
                        actor="b",
                        params={"hsk_level": 1},
                    )
                    self.call(
                        "POST",
                        transitions,
                        403,
                        actor="b",
                        json={
                            "items": [
                                {
                                    "kind": "vocabulary",
                                    "revision_id": str(revisions[0][2]),
                                }
                            ],
                            "expected_status": "published",
                            "target_status": "withdrawn",
                        },
                    )
                code = f"demo-{tag}-{level}"
                path = f"/v1/admin/path-lessons/{code}"
                base = f"{BASE}/vocabulary-path/{code}"
                data = {
                    "title": f"HSK {level} QA",
                    "position": 10,
                    "hsk_level": level,
                    "entry_ids": [row["entry_id"] for row in entries],
                    "expected_revision": 0,
                }
                draft = self.call("PUT", path + "/draft", json=data).json()
                self.assertEqual(draft["word_count"], 10)
                self.call("GET", base, 404, actor="b")
                for old, new in (("draft", "in_review"), ("in_review", "published")):
                    self.call(
                        "PUT",
                        path + "/status",
                        json={"revision": 1, "expected_status": old, "status": new},
                    )
                live = self.call("GET", base, actor="b").json()
                self.assertEqual(len(live["words"]), 10)
                self.assertEqual(live["questions"], draft["preview"])
                self.assertEqual(len(live["questions"]), 5)
                self.assertEqual(
                    sum(w.get("illustration") is not None for w in live["words"]), 0
                )
                if level == 4:
                    self.call(
                        "PUT",
                        base + "/draft",
                        actor="b",
                        json={
                            "revision": 1,
                            "version": 0,
                            "stage": "words",
                            "index": 3,
                            "answers": [],
                        },
                    )
                    edited = {
                        **data,
                        "expected_revision": 1,
                        "title": "HSK 4 revision QA",
                    }
                    self.call("PUT", path + "/draft", json=edited)
                    original = self.call("GET", base, actor="b").json()
                    self.assertEqual(original["draft"]["index"], 3)
                    self.assertEqual(original["questions"], live["questions"])
                    self.call("PUT", path + "/draft", 409, json=edited)
                    for old, new in (("draft", "archived"), ("archived", "draft")):
                        self.call(
                            "PUT",
                            path + "/status",
                            json={"revision": 2, "expected_status": old, "status": new},
                        )
                    self.assertEqual(
                        self.call("GET", base, actor="b").json()["draft"]["index"], 3
                    )
                self.call(
                    "PUT",
                    path + "/status",
                    json={
                        "revision": 1,
                        "expected_status": "published",
                        "status": "withdrawn",
                    },
                )
                self.call("GET", base, 404, actor="b")
                self.call(
                    "POST",
                    transitions,
                    json={
                        "items": [
                            {"kind": "vocabulary", "revision_id": str(row[2])}
                            for row in revisions
                        ],
                        "expected_status": "published",
                        "target_status": "withdrawn",
                    },
                )

    def test_curriculum_online_offline_and_private_attempts(self):
        all_lessons = self.call("GET", f"{BASE}/lessons").json()["items"]
        self.assertEqual(
            {row["kind"] for row in all_lessons},
            {
                "pinyin",
                "radical",
                "grammar",
                "sentence_order",
                "pronunciation",
                "dictation",
            },
        )
        dictation = self.call("GET", f"{BASE}/lessons/dictation-tea").json()
        self.assertNotIn("audio_text", dictation["exercise"])
        self.assertNotIn("solution", dictation)
        pack = self.call("GET", f"{BASE}/offline-packs/1").json()
        self.assertEqual(len(pack["version"]), 64)
        self.assertIn(
            "solution",
            next(row for row in pack["items"] if row["id"] == "dictation-tea"),
        )
        self.call("POST", f"{BASE}/lessons/dictation-tea/audio", json={"revision": 1})
        self.call(
            "POST",
            f"{BASE}/lessons/pinyin-four-tones/audio",
            json={"revision": 1, "option_id": "c"},
        )
        path = f"{BASE}/lessons/sentence-school/attempts"
        self.call("POST", path, 422, json={"revision": 1, "answer": ["school"]})
        self.assertFalse(
            self.call(
                "POST",
                path,
                json={
                    "revision": 1,
                    "answer": ["school", "go", "i"],
                },
            ).json()["correct"]
        )
        wrong = self.call("GET", f"{BASE}/mistakes").json()["items"]
        self.assertEqual(
            [(row["source"], row["title"]) for row in wrong],
            [("lesson", "Ghép câu đi học")],
        )
        body = {"revision": 1, "answer": ["i", "go", "school"]}
        key = uuid4()
        answer = self.call("POST", path, key=key, json=body).json()
        self.assertTrue(answer["correct"])
        replay = self.call("POST", path, key=key, json=body)
        self.assertEqual(replay.headers["Idempotency-Replayed"], "true")
        self.assertEqual(replay.json(), answer)
        self.call(
            "POST",
            path,
            key=key,
            json={"revision": 1, "answer": ["school", "go", "i"]},
            status=409,
        )
        self.assertEqual(self.call("GET", f"{BASE}/goals").json()["completed"], 1)
        self.assertEqual(
            self.call("GET", f"{BASE}/mistakes", actor="b").json()["items"], []
        )
        self.assertEqual(self.call("GET", f"{BASE}/mistakes").json()["items"], [])

    def test_forgotten_word_leaves_the_mistakes_once_remembered(self):
        word = self.call(
            "POST",
            "/v1/learning-items",
            201,
            json={
                "source": {
                    "kind": "personal_new",
                    "personal": {
                        "source": {"kind": "manual"},
                        "hanzi": "雨伞",
                        "pinyin": "yǔsǎn",
                        "vietnamese": "cái ô",
                    },
                }
            },
        ).json()

        def rate(quality):
            self.conn.execute(
                "UPDATE app.review_schedules SET due_at=now()-interval '1 minute' WHERE item_id=%s",
                (word["id"],),
            )
            session = self.call("POST", "/v1/reviews/sessions", 201, json={}).json()
            card = session["cards"][0]
            path = f"/v1/reviews/session-items/{card['session_item_id']}"
            self.call("POST", f"{path}/reveal")
            self.call(
                "POST",
                f"{path}/ratings",
                201,
                json={
                    "quality": quality,
                    "expected_schedule_version": card["schedule_version"],
                },
            )

        rate(0)
        rows = self.call("GET", f"{BASE}/mistakes").json()["items"]
        self.assertEqual(
            [(row["source"], row["reference"], row["title"]) for row in rows],
            [("review", word["id"], "雨伞")],
        )
        rate(4)
        self.assertEqual(self.call("GET", f"{BASE}/mistakes").json()["items"], [])

    def test_private_deck_and_reminder(self):
        deck = f"{BASE}/decks/{uuid4()}"
        created = self.call("PUT", deck, json={"name": "Bộ từ đi học"}).json()
        self.assertEqual(len(self.call("GET", f"{BASE}/decks").json()["items"]), 1)
        self.call("GET", deck, 404, actor="b")
        word = self.call(
            "POST",
            "/v1/learning-items",
            201,
            json={
                "source": {
                    "kind": "personal_new",
                    "personal": {
                        "source": {"kind": "manual"},
                        "hanzi": "学校",
                        "pinyin": "xuéxiào",
                        "vietnamese": "trường học",
                    },
                }
            },
        ).json()
        item = f"{deck}/items/{word['id']}"
        self.call("PUT", item, 204)
        self.call("PUT", item, 204)
        self.assertEqual(
            self.call("GET", deck).json()["items"][0]["item_id"], word["id"]
        )
        self.call("DELETE", item, 204)
        self.call("DELETE", deck, 204)
        self.call("GET", deck, 404)
        self.assertIsNotNone(created["id"])
        reminder = f"{BASE}/reminder"
        body = {
            "enabled": True,
            "local_time": "19:30",
            "timezone": "Asia/Ho_Chi_Minh",
            "weekdays": [5, 1],
        }
        self.assertIsNotNone(self.call("PUT", reminder, json=body).json()["next_at"])
        self.assertEqual(self.call("GET", reminder).json()["weekdays"], [1, 5])
        self.assertFalse(self.call("GET", reminder, actor="b").json()["enabled"])
        self.call("PUT", reminder, 422, json={**body, "timezone": "bad/time-zone"})

    def test_lookup_replay_and_speech(self):
        entry, revision = uuid4(), uuid4()
        self.conn.execute(
            "INSERT INTO app.vocabulary (id,hanzi,reading_key,sense_id) VALUES (%s,'书','shu1',%s)",
            (entry, uuid4()),
        )
        self.conn.execute(
            """INSERT INTO app.vocabulary_revisions
           (id,entry_id,revision,status,pinyin_display,vietnamese,source_name,source_external_id,
            source_version,license,reviewed_at,published_at,content_hash)
           VALUES (%s,%s,1,'published','shū','sách','test','shu','v1','test',now(),now(),%s)""",
            (revision, entry, "a" * 64),
        )
        self.conn.execute(
            "UPDATE app.vocabulary SET published_revision_id=%s WHERE id=%s",
            (revision, entry),
        )
        self.conn.execute(
            "UPDATE app.vocabulary_revisions SET part_of_speech='danh từ' WHERE id=%s",
            (revision,),
        )
        words = self.call(
            "GET", f"{BASE}/dictionary", params={"q": "书", "part_of_speech": "danh từ"}
        ).json()
        self.assertEqual([item["entry_id"] for item in words["items"]], [str(entry)])
        none = self.call(
            "GET", f"{BASE}/dictionary", params={"q": "书", "with_examples": 1}
        ).json()
        self.assertEqual(none["items"], [])
        key = uuid4()
        path = f"{BASE}/lookups/{entry}"
        self.call("POST", path, 204, key=key)
        response = self.call("POST", path, 204, key=key)
        self.assertEqual(response.headers["Idempotency-Replayed"], "true")
        self.assertEqual(
            self.call("GET", f"{BASE}/lookups", actor="b").json()["items"], []
        )
        self.assertEqual(
            self.call("GET", f"{BASE}/lookups").json()["items"][0]["entry_id"],
            str(entry),
        )
        self.call("DELETE", f"{BASE}/lookups", 204)
        self.assertEqual(self.call("GET", f"{BASE}/lookups").json()["items"], [])
        speech = f"{BASE}/lessons/pronunciation-intro/transcriptions"
        key = uuid4()
        params = {
            "data": {"revision": "1"},
            "files": {"audio": ("clip.wav", wav(1), "audio/wav")},
        }
        response = self.call("POST", speech, key=key, **params)
        self.assertEqual(
            self.call("POST", speech, key=key, **params).json(), response.json()
        )
        self.assertEqual(self.stt.calls, 1)
        self.assertTrue(
            self.call(
                "POST",
                f"{BASE}/lessons/pronunciation-intro/attempts",
                json={
                    "revision": 1,
                    "answer": response.json()["transcript"],
                },
            ).json()["correct"]
        )
