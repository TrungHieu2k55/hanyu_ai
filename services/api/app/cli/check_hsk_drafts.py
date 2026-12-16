"""Validate draft sources and prepare a local editor queue. Never publishes."""
import argparse
import csv
from collections import Counter
from pathlib import Path

SEED = Path(__file__).resolve().parents[4] / "supabase" / "seed"
QUOTAS = {"1": 200, "2": 60, "3": 40}


def read_csv(path):
    with path.open(encoding="utf-8-sig", newline="") as stream:
        return list(csv.DictReader(stream))


def validate(reference, drafts):
    by_id = {row["source_external_id"]: row for row in reference}
    if len(by_id) != len(reference):
        raise ValueError("Duplicate reference ID")
    counts = Counter(row["hsk_level"] for row in reference)
    if counts != dict(zip("123456", (500, 772, 973, 1000, 1071, 1140))):
        raise ValueError("Unexpected HSK level counts")
    for row in reference:
        if not row["source_external_id"].startswith(f"L{row['hsk_level']}-"):
            raise ValueError("Reference ID and level disagree")
        if row["review_status"] != "draft" or not row["vietnamese_draft"].strip():
            raise ValueError(f"Incomplete draft {row['source_external_id']}")
    seen = set()
    keys = set()
    errors = []
    for row in drafts:
        key = row["source_external_id"]
        source = by_id.get(key)
        identity = (row["hanzi"], row["reading_key"], row["sense_id"])
        if key in seen or identity in keys:
            errors.append(f"{key}: duplicate")
        seen.add(key)
        keys.add(identity)
        if not source or row["hsk_level"] != source["hsk_level"]:
            errors.append(f"{key}: unknown source or wrong level")
        elif row["hanzi"] not in source["hanzi_source"].split("|"):
            errors.append(f"{key}: hanzi mismatch")
        if not all(row[field].strip() for field in ("pinyin_display", "vietnamese", "reading_key")):
            errors.append(f"{key}: incomplete word")
    return errors


def review_queue(drafts):
    # Prefer short words within each level, then stable source order.
    for level, target in QUOTAS.items():
        group = sorted((row for row in drafts if row["hsk_level"] == level),
                       key=lambda row: (len(row["hanzi"]), row["source_external_id"]))
        if len(group) < target:
            raise ValueError(f"Too few HSK {level} items")
        for row in group[:target]:
            yield {**row, "example_hanzi": row.get("example_hanzi", ""),
                   "example_vietnamese": row.get("example_vietnamese", ""),
                   "review_status": "draft", "review_notes": ""}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--queue", type=Path, help="New CSV file for manual review")
    args = parser.parse_args()
    reference = read_csv(SEED / "hsk-2021-reference-draft.csv")
    drafts = [row for group in ("core", "upper")
              for row in read_csv(SEED / f"hsk-2021-{group}-vi-draft.csv")]
    errors = validate(reference, drafts)
    if errors:
        raise SystemExit(chr(10).join(errors))
    missing = Counter(row["hsk_level"] for row in reference if not row["vietnamese_draft"].strip())
    print("Reference:", len(reference), "Missing meanings:", sum(missing.values()), dict(missing))
    queue = list(review_queue(drafts))
    print("Admin drafts:", len(drafts), "Queue:", len(queue), "Missing bilingual examples:",
          sum(not (row["example_hanzi"].strip() and row["example_vietnamese"].strip()) for row in queue))
    if args.queue:
        with args.queue.open("x", newline="", encoding="utf-8-sig") as output:
            writer = csv.DictWriter(output, fieldnames=queue[0].keys())
            writer.writeheader()
            writer.writerows(queue)


if __name__ == "__main__":
    main()
