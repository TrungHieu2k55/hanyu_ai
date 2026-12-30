from datetime import UTC, timedelta
from decimal import ROUND_HALF_UP, Decimal


# Match the maximum restorable interval in the offline review store.
_MAX_DAYS = 1_000_000


def rating_interval(row: dict, quality: int) -> int:
    """Days until the next review: hard comes back sooner than good, easy later."""
    interval = row["interval_days"]
    if quality == 0:
        return 1
    if row["repetitions"] == 0:
        return {3: 1, 4: 2, 5: 4}[quality]
    if row["repetitions"] == 1:
        return max(interval, {3: 3, 4: 6, 5: 9}[quality])

    def grown(factor) -> int:
        return int((interval * factor).quantize(Decimal(1), rounding=ROUND_HALF_UP))

    hard = max(interval + 1, grown(Decimal("1.2")))
    good = max(hard + 1, grown(row["ease_factor"]))
    easy = max(good + 1, grown(row["ease_factor"] * Decimal("1.3")))
    return min(_MAX_DAYS, {3: hard, 4: good, 5: easy}[quality])


def next_schedule(row: dict, quality: int, accepted_at) -> dict:
    ease = row["ease_factor"]
    repetitions = 0 if quality == 0 else row["repetitions"] + 1
    interval = rating_interval(row, quality)
    difference = 5 - quality
    updated_ease = max(
        Decimal("1.3"),
        ease
        + Decimal("0.1")
        - difference * (Decimal("0.08") + difference * Decimal("0.02")),
    )
    return {
        "ease_factor": updated_ease,
        "interval_days": interval,
        "repetitions": repetitions,
        "due_at": accepted_at.astimezone(UTC) + timedelta(days=interval),
        "last_quality": quality,
        "version": row["version"] + 1,
        "algorithm_version": row["algorithm_version"],
    }


def schedule_dto(row: dict) -> dict:
    return {
        "ease_factor": float(row["ease_factor"]),
        "interval_days": row["interval_days"],
        "repetitions": row["repetitions"],
        "due_at": row["due_at"].isoformat(),
        "last_quality": row["last_quality"],
        "version": row["version"],
        "algorithm_version": row["algorithm_version"],
    }
