"""Build the reference meanings shown beside handwriting suggestions.

Usage: python tools/build_char_meanings.py CVDICT.u8 class_map.json

The meanings come from CVDICT (https://github.com/ph0ngp/CVDICT) by Phong Phan,
based on CC-CEDICT, licensed CC BY-SA 4.0. The output keeps that license.
"""

import json
import re
import sys
from pathlib import Path

from pypinyin import Style, lazy_pinyin

FIXES = Path(__file__).with_name("char_meaning_fixes.txt")
OUTPUT = Path(__file__).parents[1] / "app/features/writing/char_meanings.json"
ENTRY = re.compile(r"^\S+ (\S) \[([^\]]+)\] /(.+)/$")
MAX_SENSES, MAX_LENGTH = 3, 48
# Senses that explain spelling, names or counting words rather than the meaning.
SKIPPED = re.compile(
    r"biến thể|dạng cũ|viết tắt|LT:|họ \[|^họ |xem |cũng (được )?(viết|đọc|phát âm)"
    r"|dùng trong|Đài Loan|đối lập|^\d+$|^tên một loại|^gì\?$|được sử dụng trong|bộ thủ|Khang Hy|lượng từ|phiên âm"
    r"|la bàn|tương đương|(?-i:^[A-Z][a-z]+ [a-z]+$)|khẩu ngữ|mại dâm|khiêu dâm|cắm sừng|\bgay\b|[{}☰]|-$|\bpico",
    re.IGNORECASE,
)


def clean(sense: str) -> str:
    sense = re.sub(r"\S*\[[^\]]*\]", "", sense)
    sense = re.sub(r"\([^)]*\)", "", sense)
    sense = re.sub(r"\s+", " ", sense).replace(" ,", ",")
    return sense.strip(" ;,.~:")


def meaning(senses: list[str]) -> str:
    kept: list[str] = []
    for sense in senses:
        if SKIPPED.search(sense):
            continue
        # A sense may hold several synonyms; the first says enough.
        text = clean(sense).split(";")[0].strip()
        if not text or text.lower() in (item.lower() for item in kept):
            continue
        if len("; ".join([*kept, text])) > MAX_LENGTH:
            continue
        kept.append(text)
        if len(kept) == MAX_SENSES:
            break
    return "; ".join(kept)


def main(dictionary: str, class_map: str) -> None:
    readings: dict[str, dict[str, list[str]]] = {}
    for line in Path(dictionary).read_text(encoding="utf-8").splitlines():
        if match := ENTRY.match(line):
            hanzi, reading, senses = match.groups()
            # A capital letter marks a surname or a place.
            if reading == reading.lower():
                readings.setdefault(hanzi, {}).setdefault(
                    reading.replace("u:", "v"), []
                ).extend(senses.split("/"))
    classes = json.loads(Path(class_map).read_text(encoding="utf-8"))["classes"]
    meanings = {}
    for hanzi in sorted({item["character"] for item in classes}):
        found = readings.get(hanzi, {})
        # The API shows this reading, so its senses come first.
        shown = lazy_pinyin(hanzi, style=Style.TONE3, neutral_tone_with_five=True)[0]
        for reading in sorted(found, key=lambda value: value != shown):
            if text := meaning(found[reading]):
                meanings[hanzi] = text
                break
    for line in FIXES.read_text(encoding="utf-8").splitlines():
        if line and not line.startswith("#"):
            hanzi, text = line.split("=", 1)
            meanings[hanzi] = text
    OUTPUT.write_text(
        json.dumps(
            {
                "source": "CVDICT (https://github.com/ph0ngp/CVDICT) - Phong Phan",
                "license": "CC BY-SA 4.0",
                "changes": "Single characters only; senses shortened, some corrected.",
                "meanings": meanings,
            },
            ensure_ascii=False,
            indent=0,
        )
        + "\n",
        encoding="utf-8",
        newline="\n",
    )
    print(f"{len(meanings)}/{len(classes)}")


if __name__ == "__main__":
    main(*sys.argv[1:])
