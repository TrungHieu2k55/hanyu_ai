"""Vocabulary-character coverage, without claiming draft vocabulary is official HSK."""

import csv
from pathlib import Path

from .data import is_hanzi


def coverage_report(vocabulary: Path, classes: list[str]) -> dict:
    with vocabulary.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    if not rows or "hanzi" not in rows[0]:
        raise ValueError("Vocabulary needs non-empty CSV with hanzi column")
    target = {char for row in rows for char in row["hanzi"] if is_hanzi(char)}
    available = set(classes)
    covered = target & available
    return {
        "vocabulary_rows": len(rows), "target_unique_hanzi": len(target),
        "model_classes": len(available), "covered": len(covered),
        "missing": sorted(target - available), "extra": sorted(available - target),
        "character_coverage": len(covered) / len(target) if target else None,
        "all_vocabulary_rows_reviewed": all(row.get("review_status") == "approved" for row in rows),
        "warning": "Coverage only of supplied CSV, not proof of HSK 3.0 coverage or recognition accuracy",
    }
