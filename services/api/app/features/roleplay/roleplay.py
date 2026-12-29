from difflib import SequenceMatcher
from uuid import uuid4

from psycopg.types.json import Jsonb

from app.core.errors import ApiError, missing
from app.core.ports import Call, Result
from app.core.validation import check_version, clean_text
from app.features.accounts.accounts import Accounts
from app.features.study.answer_text import normalize_answer
from app.features.media.learning_images import public_illustration
from app.infrastructure.operations import fingerprint, lock_owner, receipt, write_receipt
from app.infrastructure.postgres import Database, many, one

_SESSION = (
    "id, scenario_snapshot, hsk_level, status, completed_turns, version, created_at"
)
_DRAFT = "id, session_id, raw_transcript, manual_text, confirmed_text, status, version"


async def guard_new_draft(tx, owner, session, *, replace_empty_audio=False):
    # Call after locking the owner and checking the idempotency receipt.
    pending = await one(
        tx,
        """SELECT id, audio_media_id, raw_transcript, manual_text, confirmed_text, status
           FROM app.transcription_drafts WHERE owner_id=%s AND session_id=%s
           AND status IN ('draft','confirmed') ORDER BY created_at DESC, id DESC LIMIT 1""",
        (owner, session),
    )
    if pending is None:
        return
    if (
        replace_empty_audio
        and pending['status'] == 'draft'
        and pending['audio_media_id'] is not None
        and not any(pending[field] for field in ('raw_transcript', 'manual_text', 'confirmed_text'))
    ):
        await tx.execute(
            """UPDATE app.transcription_drafts SET status='discarded',version=version+1
               WHERE owner_id=%s AND session_id=%s AND id=%s""",
            (owner, session, pending['id']),
        )
        return
    raise ApiError(409, 'DRAFT_IN_PROGRESS', 'Phiên đã có bản nháp. Hãy tiếp tục bản đang làm.')


def reference_score(text, reference):
    if not reference:
        return None
    actual = normalize_answer(text)
    return max(
        round(100 * SequenceMatcher(None, actual, normalize_answer(answer), autojunk=False).ratio())
        for answer in reference["accepted"]
    )


def public_scenario(snapshot):
    references = snapshot.get("reference_turns", {})
    public = {key: value for key, value in snapshot.items() if key not in {"reference_turns", "hsk_level"}}
    if references:
        public["practice_prompts"] = {
            number: item["prompt_vi"] for number, item in references.items()
        }
    return public


def session_level(row):
    # The column only accepts levels 1-3, so the snapshot holds the real one.
    return row["scenario_snapshot"].get("hsk_level", row["hsk_level"])


def session_summary(row):
    return {
        "id": str(row["id"]),
        "hsk_level": session_level(row),
        "status": row["status"],
        "completed_turns": row["completed_turns"],
        "version": row["version"],
        "created_at": row["created_at"].isoformat(),
    }


def draft_dto(row):
    return {
        "id": str(row["id"]),
        "session_id": str(row["session_id"]),
        "raw_transcript": row["raw_transcript"],
        "confirmed_text": row["confirmed_text"] or row["manual_text"],
        "status": row["status"],
        "version": row["version"],
    }


