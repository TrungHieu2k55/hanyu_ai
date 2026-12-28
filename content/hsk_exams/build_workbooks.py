"""Turn the papers into Excel files for the admin exam form.

Usage: python content/hsk_exams/build_workbooks.py
"""

import re
from pathlib import Path

from openpyxl import Workbook
from openpyxl.styles import Alignment, Font

from questions import load

OUTPUT = Path(__file__).with_name("de_thi")
TITLES = [
    ("Số câu", 9), ("Phần thi", 11), ("Câu hỏi", 60), ("Đáp án A", 28), ("Đáp án B", 28),
    ("Đáp án C", 28), ("Đáp án D", 28), ("Đáp án đúng", 14), ("Giải thích", 70),
]
LISTEN = "听录音，选择正确答案。"
SAME = "请选出与录音内容一致的一项。"
SPEAKER = {"F": "女", "M": "男", "Q": "问"}
HAN = re.compile("[\u4e00-\u9fff]+")
READINGS = {
    word: reading
    for line in Path(__file__).with_name("pinyin.txt").read_text(encoding="utf-8").splitlines()
    if line and not line.startswith("#")
    for word, reading in (item.split(" ", 1) for item in line.split("|"))
}
MARKS = str.maketrans("，。？！：（）\u3000", ",.?!:() ")


def words(text: str) -> str:
    """Split into the longest known words; an unknown one stops the build."""
    found = []
    while text:
        size = next((n for n in range(len(text), 0, -1) if text[:n] in READINGS), 0)
        if not size:
            raise ValueError(f"Thêm pinyin cho: {text}")
        found.append(READINGS[text[:size]])
        text = text[size:]
    return " ".join(found)


def with_pinyin(text: str) -> str:
    """HSK 1 and 2 print the reading with every line except the instruction."""
    if text.startswith(("选", "请选")):
        return text
    reading = HAN.sub(lambda m: f" {words(m[0])} ", text).translate(MARKS)
    reading = re.sub(r"\( +\)", "(____)", reading)
    reading = re.sub(r"\s+([,.?!:])", r"\1", re.sub(r"\s+", " ", reading)).strip()
    reading = re.sub(
        r"(^|[.?!] |★ )(\w)", lambda m: m[1] + m[2].upper(), reading
    ) if re.search("[。？！：]", text) else reading
    return f"{text}\n{reading}"


def prompt(level: int, question: dict) -> str:
    if question["listening"]:
        same = question["speech"][-1][1] == SAME
        return SAME if same else LISTEN
    return "\n".join(
        with_pinyin(line) if level <= 2 else line for line in question["shown"]
    )


def explanation(question: dict) -> str:
    text = question["explanation"]
    if not question["listening"]:
        return text
    script = "\n".join(f"{SPEAKER[who]}：{line}" for who, line in question["speech"])
    return f"{text}\n\nLời thoại:\n{script}"


def main() -> None:
    for level in range(1, 7):
        book = Workbook()
        sheet = book.active
        sheet.title = "Đề thi"
        sheet.append([title for title, _ in TITLES])
        for question in load(level):
            options = question["options"]
            sheet.append(
                [
                    question["position"],
                    "Nghe" if question["listening"] else "Đọc",
                    prompt(level, question),
                    *(with_pinyin(o) if level <= 2 else o for o in options),
                    "ABCD"[question["correct"]],
                    explanation(question),
                ]
            )
        for column, (_, width) in zip("ABCDEFGHI", TITLES):
            sheet.column_dimensions[column].width = width
        for row in sheet.iter_rows():
            for cell in row:
                cell.alignment = Alignment(wrap_text=True, vertical="top")
        for cell in sheet[1]:
            cell.font = Font(bold=True)
        sheet.freeze_panes = "A2"
        folder = OUTPUT / f"hsk{level}"
        folder.mkdir(parents=True, exist_ok=True)
        book.save(folder / f"de-hsk{level}.xlsx")


if __name__ == "__main__":
    main()
