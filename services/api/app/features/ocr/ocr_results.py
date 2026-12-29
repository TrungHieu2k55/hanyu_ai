from uuid import UUID

from psycopg.types.json import Jsonb

from app.infrastructure.postgres import Database, many


async def insert_tokens(tx, owner: UUID, revision: UUID, tokens: list[dict]) -> None:
    await tx.execute(
        """
        INSERT INTO app.ocr_tokens (owner_id, revision_id, position, hanzi, pinyin)
        SELECT %s, %s, (i - 1)::integer, token ->> 'hanzi', token ->> 'pinyin'
        FROM jsonb_array_elements(%s) WITH ORDINALITY AS entries(token, i)
        """,
        (owner, revision, Jsonb(tokens)),
    )


async def token_page(
    tx,
    db: Database,
    owner: UUID,
    scan: UUID,
    revision: dict,
    limit: int = 100,
    cursor: str | None = None,
) -> dict:
    scope = f"ocr-tokens:{owner}:{scan}:{revision['revision']}"
    position = db.read_position(scope, cursor)
    rows = await many(
        tx,
        """
        SELECT t.id,t.position,t.hanzi,
               coalesce(live.pinyin,t.pinyin) AS pinyin,
               coalesce(t.vietnamese,live.vietnamese) AS vietnamese,
               t.confidence,coalesce(t.entry_id,live.entry_id) AS entry_id,
               CASE WHEN live.entry_id IS NOT NULL THEN 'matched' ELSE t.lookup_state END AS lookup_state,
               coalesce(t.saved_item_id,i.id) AS saved_item_id
        FROM app.ocr_tokens t
        LEFT JOIN LATERAL (
          SELECT v.id AS entry_id,r.pinyin_display AS pinyin,r.vietnamese
          FROM app.vocabulary v JOIN app.vocabulary_revisions r
            ON r.id=v.published_revision_id AND r.status='published'
          WHERE t.entry_id IS NULL AND v.hanzi=t.hanzi
          AND NOT EXISTS (
            SELECT 1 FROM app.vocabulary other JOIN app.vocabulary_revisions rev
              ON rev.id=other.published_revision_id AND rev.status='published'
            WHERE other.hanzi=v.hanzi AND other.id<>v.id
          )
          LIMIT 1
        ) live ON true
        LEFT JOIN app.learning_items i
          ON i.owner_id=t.owner_id AND i.entry_id=coalesce(t.entry_id,live.entry_id) AND i.status='active'
        WHERE t.owner_id = %s AND t.revision_id = %s AND t.position > %s
        ORDER BY t.position LIMIT %s
        """,
        (owner, revision["id"], position, limit + 1),
    )
    page = rows[:limit]
    for row in page:
        for name in ("id", "entry_id", "saved_item_id"):
            row[name] = str(row[name]) if row[name] is not None else None
        if row["confidence"] is not None:
            row["confidence"] = float(row["confidence"])
    return {
        "items": page,
        "next_cursor": db.position_cursor(scope, page[-1]["position"])
        if len(rows) > limit
        else None,
    }
