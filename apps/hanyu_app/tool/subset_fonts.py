"""Make the bundled fonts smaller, because the web app loads them before its first frame.

Noto Sans SC keeps every GB2312 character, every other Chinese character found in the
project's own content, and weights 400-900. Inter keeps Latin, Vietnamese, pinyin and
symbols. A rarer character still shows: Flutter falls back to a system or web font.

Needs `pip install fonttools`. Always start from the full fonts, which stay in Git:

    git show 0cf0a31:apps/hanyu_app/assets/fonts/NotoSansSC.ttf > full/NotoSansSC.ttf
    python tool/subset_fonts.py full
"""

import subprocess
import sys
from pathlib import Path

from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

APP = Path(__file__).resolve().parents[1]
FONTS = APP / "assets/fonts"
TEXT = {".dart", ".json", ".sql", ".py", ".md", ".csv", ".yaml", ".txt"}
# Stroke guides cover thousands of characters that no lesson uses.
SKIPPED = "assets/stroke_guides/"
LATIN = {
    *range(0x20, 0x250), *range(0x2B0, 0x370), *range(0x1E00, 0x1F00),
    *range(0x2000, 0x2C00), 0xFB01, 0xFB02, 0xFEFF, 0xFFFD,
}


def gb2312() -> set[int]:
    pairs = (bytes((a, b)) for a in range(0xA1, 0xF8) for b in range(0xA1, 0xFF))
    return {ord(text) for pair in pairs if (text := pair.decode("gb2312", "ignore"))}


def project_characters() -> set[int]:
    root = APP.parents[1]
    names = subprocess.run(
        ["git", "ls-files", "-z"], cwd=root, check=True, capture_output=True
    ).stdout.decode().split("\0")
    found: set[int] = set()
    for name in names:
        if Path(name).suffix in TEXT and SKIPPED not in name and (root / name).is_file():
            found.update(map(ord, (root / name).read_text("utf-8", "ignore")))
    return {code for code in found if code >= 0x2E80}


def shrink(source: Path, characters: set[int], *, weights=None) -> None:
    font = TTFont(source)
    options = Options()
    options.name_IDs = ["*"]
    options.notdef_outline = True
    if weights is None:
        options.layout_features += ["tnum"]
    subsetter = Subsetter(options)
    subsetter.populate(unicodes=characters)
    subsetter.subset(font)
    if weights is not None:
        font = instantiateVariableFont(font, {"wght": weights})
    target = FONTS / source.name
    font.save(target)
    print(f"{source.name}: {source.stat().st_size:,} -> {target.stat().st_size:,} bytes")


def main() -> None:
    full = Path(sys.argv[1]).resolve()
    if full == FONTS.resolve():
        raise SystemExit("Start from the full fonts, not from the bundled ones")
    shrink(full / "NotoSansSC.ttf", LATIN | gb2312() | project_characters(), weights=(400, 900))
    for weight in (400, 500, 600, 700, 800):
        shrink(full / f"Inter-{weight}.ttf", LATIN)


if __name__ == "__main__":
    main()
