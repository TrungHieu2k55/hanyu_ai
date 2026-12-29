"""Bounded, read-only checks. No provider calls on the HTTP path."""
import asyncio
import os
import time

from app.core.errors import ApiError
from app.infrastructure.postgres import one

SCHEMAS = {
    "accounts": "profiles consent_events feedback_reports",
    "vocabulary": "vocabulary vocabulary_revisions personal_entries personal_notes vocabulary_sample_mappings",
    "path": "vocabulary_path_lessons vocabulary_path_words vocabulary_path_progress vocabulary_path_requests",
    "review": "review_sessions review_session_items review_events review_schedules",
    "progress": "activity_events",
    "study": "study_lessons study_attempts study_decks study_deck_items study_reminders study_lookups study_lookup_receipts study_speech_requests study_speech_quota",
    "exams": "tests test_revisions questions test_attempts test_answers test_answer_saves",
    "admin": "import_batches import_rows admin_media_uploads",
    "path_admin": "path_admin_requests",
    "vocabulary_sync": "vocabulary_practice_state vocabulary_learning_preferences",
    "vocabulary_coach": "vocabulary_coach_requests",
    "content_packages": "admin_content_packages",
    "jobs": "ai_jobs operations",
    "media": "media_assets learning_audio learning_items",
    "writing": "characters character_revisions model_versions model_classes prediction_attempts quiz_attempts",
    "ocr": "ocr_scans ocr_tokens ocr_revisions",
    "conversation": "scenarios scenario_revisions roleplay_sessions roleplay_turns transcription_drafts",
    "tts": "tts_cache tts_uploads",
}


class HealthProbe:
    def __init__(self, db, cnn, settings):
        self.db = db
        self.cnn = cnn
        self.settings = settings
        self.lock = asyncio.Lock()
        self.expires = 0
        self.cached = {}

    async def checks(self):
        async with self.lock:
            if time.monotonic() >= self.expires:
                self.cached = await self._read()
                self.expires = time.monotonic() + 10
            return self.cached.copy()

    async def _read(self):
        checks = {k: "configured" if v else "missing" for k, v in self.settings.items()}
        checks.update({f"{key}_schema": "unknown" for key in SCHEMAS})
        checks.update(database="failed", ocr_lexicon="unknown", cnn_registry="unknown", vocabulary_details_insert="unknown")
        step = "database"
        try:
            async with asyncio.timeout(8), self.db.transaction(receipt=True) as tx:
                row = await one(tx, """
                    SELECT array_agg(relname::text) AS names,
                           to_regprocedure('app_private.ocr_lexicon()') IS NOT NULL AS lexicon,
                           EXISTS (
                               SELECT 1 FROM pg_attribute a
                               WHERE a.attrelid=to_regclass('app.vocabulary_revisions')
                                 AND a.attname='study_details' AND NOT a.attisdropped
                                 AND has_column_privilege('app_api',a.attrelid,a.attnum,'INSERT')
                           ) AS details_insert
                    FROM pg_class WHERE relnamespace = to_regnamespace('app')
                    AND relkind IN ('r','p','v','m')
                """)
                checks["database"] = "ok"
                checks["vocabulary_details_insert"] = "ok" if row["details_insert"] else "missing"
                tables = set(row["names"] or [])
                for key, names in SCHEMAS.items():
                    present = tables.issuperset(names.split())
                    checks[f"{key}_schema"] = "ok" if present else "missing"
                checks["ocr_lexicon"] = "ok" if row["lexicon"] else "missing"
                if self.cnn.model and checks["writing_schema"] == "ok":
                    step = "cnn_registry"
                    model = await self.cnn.published(tx)
                    checks[step] = "ok" if model is not None else "missing"
                    step = "database"
        except (ApiError, TimeoutError, OSError, ValueError):
            checks[step] = "failed"
        return checks


def ready(checks):
    return bool(checks) and all(value in ("ok", "configured") for value in checks.values())

def dev_checks():
    # Separate production workers can have their own environments.
    variables = {
        "job_worker_db": "HANYU_WORKER_DATABASE_URL",
        "media_cleanup_db": "HANYU_CLEANUP_DATABASE_URL",
        "account_deletion_db": "HANYU_DELETION_DATABASE_URL",
    }
    return {
        key: "configured" if os.getenv(name, "").strip() else "missing"
        for key, name in variables.items()
    }
