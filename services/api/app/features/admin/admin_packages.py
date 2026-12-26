"""Atomic, staged JSON packages using the existing editorial services."""

import hashlib
import json
from contextlib import asynccontextmanager
from dataclasses import replace
from uuid import uuid4, uuid5
from psycopg.errors import UniqueViolation

from app.core.contract import validator
from app.core.errors import ApiError, missing, unavailable
from app.core.ports import Call, Result
from app.features.admin.admin_content import AdminContent
from app.features.admin.admin_import import AdminImport
from app.features.admin.admin_path_lessons import AdminPathLessons
from app.infrastructure.operations import (
    fingerprint,
    lock_owner,
    lock_vocabulary_writes,
    write_receipt,
)
from app.infrastructure.postgres import many, one

_SCHEMAS = {
    "word": "AdminWordCreate",
    "exam": "AdminTestCreate",
    "scenario": "AdminScenarioCreate",
    "lesson": "AdminPackageLesson",
}
_OPERATIONS = {
    "word": "adminCreateWord",
    "exam": "adminCreateTest",
    "scenario": "adminCreateScenario",
    "lesson": "adminSavePathLesson",
}


def validate_package(items):
    seen = set()
    report = []
    for item in items:
        label = item["external_id"]
        key = (item["kind"], label)
        errors = []
        if key in seen:
            errors.append("Trùng mã học liệu trong gói.")
        seen.add(key)
        schema = validator({"$ref": "#/components/schemas/" + _SCHEMAS[item["kind"]]})
        for error in sorted(
            schema.iter_errors(item["content"]),
            key=lambda e: list(map(str, e.absolute_path)),
        ):
            path = "/".join(map(str, error.absolute_path)) or "content"
            errors.append(f"{path}: giá trị không hợp lệ.")
        report.append(
            {"external_id": label, "kind": item["kind"], "errors": errors[:20]}
        )
    return report


class _BoundDatabase:
    """Reuse a caller-owned transaction so editorial writes remain all-or-nothing."""

    def __init__(self, db, tx):
        self.db, self.tx = db, tx

    def __getattr__(self, name):
        return getattr(self.db, name)

    @asynccontextmanager
    async def transaction(self, *args, **kwargs):
        yield self.tx


