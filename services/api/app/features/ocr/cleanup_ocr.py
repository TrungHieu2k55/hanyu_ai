import asyncio
import os

from app.core.errors import ApiError
from app.infrastructure.postgres import Database, many
from app.infrastructure.storage import BUCKET, ImageStorage, LEARNING_BUCKET, LEARNING_IMAGE_BUCKET, SupabaseImageStorage


async def clean_batch(
    db: Database,
    storage: ImageStorage,
    limit: int = 20,
    *,
    learning_storage: ImageStorage | None = None,
    illustration_storage: ImageStorage | None = None,
) -> tuple[int, int]:
    async with db.transaction() as tx:
        await tx.execute("SELECT app_private.purge_study_speech()")
        pending = await many(
            tx, "SELECT * FROM app_private.claim_ocr_media_cleanup(%s)", (limit,)
        )
    deleted = failed = 0
    for item in pending:
        if item["bucket"] != BUCKET:
            failed += 1
            continue
        try:
            await storage.remove(item["object_key"])
        except ApiError:
            failed += 1
            continue
        async with db.transaction() as tx:
            await tx.execute(
                "SELECT app_private.finish_ocr_media_cleanup(%s, %s)",
                (item["id"], item["version"]),
            )
        deleted += 1
    for bucket, claim, finish in (
        (learning_storage, "claim_admin_media_cleanup", "finish_admin_media_cleanup"),
        (learning_storage, "claim_tts_cleanup", "finish_tts_cleanup"),
        (illustration_storage, "claim_learning_image_cleanup", "finish_learning_image_cleanup"),
    ):
        if bucket is None:
            continue
        async with db.transaction() as tx:
            shared = await many(tx, f"SELECT * FROM app_private.{claim}(%s)", (limit,))
        for item in shared:
            try:
                await bucket.remove(item["object_key"])
            except ApiError:
                failed += 1
                continue
            async with db.transaction() as tx:
                await tx.execute(f"SELECT app_private.{finish}(%s)", (item["id"],))
            deleted += 1
    return deleted, failed


async def main() -> int:
    dsn, url, key = [
        os.getenv(name, "").strip()
        for name in (
            "HANYU_CLEANUP_DATABASE_URL",
            "SUPABASE_URL",
            "SUPABASE_STORAGE_KEY",
        )
    ]
    if not all((dsn, url, key)):
        print("Set the cleanup database URL, Supabase origin and Storage key.")
        return 2
    try:
        removed, pending = await clean_batch(
            Database(dsn, b"", ""),
            SupabaseImageStorage(url, key),
            learning_storage=SupabaseImageStorage(url, key, bucket=LEARNING_BUCKET),
            illustration_storage=SupabaseImageStorage(url, key, bucket=LEARNING_IMAGE_BUCKET),
        )
    except ApiError as exc:
        print(f"OCR cleanup: {exc.code}")
        return 1
    print(f"OCR cleanup: deleted={removed} pending_retry={pending}")
    return int(pending > 0)


if __name__ == "__main__":
    raise SystemExit(asyncio.run(main(), loop_factory=asyncio.SelectorEventLoop))
