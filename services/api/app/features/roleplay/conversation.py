import asyncio
import hashlib
import os

import httpx
from datetime import UTC, datetime
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.core.contract import validator
from app.core.errors import ApiError, unavailable
from app.core.ports import Media
from app.core.validation import clean_text
from app.features.roleplay.conversation_providers import (
    GeminiConversation,
    TransientConversationError,
    transcription_hints,
)
from app.features.roleplay.openrouter import fallback_from_env
from app.features.speech.tts import SpeechProvider, speech_from_env
from app.infrastructure.postgres import Database, one
from app.infrastructure.storage import ImageStorage


_REPLY_FIELDS = ("reply_hanzi", "reply_pinyin", "reply_vietnamese", "feedback")


class ConversationWorker:
    def __init__(
        self,
        db: Database,
        storage: ImageStorage,
        provider,
        speech: SpeechProvider | None,
    ):
        self.db, self.storage, self.provider, self.speech = (
            db,
            storage,
            provider,
            speech,
        )

    async def _call(self, sql, params=()):
        async with self.db.transaction(worker=True) as tx:
            return await one(tx, sql, params)

    async def run_once(self):
        async with self.db.transaction(worker=True) as tx:
            await tx.execute("SELECT app_private.sweep_roleplay_jobs()")
            job = await one(tx, "SELECT * FROM app_private.claim_roleplay_job()")
        if job is None:
            return False
        args = (job["job_id"], job["lease_token"], job["lease_version"])
        owner_hash = self.db.subject_hash(job["owner_id"])
        beat = asyncio.create_task(self._heartbeat(args))
        body, audio, error = {}, None, None
        try:
            remaining = (job["processing_deadline"] - datetime.now(UTC)).total_seconds()
            async with asyncio.timeout(max(0, remaining)):
                data = await self._call(
                    "SELECT * FROM app_private.roleplay_input(%s,%s,%s,%s)",
                    (*args, owner_hash),
                )
                if data is None:
                    return True
                body, audio = await self._process(job, data, args, owner_hash)
        except TimeoutError:
            error = "JOB_TIMEOUT"
        except ApiError as exc:
            error = (
                exc.code
                if exc.code
                in {"MEDIA_EXPIRED", "INVALID_INPUT", "PROVIDER_UNAVAILABLE"}
                else "PROVIDER_UNAVAILABLE"
            )
        finally:
            beat.cancel()
            await asyncio.gather(beat, return_exceptions=True)
        await self._call(
            "SELECT app_private.finish_roleplay_job(%s,%s,%s,%s,%s,%s,%s)",
            (*args, owner_hash, Jsonb(body), audio, error),
        )
        return True

    async def _heartbeat(self, args):
        while True:
            await asyncio.sleep(3)
            row = await self._call(
                "SELECT app_private.heartbeat_roleplay_job(%s,%s,%s) AS active", args
            )
            if not row["active"]:
                return

    async def _process(self, job, data, args, owner_hash):
        model = job["provider_config"]["model"]
        if job["kind"] == "transcription":
            if data["object_key"] is None:
                raise ApiError(410, "MEDIA_EXPIRED", "Bản thu không còn khả dụng.")
            audio = await self.storage.fetch(data["object_key"])
            if hashlib.sha256(audio).hexdigest() != data["sha256"]:
                raise ApiError(422, "INVALID_INPUT", "Bản thu không hợp lệ.")
            options = {}
            if model == "gemini-3.5-transcribe":
                options["vocabulary"] = transcription_hints(data["scenario"].get("id"))
            async with asyncio.timeout(12):
                raw = await self.provider.transcribe(
                    model, Media(audio, data["mime_type"]), **options
                )
            transcript = raw.get("transcript") if isinstance(raw, dict) else None
            if not isinstance(transcript, str) or len(transcript) > 2000:
                raise unavailable("PROVIDER_UNAVAILABLE", "Bản chép không hợp lệ.")
            return {
                "transcript": clean_text(transcript) if transcript.strip() else ""
            }, None
        if job["kind"] == "turn_audio":
            return {}, await self._audio(
                args,
                owner_hash,
                model,
                job["provider_config"].get("tts_voice"),
                data["reply_hanzi"],
                15,
            )
        try:
            async with asyncio.timeout(20):
                reply = await self.provider.reply(model, data)
        except (TimeoutError, TransientConversationError):
            remaining = (job["processing_deadline"] - datetime.now(UTC)).total_seconds()
            async with asyncio.timeout(max(0, min(20, remaining - 2))):
                reply = await self.provider.reply(model, data)
        if not isinstance(reply, dict) or not all(
            key in reply for key in _REPLY_FIELDS
        ):
            raise unavailable("PROVIDER_UNAVAILABLE", "Hội thoại thiếu nội dung.")
        result = {key: reply[key] for key in _REPLY_FIELDS}
        turn_schema = {"$ref": "#/components/schemas/Turn"}
        # Validate provider fields using the same response schema as the API.
        example = {
            **result,
            "id": str(uuid4()),
            "session_id": str(uuid4()),
            "turn_number": 1,
            "transcript": data["confirmed_text"],
            "content_score": None,
            "scoring_version": None,
            "text_version": 1,
            "audio_media_id": None,
        }
        if not validator(turn_schema).is_valid(example) or any(
            not result[k].strip() or "\0" in result[k] for k in _REPLY_FIELDS[:3]
        ):
            raise unavailable(
                "PROVIDER_UNAVAILABLE", "Hội thoại trả dữ liệu không hợp lệ."
            )
        audio = None
        try:
            left = (job["processing_deadline"] - datetime.now(UTC)).total_seconds()
            if left > 2:
                audio = await self._audio(
                    args,
                    owner_hash,
                    job["provider_config"].get("tts_model"),
                    job["provider_config"].get("tts_voice"),
                    result["reply_hanzi"],
                    min(15, left - 1),
                )
        except (ApiError, TimeoutError):
            pass  # The text result can be committed, with a missing-audio warning.
        return result, audio

    async def _audio(self, args, owner_hash, model, voice, text, timeout):
        if self.speech is None or (self.speech.model, self.speech.voice) != (
            model,
            voice,
        ):
            raise unavailable("PROVIDER_UNAVAILABLE", "Chưa có giọng đọc phù hợp.")
        async with asyncio.timeout(timeout):
            data = await self.speech.speak(text)
            identifier = uuid4()
            sha = hashlib.sha256(data).hexdigest()
            row = await self._call(
                "SELECT app_private.stage_roleplay_audio(%s,%s,%s,%s,%s,%s,%s) AS path",
                (*args, identifier, len(data), sha, owner_hash),
            )
            if not row["path"]:
                raise unavailable("PROVIDER_UNAVAILABLE", "Phiên ghi âm đã kết thúc.")
            await self.storage.store(row["path"], Media(data, "audio/wav"))
        return identifier


async def main():
    from app.infrastructure.storage import SupabaseImageStorage

    names = (
        "HANYU_WORKER_DATABASE_URL",
        "SUPABASE_URL",
        "SUPABASE_STORAGE_KEY",
        "HANYU_SIGNING_KEY",
        "GEMINI_API_KEY",
    )
    config = {name: os.getenv(name, "").strip() for name in names}
    missing = [name for name, value in config.items() if not value]
    if missing:
        print(f"Missing conversation worker configuration: {', '.join(missing)}")
        return 2
    dsn, url, storage, signing, key = config.values()
    db = Database(dsn, signing.encode(), "")
    async with db.pooled(max_size=2), httpx.AsyncClient(timeout=20, follow_redirects=False) as client:
        fallback = fallback_from_env(client=client)
        worker = ConversationWorker(
            db,
            SupabaseImageStorage(url, storage, client=client),
            GeminiConversation(key, fallback, client=client),
            speech_from_env(client=client),
        )
        while True:
            try:
                if not await worker.run_once():
                    await asyncio.sleep(1)
            except ApiError:
                await asyncio.sleep(2)


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main(), loop_factory=asyncio.SelectorEventLoop))
