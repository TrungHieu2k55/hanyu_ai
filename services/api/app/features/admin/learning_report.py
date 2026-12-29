"""Learning results across all learners, as totals an admin may see."""

from app.core.ports import Call, Result
from app.infrastructure.postgres import one

# Below these sizes a percentage says more about one person than about the app.
MIN_LEARNERS = 5
MIN_RECALL_LEARNERS = 3
MIN_REVIEWS = 20


def percent(part: int, total: int) -> int:
    return (200 * part + total) // (2 * total)


def recall_percent(reviews: int, remembered: int, learners: int) -> int | None:
    enough = reviews >= MIN_REVIEWS and learners >= MIN_RECALL_LEARNERS
    return percent(remembered, reviews) if enough else None


def build_report(raw: dict) -> dict:
    back, recall, exams = raw["returning"], raw["recall"], raw["exams"]

    def returning(name: str) -> dict:
        eligible = back[f"{name}_eligible"]
        enough = eligible >= MIN_LEARNERS
        return {
            "eligible": eligible,
            "percent": percent(back[f"{name}_back"], eligible) if enough else None,
        }

    comparable = exams["compared"] >= MIN_LEARNERS
    return {
        "from": raw["from"],
        "to": raw["to"],
        "learners": raw["learners"],
        "daily": raw["daily"],
        "returning": {"week": returning("week"), "month": returning("month")},
        "recall": {
            "reviews": recall["reviews"],
            "percent": recall_percent(
                recall["reviews"], recall["remembered"], recall["learners"]
            ),
            "previous_percent": recall_percent(
                recall["previous_reviews"],
                recall["previous_remembered"],
                recall["previous_learners"],
            ),
            "steps": [
                {
                    "label": step["label"],
                    "reviews": step["reviews"],
                    "percent": recall_percent(
                        step["reviews"], step["remembered"], step["learners"]
                    ),
                }
                for step in raw["recall_steps"]
            ],
        },
        "exams": {
            "takers": exams["takers"],
            "compared": exams["compared"],
            **{
                key: exams[key] if comparable else None
                for key in ("improved", "first_average", "latest_average")
            },
        },
        **{
            key: [
                {**row, "percent": percent(row["wrong"], row["total"])}
                for row in raw[key]
            ]
            for key in ("words", "questions")
        },
    }


class LearningReport:
    def __init__(self, db, accounts):
        self.db, self.accounts = db, accounts

    async def get(self, call: Call) -> Result:
        async with self.db.transaction(call.identity) as tx:
            await self.accounts.require_access(tx, call.identity, admin=True)
            ready = await one(
                tx,
                "SELECT to_regprocedure('app_private.learning_effectiveness(integer)') IS NOT NULL AS ready",
            )
            # The page explains what to install when the SQL file has not run yet.
            if not ready["ready"]:
                return Result(200, {"ready": False, "report": None})
            row = await one(
                tx,
                "SELECT app_private.learning_effectiveness(%s) AS report",
                (call.query["days"],),
            )
        return Result(200, {"ready": True, "report": build_report(row["report"])})