class AdminPackages:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def _access(self, tx, call):
        await self.accounts.require_access(tx, call.identity, admin=True)
        ready = await one(
            tx, "SELECT to_regclass('app.admin_content_packages') IS NOT NULL AS ready"
        )
        if not ready["ready"]:
            raise unavailable("CONTENT_UNAVAILABLE", "Chưa bật nhập gói học liệu.")

    @staticmethod
    def _dto(row):
        return {
            "id": str(row["id"]),
            "package_key": row["package_key"],
            "version": row["version"],
            "status": row["status"],
            "hash": row["payload_hash"],
            "items": row["report"],
        }

    async def bulk_transition(self, call: Call) -> Result:
        body = call.body
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=True)
            await lock_owner(tx, call.identity.user_id)
            bound = AdminContent(_BoundDatabase(self.db, tx), self.accounts)
            results = []
            # Stable ordering avoids conflicting row-lock acquisition across admins.
            for item in sorted(
                body["items"], key=lambda v: (v["kind"], v["revision_id"])
            ):
                kind, revision = item["kind"], item["revision_id"]
                subcall = replace(
                    call,
                    operation="transitionContent",
                    path={"content_kind": kind, "revision_id": revision},
                    body={
                        "expected_status": body["expected_status"],
                        "target_status": body["target_status"],
                    },
                    idempotency_key=uuid5(call.idempotency_key, kind + ":" + revision),
                )
                saved = await bound.transition(subcall)
                results.append(
                    {
                        "kind": kind,
                        "revision_id": revision,
                        "status": saved.body["status"],
                    }
                )
        return Result(200, {"items": results})

    async def list(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            rows = await many(
                tx,
                """SELECT id::text AS id,package_key,version,status
                FROM app.admin_content_packages WHERE owner_id=%s ORDER BY created_at DESC,id LIMIT 50""",
                (call.identity.user_id,),
            )
        return Result(200, {"items": rows})

    async def get(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            row = await one(
                tx,
                """SELECT * FROM app.admin_content_packages WHERE owner_id=%s AND id=%s""",
                (call.identity.user_id, call.path["batch_id"]),
            )
            if not row:
                raise missing()
        return Result(200, {**self._dto(row), "payload": row["payload"]})

    async def stage(self, call: Call) -> Result:
        body = call.body
        digest = hashlib.sha256(
            json.dumps(body, ensure_ascii=False, sort_keys=True).encode()
        ).hexdigest()
        report = validate_package(body["items"])
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            await lock_owner(tx, owner)
            old = await one(
                tx,
                """SELECT * FROM app.admin_content_packages WHERE owner_id=%s AND package_key=%s AND version=%s""",
                (owner, body["package_key"], body["version"]),
            )
            if old and old["status"] == "completed":
                if old["payload_hash"] != digest:
                    raise ApiError(
                        409, "STALE_VERSION", "Gói đã nhập, hãy tăng phiên bản."
                    )
                return Result(200, self._dto(old), replayed=True)
            word_rows = []
            lesson_ids = set()
            for item, finding in zip(body["items"], report):
                if finding["errors"]:
                    continue
                content = item["content"]
                kind = item["kind"]
                if kind in {"exam", "scenario"}:
                    parts = (
                        content["content"]["questions"]
                        if kind == "exam"
                        else [content["content"]]
                    )
                    images = {
                        part["illustration"]["media_id"].lower()
                        for part in parts
                        if part.get("illustration")
                    }
                    if images:
                        ready = await one(
                            tx,
                            "SELECT count(*) AS n FROM app.learning_images WHERE id=ANY(%s::uuid[]) AND state='ready'",
                            (list(images),),
                        )
                        if ready["n"] != len(images):
                            finding["errors"].append(
                                "Có ảnh chưa sẵn sàng trong kho học liệu."
                            )
                if kind == "word":
                    word_rows.append((finding, {"content": content, "errors": []}))
                elif item["kind"] == "exam":
                    questions = content["content"]["questions"]
                    if len({q["position"] for q in questions}) != len(questions):
                        finding["errors"].append("Trùng thứ tự câu hỏi.")
                    audio = {
                        q["audio_media_id"]
                        for q in questions
                        if q.get("audio_media_id")
                    }
                    if audio:
                        count = await one(
                            tx,
                            "SELECT count(*) AS n FROM app.learning_audio WHERE id=ANY(%s::uuid[])",
                            (list(audio),),
                        )
                        if count["n"] != len(audio):
                            finding["errors"].append("Có audio chưa tải lên kho.")
                elif item["kind"] == "lesson":
                    if content["lesson_id"] in lesson_ids:
                        finding["errors"].append("Mã bài học đã có trong gói.")
                        continue
                    lesson_ids.add(content["lesson_id"])
                    latest = await one(
                        tx,
                        """SELECT coalesce(max(revision),0) AS revision
                        FROM app.vocabulary_path_lessons WHERE id=%s""",
                        (content["lesson_id"],),
                    )
                    if latest["revision"] != content["expected_revision"]:
                        finding["errors"].append("Phiên bản bài học đã thay đổi.")
                    count = await one(
                        tx,
                        """SELECT count(*) AS n, count(DISTINCT r.vietnamese) AS meanings
                        FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
                        WHERE v.id=ANY(%s::uuid[]) AND v.archived_at IS NULL AND r.status='published' AND r.hsk_level=%s
                        AND EXISTS (SELECT 1 FROM jsonb_array_elements(r.examples) e
                            WHERE length(btrim(e->>'hanzi'))>0 AND length(btrim(e->>'vietnamese'))>0)""",
                        (content["entry_ids"], content["hsk_level"]),
                    )
                    if count["n"] != len(content["entry_ids"]) or count["meanings"] < 5:
                        finding["errors"].append(
                            "Cần 10–15 từ đã công bố đúng cấp, có ví dụ và 5 nghĩa khác nhau."
                        )
                elif item["kind"] == "scenario":
                    ids = content["content"].get("vocabulary_entry_ids", [])
                    if ids:
                        count = await one(
                            tx,
                            "SELECT count(*) AS n FROM app.vocabulary WHERE id=ANY(%s::uuid[])",
                            (list(set(ids)),),
                        )
                        if count["n"] != len(set(ids)):
                            finding["errors"].append("Có từ tham chiếu không tồn tại.")
            importer = AdminImport(self.db, self.accounts, None)
            await importer._validate_sources(tx, [entry for _, entry in word_rows])
            for finding, entry in word_rows:
                finding["errors"].extend(error["message"] for error in entry["errors"])
            status = (
                "invalid" if any(item["errors"] for item in report) else "validated"
            )
            row = await one(
                tx,
                """INSERT INTO app.admin_content_packages(id,owner_id,package_key,version,payload_hash,payload,status,report)
              VALUES(%s,%s,%s,%s,%s,%s::jsonb,%s,%s::jsonb)
              ON CONFLICT(owner_id,package_key,version) DO UPDATE SET payload_hash=EXCLUDED.payload_hash,
                 payload=EXCLUDED.payload,status=EXCLUDED.status,report=EXCLUDED.report RETURNING *""",
                (
                    uuid4(),
                    owner,
                    body["package_key"],
                    body["version"],
                    digest,
                    json.dumps(body),
                    status,
                    json.dumps(report),
                ),
            )
        return Result(200, self._dto(row))

    async def commit(self, call: Call) -> Result:
        owner, batch = call.identity.user_id, call.path["batch_id"]
        async with self.db.transaction(call.identity) as tx:
            await self._access(tx, call)
            await lock_owner(tx, owner)
            row = await one(
                tx,
                "SELECT * FROM app.admin_content_packages WHERE id=%s AND owner_id=%s FOR UPDATE",
                (batch, owner),
            )
            if not row:
                raise missing()
            if row["payload_hash"] != call.body["hash"]:
                raise ApiError(409, "STALE_VERSION", "Gói đã thay đổi. Kiểm tra lại.")
            if row["status"] == "completed":
                return Result(200, self._dto(row), replayed=True)
            if row["status"] != "validated":
                raise ApiError(409, "INVALID_STATE", "Cần sửa các dòng lỗi.")
            await tx.execute(
                "SELECT pg_advisory_xact_lock(hashtextextended(%s,0))",
                ("package:" + row["package_key"] + ":" + row["version"],),
            )
            # Unique index prevents a duplicate package from another editor even if RLS hides it.
            await lock_vocabulary_writes(tx)
            bound = AdminContent(_BoundDatabase(self.db, tx), self.accounts)
            importer = AdminImport(_BoundDatabase(self.db, tx), self.accounts, None)
            result = []
            for item in row["payload"]["items"]:
                kind = item["kind"]
                subcall = replace(
                    call,
                    operation=_OPERATIONS[kind],
                    path={},
                    body=item["content"],
                    idempotency_key=uuid5(row["id"], kind + ":" + item["external_id"]),
                )
                try:
                    if kind == "word":
                        # Reuse the importer source mapping/deduplication, not a blind root insertion.
                        entry, revision, change = await importer._import_word(
                            tx, owner, item["content"]
                        )
                        if change != "same":
                            operation = "admin.word.create"
                            digest = fingerprint(subcall, operation, item["content"])
                            audit = await write_receipt(
                                tx,
                                subcall,
                                operation,
                                digest,
                                revision,
                                "vocabulary_revision",
                            )
                            await AdminContent._audit(
                                tx,
                                owner,
                                audit,
                                operation,
                                "vocabulary",
                                revision,
                                None,
                                "draft",
                            )
                        response = {
                            "entry_id": str(entry),
                            "revision_id": str(revision),
                            "change": change,
                        }
                    elif kind == "lesson":
                        body = dict(item["content"])
                        lesson_id = body.pop("lesson_id")
                        lesson = AdminPathLessons(
                            _BoundDatabase(self.db, tx), self.accounts
                        )
                        saved = await lesson.save(
                            replace(subcall, path={"lesson_id": lesson_id}, body=body)
                        )
                        response = {
                            "entry_id": lesson_id,
                            "revision_id": str(saved.body["revision"]),
                            "change": "new",
                        }
                    else:
                        operation = (
                            bound.revise_test
                            if kind == "exam"
                            else bound.revise_scenario
                        )
                        saved = await operation(subcall)
                        response = {
                            "entry_id": str(
                                saved.body[
                                    "test_id" if kind == "exam" else "scenario_id"
                                ]
                            ),
                            "revision_id": str(saved.body["latest"]["id"]),
                            "change": "new",
                        }
                except ApiError as exc:
                    raise ApiError(
                        exc.status,
                        exc.code,
                        f"Mục {item['external_id']}: {exc.message}",
                    ) from exc
                result.append(
                    {
                        "external_id": item["external_id"],
                        "kind": kind,
                        "errors": [],
                        **response,
                    }
                )
            try:
                saved = await one(
                    tx,
                    """UPDATE app.admin_content_packages SET status='completed',report=%s::jsonb
                    WHERE id=%s RETURNING *""",
                    (json.dumps(result), batch),
                )
            except UniqueViolation as exc:
                raise ApiError(
                    409, "STALE_VERSION", "Gói và phiên bản này đã được nhập."
                ) from exc
        return Result(200, self._dto(saved))