class Roleplay:
    def __init__(self, db: Database, accounts: Accounts, models: dict | None = None):
        self.db = db
        self.accounts = accounts
        self.models = models or {}

    @staticmethod
    async def _session(tx, owner, session, *, replay=False):
        row = await one(
            tx,
            f"SELECT {_SESSION} FROM app.roleplay_sessions WHERE owner_id=%s AND id=%s",
            (owner, session),
        )
        if row is None:
            if replay:
                raise ApiError(410, "RESOURCE_GONE", "Phiên đã được xóa.")
            raise missing()
        return row

    @staticmethod
    async def _draft(tx, owner, session, draft, *, replay=False):
        row = await one(
            tx,
            f"""SELECT {_DRAFT} FROM app.transcription_drafts
                WHERE owner_id=%s AND session_id=%s AND id=%s""",
            (owner, session, draft),
        )
        if row is None:
            if replay:
                raise ApiError(410, "RESOURCE_GONE", "Bản nháp đã được xóa.")
            raise missing()
        return row

    async def _view(self, tx, owner, row):
        turns = await many(
            tx,
            """SELECT id,session_id,turn_number,transcript,reply_hanzi,reply_pinyin,reply_vietnamese,
             feedback,text_version,audio_media_id FROM app.roleplay_turns
             WHERE owner_id=%s AND session_id=%s ORDER BY turn_number""",
            (owner, row["id"]),
        )
        active = await one(
            tx,
            """SELECT id FROM app.ai_jobs WHERE owner_id=%s AND session_id=%s
                  AND ((status='queued' AND queue_deadline>clock_timestamp())
                    OR (status='processing' AND processing_deadline>clock_timestamp()))""",
            (owner, row["id"]),
        )
        pending = None
        if row["status"] == "active":
            pending = await one(
                tx,
                """SELECT id FROM app.transcription_drafts
                   WHERE owner_id=%s AND session_id=%s AND status IN ('draft', 'confirmed')
                   ORDER BY created_at DESC, id DESC LIMIT 1""",
                (owner, row["id"]),
            )
        snapshot = row["scenario_snapshot"]
        references = snapshot.get("reference_turns", {})
        items = []
        for turn in turns:
            reference = references.get(str(turn["turn_number"]))
            score = reference_score(turn["transcript"], reference)
            items.append({
                **turn,
                "id": str(turn["id"]),
                "session_id": str(turn["session_id"]),
                "audio_media_id": str(turn["audio_media_id"])
                if turn["audio_media_id"]
                else None,
                "content_score": score,
                "scoring_version": "content-match-v1" if score is not None else None,
            })
        return {
            **session_summary(row),
            "scenario": public_scenario(snapshot),
            "active_job_id": str(active["id"]) if active else None,
            "pending_draft_id": str(pending["id"]) if pending else None,
            "reply_configured": "turn" in self.models,
            "transcription_configured": "transcription" in self.models,
            "turns": items,
        }

    async def start(self, call: Call) -> Result:
        owner, body = call.identity.user_id, call.body
        operation = "roleplay.start"
        digest = fingerprint(call, operation, body)
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                return Result(
                    201,
                    await self._view(
                        tx, owner, await self._session(tx, owner, prior, replay=True)
                    ),
                    replayed=True,
                )
            scenario = await one(
                tx,
                """SELECT s.id, s.title, r.id AS revision_id, r.content, r.illustration
                FROM app.scenarios s JOIN app.scenario_revisions r ON r.id=s.published_revision_id
                WHERE s.id=%s AND r.status='published'""",
                (body["scenario_id"],),
            )
            if scenario is None:
                raise missing()
            snapshot = {
                "id": scenario["id"],
                "title": scenario["title"],
                "revision_id": str(scenario["revision_id"]),
                "max_turns": 8,
                "hsk_level": body["hsk_level"],
                "illustration": public_illustration(scenario["illustration"]),
                **{
                    k: scenario["content"][k]
                    for k in ("learner_role", "ai_role", "goal", "opening")
                },
            }
            if references := scenario["content"].get("reference_turns"):
                snapshot["reference_turns"] = references
            session = uuid4()
            op_id = await write_receipt(
                tx, call, operation, digest, session, "roleplay_session"
            )
            row = await one(
                tx,
                f"""INSERT INTO app.roleplay_sessions
                (id,owner_id,operation_id,scenario_revision_id,scenario_snapshot,hsk_level)
                VALUES (%s,%s,%s,%s,%s,%s) RETURNING {_SESSION}""",
                (
                    session,
                    owner,
                    op_id,
                    scenario["revision_id"],
                    Jsonb(snapshot),
                    min(body["hsk_level"], 3),
                ),
            )
            return Result(201, await self._view(tx, owner, row))

    async def get(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            row = await self._session(
                tx, call.identity.user_id, call.path["session_id"]
            )
            return Result(200, await self._view(tx, call.identity.user_id, row))

    async def list(self, call: Call) -> Result:
        owner, limit = call.identity.user_id, call.query.get("limit", 20)
        scope = f"roleplay:{owner}"
        date, cursor_id = self.db.read_cursor(scope, call.query.get("cursor"))
        sql = f"SELECT {_SESSION} FROM app.roleplay_sessions WHERE owner_id=%s"
        args = [owner]
        if date is not None:
            sql += " AND (created_at,id) < (%s,%s)"
            args.extend((date, cursor_id))
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            rows = await many(
                tx,
                sql + " ORDER BY created_at DESC,id DESC LIMIT %s",
                (*args, limit + 1),
            )
        return Result(
            200,
            {
                "items": [
                    {
                        **session_summary(r),
                        "scenario_id": r["scenario_snapshot"]["id"],
                        "title": r["scenario_snapshot"]["title"],
                    }
                    for r in rows[:limit]
                ],
                "next_cursor": self.db.cursor(scope, rows[limit - 1])
                if len(rows) > limit
                else None,
            },
        )

    async def end_or_delete(self, call: Call) -> Result:
        owner, session = call.identity.user_id, call.path["session_id"]
        delete = call.operation == "deleteRoleplay"
        operation = "roleplay.delete" if delete else "roleplay.end"
        params = call.query if delete else call.body
        digest = fingerprint(call, operation, {"session_id": session, **params})
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                if delete:
                    return Result(204, replayed=True)
                return Result(
                    200,
                    await self._view(
                        tx, owner, await self._session(tx, owner, prior, replay=True)
                    ),
                    replayed=True,
                )
            row = await self._session(tx, owner, session)
            check_version(row, params["expected_version"])
            if delete or row["status"] == "active":
                await tx.execute(
                    """UPDATE app.ai_jobs SET status='canceled',completed_at=clock_timestamp(),
                    lease_token=NULL,locked_until=NULL WHERE owner_id=%s AND session_id=%s
                    AND status IN ('queued','processing')""",
                    (owner, session),
                )
            if delete:
                await tx.execute(
                    """UPDATE app.media_assets SET state='delete_pending',expires_at=clock_timestamp(),
                    version=version+1 WHERE owner_id=%s AND state NOT IN ('deleted','delete_pending') AND id IN (
                    SELECT audio_media_id FROM app.transcription_drafts WHERE owner_id=%s AND session_id=%s
                    UNION SELECT audio_media_id FROM app.roleplay_turns WHERE owner_id=%s AND session_id=%s
                    )""",
                    (owner, owner, session, owner, session),
                )
                await tx.execute(
                    """DELETE FROM app.activity_events WHERE owner_id=%s AND turn_id IN
                    (SELECT id FROM app.roleplay_turns WHERE owner_id=%s AND session_id=%s)""",
                    (owner, owner, session),
                )
                await tx.execute(
                    "DELETE FROM app.ai_jobs WHERE owner_id=%s AND session_id=%s",
                    (owner, session),
                )
                await tx.execute(
                    "DELETE FROM app.roleplay_turns WHERE owner_id=%s AND session_id=%s",
                    (owner, session),
                )
                await tx.execute(
                    "DELETE FROM app.transcription_drafts WHERE owner_id=%s AND session_id=%s",
                    (owner, session),
                )
                await tx.execute(
                    "DELETE FROM app.roleplay_sessions WHERE owner_id=%s AND id=%s",
                    (owner, session),
                )
            elif row["status"] == "active":
                await tx.execute(
                    """UPDATE app.transcription_drafts SET status='discarded',version=version+1
                    WHERE owner_id=%s AND session_id=%s AND status IN ('draft','confirmed')""",
                    (owner, session),
                )
                row = await one(
                    tx,
                    f"""UPDATE app.roleplay_sessions SET status='ended',ended_at=clock_timestamp(),
                    version=version+1 WHERE owner_id=%s AND id=%s RETURNING {_SESSION}""",
                    (owner, session),
                )
            await write_receipt(
                tx, call, operation, digest, row["id"], "roleplay_session"
            )
            return (
                Result(204) if delete else Result(200, await self._view(tx, owner, row))
            )

    async def draft(self, call: Call) -> Result:
        owner, session = call.identity.user_id, call.path["session_id"]
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            row = await self._draft(tx, owner, session, call.path["draft_id"])
        return Result(200, draft_dto(row))

    async def write_draft(self, call: Call) -> Result:
        owner, session = call.identity.user_id, call.path["session_id"]
        create = call.operation == "createTextDraft"
        operation = "roleplay.text_draft" if create else "roleplay.confirm"
        body = {**call.body, "text": clean_text(call.body["text"])}
        digest = fingerprint(call, operation, {**call.path, **body})
        status = 201 if create else 200
        async with self.db.transaction(call.identity) as tx:
            await lock_owner(tx, owner)
            await self.accounts.require_access(tx, call.identity)
            prior = await receipt(tx, call, operation, digest)
            if prior is not None:
                return Result(
                    status,
                    draft_dto(
                        await self._draft(tx, owner, session, prior, replay=True)
                    ),
                    replayed=True,
                )
            row = await self._session(tx, owner, session)
            if row["status"] != "active":
                raise ApiError(409, "INVALID_STATE", "Phiên hội thoại đã kết thúc.")
            if create:
                await guard_new_draft(tx, owner, session)
                identifier = uuid4()
                op_id = await write_receipt(
                    tx, call, operation, digest, identifier, "transcription_draft"
                )
                draft = await one(
                    tx,
                    f"""INSERT INTO app.transcription_drafts
                    (id, owner_id, session_id, operation_id, manual_text)
                    VALUES (%s,%s,%s,%s,%s) RETURNING {_DRAFT}""",
                    (identifier, owner, session, op_id, body["text"]),
                )
            else:
                draft = await self._draft(tx, owner, session, call.path["draft_id"])
                if draft["status"] not in {"draft", "confirmed"}:
                    raise ApiError(409, "INVALID_STATE", "Bản nháp không còn sửa được.")
                in_flight = await one(
                    tx,
                    """SELECT id FROM app.ai_jobs WHERE owner_id=%s AND draft_id=%s
                     AND ((status='queued' AND queue_deadline>clock_timestamp())
                     OR (status='processing' AND processing_deadline>clock_timestamp()))""",
                    (owner, draft["id"]),
                )
                if in_flight is not None:
                    raise ApiError(
                        409, "TURN_IN_PROGRESS", "Phiên đang xử lý bản nháp."
                    )
                check_version(draft, body["expected_version"])
                draft = await one(
                    tx,
                    f"""UPDATE app.transcription_drafts SET confirmed_text=%s,status='confirmed',
                   confirmed_at=clock_timestamp(),version=version+1 WHERE owner_id=%s AND session_id=%s AND id=%s
                   RETURNING {_DRAFT}""",
                    (body["text"], owner, session, draft["id"]),
                )
                await write_receipt(
                    tx, call, operation, digest, draft["id"], "transcription_draft"
                )
            return Result(status, draft_dto(draft))
