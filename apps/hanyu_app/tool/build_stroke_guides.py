'''Build the offline stroke library from the official hanzi-writer-data 2.0.1 archive.

Use npm pack hanzi-writer-data@2.0.1 --ignore-scripts, then pass the tgz path.
Only the medians are needed. Keep the license and a transformation notice.
'''
import hashlib
import json
import sys
from pathlib import Path
import tarfile

DIGEST = "72baf3d82b114e60d6e40ea05f24d2262a05cd39d544e2f322ba2fceb7beff15"
SOURCE = "https://github.com/chanind/hanzi-writer-data"
VERSION = "2.0.1"
OUTPUT = Path(__file__).resolve().parents[1] / "assets" / "stroke_guides"
NOTICE = (
    "Hanyu AI · 2026-12-25 · Hanzi Writer Data 2.0.1 / Make Me a Hanzi. "
    "Modified by extracting median polylines, indexing by stroke count and grouping "
    "by Unicode block. Copyright (C) 1999 Arphic Technology Co., Ltd. "
    "No warranty. Free redistribution under the Arphic Public License. See ARPHICPL.TXT."
)


def export(source: Path) -> None:
    if hashlib.sha256(source.read_bytes()).hexdigest() != DIGEST:
        raise ValueError("Unexpected hanzi-writer-data archive")
    by_page = {}
    counts = {}
    with tarfile.open(source, "r:gz", encoding="utf-8") as bundle:
        license_text = bundle.extractfile("package/ARPHICPL.TXT").read()
        for member in bundle:
            name = Path(member.name)
            if not member.isfile() or name.suffix != ".json" or len(name.stem) != 1:
                continue
            data = json.load(bundle.extractfile(member))
            ch = name.stem
            lines = data["medians"]
            if not 0 < len(lines) == len(data["strokes"]) <= 100:
                raise ValueError(f"Stroke count invalid for {ch}")
            for line in lines:
                if len(line) < 2 or any(
                    len(point) != 2 or not all(isinstance(v, (int, float)) and lo <= v <= hi
                        for v, lo, hi in zip(point, (0, -124), (1024, 900)))
                    for point in line
                ):
                    raise ValueError(f"Invalid points for {ch}")
            code = f"{ord(ch) >> 9:x}"
            by_page.setdefault(code, {})[ch] = lines
            counts[ch] = len(lines)
    if len(counts) != 9574:
        raise ValueError("Incomplete catalog")
    OUTPUT.mkdir(exist_ok=True)
    (OUTPUT / "ARPHICPL.TXT").write_bytes(license_text)
    for code, words in {"index": counts, **by_page}.items():
        data = {"notice": NOTICE, "source": SOURCE, "version": VERSION, "items": dict(sorted(words.items()))}
        (OUTPUT / f"{code}.json").write_text(
            json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8"
        )
    print(f"{len(counts)} characters, {len(by_page)} pages")


if __name__ == "__main__":
    export(Path(sys.argv[1]))
