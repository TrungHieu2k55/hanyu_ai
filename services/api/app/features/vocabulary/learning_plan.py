"""Placement and daily vocabulary planning from approved content and review events."""

import hashlib
import json
import random
from collections import defaultdict

from app.core.errors import ApiError, invalid_input, unavailable
from app.core.ports import Call, Result
from app.infrastructure.postgres import many, one


def placement_questions(rows):
    groups = defaultdict(list)
    for row in rows:
        groups[row["hsk_level"]].append(row)
    questions = []
    for level, words in sorted(groups.items()):
        distinct = list(dict.fromkeys(w["vietnamese"] for w in words))
        if len(distinct) < 4:
            continue
        rng = random.Random(f"hanyu-placement-{level}")
        candidates = list(words)
        rng.shuffle(candidates)
        seen = set()
        for word in candidates:
            answer = word["vietnamese"]
            if answer in seen:
                continue
            seen.add(answer)
            options = [answer, *rng.sample([v for v in distinct if v != answer], 3)]
            rng.shuffle(options)
            questions.append(
                {
                    "entry_id": word["entry_id"],
                    "level": level,
                    "hanzi": word["hanzi"],
                    "options": options,
                    "correct": options.index(answer),
                }
            )
            if len(seen) == 3:
                break
    return questions


def placement_version(questions):
    return hashlib.sha256(
        json.dumps(questions, ensure_ascii=False, sort_keys=True).encode()
    ).hexdigest()


class LearningPlan:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts
        self._preferences_ready = False

    async def _questions(self, tx):
        rows = await many(
            tx,
            """WITH candidates AS (
            SELECT v.id::text AS entry_id,v.hanzi,r.vietnamese,r.hsk_level,
            row_number() OVER(PARTITION BY r.hsk_level ORDER BY v.hanzi,v.id) AS slot
            FROM app.vocabulary v JOIN app.vocabulary_revisions r ON r.id=v.published_revision_id
            WHERE v.archived_at IS NULL AND r.status='published' AND r.hsk_level BETWEEN 1 AND 6)
            SELECT entry_id,hanzi,vietnamese,hsk_level FROM candidates WHERE slot<=30
            ORDER BY hsk_level,slot""",
        )
        return placement_questions(rows)

    async def placement(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            questions = await self._questions(tx)
        if not questions:
            raise unavailable(
                "CONTENT_UNAVAILABLE", "Chưa đủ từ đã công bố để khảo sát."
            )
        return Result(
            200,
            {
                "version": placement_version(questions),
                "questions": [
                    {k: v for k, v in question.items() if k != "correct"}
                    for question in questions
                ],
            },
        )

    async def grade(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            questions = await self._questions(tx)
        if placement_version(questions) != call.body["version"]:
            raise ApiError(
                409, "STALE_VERSION", "Bộ câu hỏi đã thay đổi. Hãy bắt đầu lại."
            )
        answers = call.body["answers"]
        if len(answers) != len(questions) or not questions:
            raise invalid_input()
        levels = defaultdict(lambda: [0, 0])
        for question, answer in zip(questions, answers):
            level = levels[question["level"]]
            level[0] += answer == question["correct"]
            level[1] += 1
        recommended = min(levels)
        for level, (correct, total) in sorted(levels.items()):
            if correct >= 2:
                recommended = level
        return Result(
            200,
            {
                "recommended_level": recommended,
                "levels": [
                    {"level": level, "correct": correct, "total": total}
                    for level, (correct, total) in sorted(levels.items())
                ],
            },
        )

    async def goals(self, call: Call) -> Result:
        owner = call.identity.user_id
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            # Once the optional table exists it stays, so only its absence is re-read.
            if not self._preferences_ready:
                row = await one(
                    tx,
                    "SELECT to_regclass('app.vocabulary_learning_preferences') IS NOT NULL AS ready",
                )
                self._preferences_ready = row["ready"]
            ready = self._preferences_ready
            # Deployments without the optional preference table still return 10.
            # Use only static SQL fragments here. The owner remains a bound parameter.
            target = (
                "(SELECT daily_new_target FROM app.vocabulary_learning_preferences WHERE owner_id=%(owner)s)"
                if ready else "NULL::integer"
            )
            stats = await one(
                tx,
                f"""
                WITH day AS (SELECT (now() AT TIME ZONE 'Asia/Ho_Chi_Minh')::date AS today),
                words AS (
                    SELECT count(*) AS saved,
                           count(*) FILTER (
                               WHERE (created_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date = day.today
                           ) AS new_saved
                    FROM app.learning_items CROSS JOIN day
                    WHERE owner_id=%(owner)s AND status='active'
                ), schedules AS (
                    SELECT count(*) FILTER (WHERE r.due_at <= now()) AS due,
                           count(*) FILTER (WHERE r.last_quality >= 4 AND r.repetitions >= 2) AS strong,
                           count(*) FILTER (WHERE r.last_quality = 0) AS difficult
                    FROM app.review_schedules r JOIN app.learning_items i ON i.id=r.item_id
                    WHERE r.owner_id=%(owner)s AND i.status='active' AND r.archived_at IS NULL
                )
                SELECT coalesce({target}, 10) AS target, words.*, schedules.*,
                       (SELECT count(DISTINCT item_id) FROM app.review_events
                        WHERE owner_id=%(owner)s AND
                              (accepted_at AT TIME ZONE 'Asia/Ho_Chi_Minh')::date=day.today) AS reviewed
                FROM day CROSS JOIN words CROSS JOIN schedules
                """,
                {"owner": owner},
            )
        return Result(
            200,
            {
                **stats,
                "target_editable": ready,
            },
        )

    async def set_goal(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity)
            ready = await one(
                tx,
                "SELECT to_regclass('app.vocabulary_learning_preferences') IS NOT NULL AS ready",
            )
            if not ready["ready"]:
                raise unavailable(
                    "CONTENT_UNAVAILABLE", "Chưa bật lưu mục tiêu trên máy chủ."
                )
            await tx.execute(
                """INSERT INTO app.vocabulary_learning_preferences(owner_id,daily_new_target)
                VALUES (%s,%s) ON CONFLICT(owner_id) DO UPDATE SET daily_new_target=EXCLUDED.daily_new_target""",
                (call.identity.user_id, call.body["target"]),
            )
        return await self.goals(call)
