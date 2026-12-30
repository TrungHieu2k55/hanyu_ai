"""Check Supabase dev connectivity without changing remote data."""

import asyncio
import os

import httpx
import psycopg

from app.features.accounts.accounts import policies_from_env
from app.core.errors import ApiError
from app.backend import PostgresBackend, postgres_backend_from_env
from app.core.auth import SupabaseJwtVerifier
from app.features.ocr.ocr_providers import build_providers, pinned_models_from_env
from app.features.roleplay.openrouter import fallback_from_env
from app.infrastructure.health import ready
from app.infrastructure.postgres import Database, one, server_loop_factory
from app.infrastructure.storage import BUCKET, LEARNING_BUCKET, SupabaseImageStorage


def setting(name: str) -> str:
    return os.getenv(name, "").strip()


async def auth_and_storage() -> bool:
    url = setting("SUPABASE_URL")
    publishable = setting("SUPABASE_PUBLISHABLE_KEY")
    secret = setting("SUPABASE_STORAGE_KEY")
    try:
        storage = SupabaseImageStorage(url, secret)
    except ValueError:
        print("FAIL Auth/Storage: SUPABASE_URL phải là HTTPS origin.")
        return False
    healthy = False
    if publishable.startswith("sb_publishable_"):
        try:
            async with httpx.AsyncClient(timeout=8, follow_redirects=False) as client:
                response = await client.get(
                    f"{url.rstrip('/')}/auth/v1/settings", headers={"apikey": publishable}
                )
            healthy = response.status_code == 200
            print(f"{'PASS' if healthy else 'FAIL'} Auth: HTTP {response.status_code}")
        except httpx.HTTPError as error:
            print(f"FAIL Auth: {type(error).__name__}")
    else:
        print("FAIL Auth: cần SUPABASE_PUBLISHABLE_KEY.")
    if not secret or secret.startswith("sb_publishable_"):
        print("FAIL Storage: cần SUPABASE_STORAGE_KEY của server.")
        return False
    for bucket in (BUCKET, LEARNING_BUCKET):
        try:
            response = await storage.request("GET", f"/bucket/{bucket}")
            data = response.json() if response.status_code == 200 else None
            private = (
                isinstance(data, dict)
                and data.get("id") == bucket
                and data.get("public") is False
            )
            print(f"{'PASS' if private else 'FAIL'} Storage {bucket}: HTTP {response.status_code}, private={private}")
            healthy = healthy and private
        except (ApiError, ValueError) as error:
            print(f"FAIL Storage {bucket}: {type(error).__name__}")
            healthy = False
    return healthy


async def database() -> bool:
    dsn = setting("HANYU_DATABASE_URL")
    if not dsn:
        print("FAIL PostgreSQL: thiếu HANYU_DATABASE_URL.")
        return False
    try:
        db = Database(dsn, b"", "")
        async with db.transaction(receipt=True) as tx:
            state = await one(
                tx,
                """
                SELECT current_user = 'app_api' AS role_set,
                       to_regclass('app.vocabulary_path_lessons') IS NOT NULL AS path_schema,
                       to_regprocedure('app_private.read_access(uuid,uuid,text)') IS NOT NULL AS access_function,
                       coalesce((SELECT NOT (rolsuper OR rolbypassrls) FROM pg_roles
                                 WHERE rolname = session_user), false) AS limited_login,
                       coalesce((SELECT strpos(pg_get_constraintdef(c.oid), '6') > 0
                                 FROM pg_constraint c
                                 WHERE c.conrelid = to_regclass('app.profiles')
                                   AND c.conname = 'profiles_hsk_target_check'), false) AS hsk6_target
                """,
            )
        healthy = bool(state and all(state.values()))
        print(f"{'PASS' if healthy else 'FAIL'} PostgreSQL: role app_api, schema và quyền login.")
        if state and not state["hsk6_target"]:
            print("FAIL PostgreSQL: thiếu migration 202612110001_hsk6_profile_target.sql (hsk_target 1..6).")
        return healthy
    except (ApiError, psycopg.Error, ValueError) as error:
        print(f"FAIL PostgreSQL: {type(error).__name__}")
        return False


def learner_config() -> bool:
    key_ready = len(setting("HANYU_SIGNING_KEY").encode()) >= 32
    terms = setting("HANYU_TERMS_VERSION")
    try:
        policies_ready = bool(terms and policies_from_env(terms))
    except (ValueError, OSError):
        policies_ready = False
    print(f"{'PASS' if key_ready else 'FAIL'} HANYU_SIGNING_KEY: ít nhất 32 byte.")
    print(f"{'PASS' if policies_ready else 'FAIL'} Điều khoản: cần phiên bản và bộ chính sách khớp nhau.")
    return key_ready and policies_ready


async def role_check(variable: str, worker: bool = False) -> bool:
    dsn = setting(variable)
    if not dsn:
        print(f"MISSING {variable}")
        return False
    try:
        async with Database(dsn, b"", "").transaction(worker=worker) as tx:
            state = await one(tx, """
                SELECT current_user = %s AS role_set,
                       NOT (rolsuper OR rolbypassrls) AS limited_login
                FROM pg_roles WHERE rolname = session_user
            """, ("app_worker" if worker else "app_cleanup",))
        valid = bool(state and all(state.values()))
    except (ApiError, ValueError, psycopg.Error, OSError):
        valid = False
    print(f"{'PASS' if valid else 'FAIL'} {variable} role")
    return valid


async def modules() -> bool:
    try:
        backend = postgres_backend_from_env()
        if not isinstance(backend, PostgresBackend):
            return False
        checks = await backend.health.checks()
        checks["jwt"] = "configured" if SupabaseJwtVerifier.from_environment().configured else "missing"
        if checks["cnn_registry"] == "ok":
            async with backend.db.transaction(receipt=True) as tx:
                model = await backend.cnn.published(tx)
                if model:
                    labels = await one(tx, """
                        SELECT count(DISTINCT class_index) AS total,
                               min(class_index) AS first_idx, max(class_index) AS last_idx
                        FROM app.model_classes WHERE model_id = %s
                    """, (model["id"],))
                    width = backend.cnn.model.class_count
                    matched = (labels["total"] == width and labels["first_idx"] == 0
                               and labels["last_idx"] == width - 1)
                    print(f"CNN labels: {labels['total']}/{width}")
                    checks["cnn_labels"] = "ok" if matched else "failed"
                else:
                    checks["cnn_registry"] = "missing"
        for key, value in checks.items():
            print(f"{key}: {value}")
        async with httpx.AsyncClient() as client:
            providers = build_providers(client, pinned_models_from_env())
        print("OCR configured:", ", ".join(sorted(providers)) or "none")
        print("OpenRouter:", "configured" if fallback_from_env() else "optional, disabled")
        return ready(checks) and bool(providers)
    except Exception as exc:
        print(f"FAIL module initialization: {type(exc).__name__}")
        return False


async def main() -> int:
    results = await asyncio.gather(
        auth_and_storage(), database(), modules(),
        role_check("HANYU_WORKER_DATABASE_URL", worker=True),
        role_check("HANYU_CLEANUP_DATABASE_URL"),
        role_check("HANYU_DELETION_DATABASE_URL"),
    )
    configured = learner_config()
    return 0 if all(results) and configured else 1


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main(), loop_factory=server_loop_factory))
