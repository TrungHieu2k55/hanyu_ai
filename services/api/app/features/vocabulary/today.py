"""One small, changing item for the learner Home page, plus today's lesson state."""

import random
from datetime import date

from app.core.ports import Call, Result
from app.infrastructure.postgres import many, one

# A learner with difficult words sees one every other day.
_WITH_HARD_WORD = ("hard_word", "quiz", "hard_word", "word")
_WITHOUT_HARD_WORD = ("quiz", "word")


def card_kind(day: date, has_hard_word: bool) -> str:
    kinds = _WITH_HARD_WORD if has_hard_word else _WITHOUT_HARD_WORD
    return kinds[day.toordinal() % len(kinds)]


def quiz_options(word: dict, others: list[dict], day: date):
    """Four different meanings, or None when the content cannot provide them."""
    answer = word["vietnamese"]
    wrong = [
        meaning
        for meaning in dict.fromkeys(row["vietnamese"] for row in others)
        if meaning.casefold() != answer.casefold()
    ][:3]
    if len(wrong) < 3:
        return None
    options = [answer, *wrong]
    random.Random(f"{day}:{word['entry_id']}").shuffle(options)
    return options, options.index(answer)


class StudyToday:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def get(self, call: Call) -> Result:
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            state = await one(
                tx,
                """
                WITH day AS (SELECT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS today)
                SELECT day.today, p.hsk_target AS level, EXISTS (
                    SELECT 1 FROM app.vocabulary_path_progress g
                    WHERE g.owner_id=p.id AND g.score IS NOT NULL AND g.draft IS NULL
                      AND (g.updated_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date=day.today
                ) AS lesson_done
                FROM day JOIN app.profiles p ON p.id=%s
                """,
                (owner,),
            )
            day = state["today"]
            hard = await self._hard_word(tx, owner, day)
            kind = card_kind(day, hard is not None)
            card = (
                {"kind": kind, **hard}
                if hard and kind == "hard_word"
                else await self._new_word(tx, owner, day, state["level"], kind)
            )
        return Result(
            200,
            {
                "day": day.isoformat(),
                "lesson_done": state["lesson_done"],
                "card": card,
            },
        )

    async def _hard_word(self, tx, owner, day):
        rows = await many(
            tx,
            """
            SELECT i.id::text AS item_id, i.entry_id::text AS entry_id,
                   coalesce(v.hanzi, p.hanzi) AS hanzi,
                   coalesce(r.pinyin_display, p.pinyin) AS pinyin,
                   coalesce(r.vietnamese, p.vietnamese) AS vietnamese,
                   m.misses
            FROM app.learning_items i
            JOIN app.review_schedules s ON s.item_id=i.id AND s.owner_id=i.owner_id
            JOIN (SELECT item_id, count(*) AS misses FROM app.review_events
                  WHERE owner_id=%(owner)s AND quality=0 GROUP BY item_id) m ON m.item_id=i.id
            LEFT JOIN app.vocabulary v ON v.id=i.entry_id
            LEFT JOIN app.vocabulary_revisions r ON r.id=i.vocabulary_revision_id
            LEFT JOIN app.personal_entries p ON p.id=i.personal_entry_id AND p.owner_id=i.owner_id
            WHERE i.owner_id=%(owner)s AND i.status='active' AND s.archived_at IS NULL
              AND (s.last_quality=0 OR (m.misses>=2 AND s.repetitions<3))
              AND coalesce(r.vietnamese, p.vietnamese) IS NOT NULL
            ORDER BY m.misses DESC, i.id LIMIT 5
            """,
            {"owner": owner},
        )
        return rows[day.toordinal() % len(rows)] if rows else None

    async def _new_word(self, tx, owner, day, level, kind):
        # The order depends only on the day, so saving the word does not swap it.
        rows = await many(
            tx,
            """
            SELECT v.id::text AS entry_id, v.hanzi, r.pinyin_display AS pinyin,
                   r.vietnamese, r.hsk_level, r.examples->0 AS example,
                   EXISTS (SELECT 1 FROM app.learning_items i WHERE i.owner_id=%(owner)s
                           AND i.entry_id=v.id AND i.status='active') AS saved
            FROM app.vocabulary v
            JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id AND r.status='published'
            WHERE v.archived_at IS NULL AND r.hsk_level IS NOT NULL
            ORDER BY abs(r.hsk_level-%(level)s), md5(v.id::text || %(day)s::text) LIMIT 30
            """,
            {"owner": owner, "day": day.isoformat(), "level": level},
        )
        if not rows:
            return None
        word = rows[0]
        shared = {k: word[k] for k in ("entry_id", "hanzi", "pinyin", "vietnamese", "saved")}
        quiz = quiz_options(word, rows[1:], day) if kind == "quiz" else None
        if quiz:
            return {"kind": "quiz", **shared, "options": quiz[0], "correct": quiz[1]}
        example = word["example"] or {}
        return {
            "kind": "word",
            **shared,
            "hsk_level": word["hsk_level"],
            "example": {
                "hanzi": example["hanzi"],
                "vietnamese": example["vietnamese"],
            }
            if example.get("hanzi") and example.get("vietnamese")
            else None,
        }
