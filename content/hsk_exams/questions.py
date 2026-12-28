"""Read the HSK practice papers kept in source/hsk*.txt.

Each question starts with its number and L (listening) or R (reading), then:
F:/M: a line spoken by a woman/man, Q: the question read at the end,
P: text shown on screen, = the right option, - a wrong one, ! the explanation.
"""

import re
from pathlib import Path

SOURCE = Path(__file__).with_name("source")
HEADER = re.compile(r"^(\d+) ([LR])$")


def load(level: int) -> list[dict]:
    questions: list[dict] = []
    for line in (SOURCE / f"hsk{level}.txt").read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        if match := HEADER.match(line):
            questions.append(
                {
                    "position": int(match[1]),
                    "listening": match[2] == "L",
                    "speech": [],
                    "shown": [],
                    "options": [],
                }
            )
            continue
        question, mark, text = questions[-1], line[0], line[2:].strip()
        if mark in "FMQ":
            question["speech"].append((mark, text))
        elif mark == "P":
            question["shown"].append(text)
        elif mark == "=":
            question["options"].insert(0, text)
        elif mark == "-":
            question["options"].append(text)
        elif mark == "!":
            question["explanation"] = text
        elif question["shown"]:
            # A long passage may run over several lines.
            question["shown"][-1] += "\n" + line
        else:
            raise ValueError(f"HSK {level}: {line}")
    check(level, questions)
    for question in questions:
        # Spread the right answers evenly over A, B, C and D.
        right = (question["position"] * 7 + level * 3 + question["position"] // 4) % 4
        options = question["options"]
        options.insert(right, options.pop(0))
        question["correct"] = right
    return questions


def check(level: int, questions: list[dict]) -> None:
    assert [q["position"] for q in questions] == list(range(1, 21)), level
    for question in questions:
        where = f"HSK {level} câu {question['position']}"
        assert question["listening"] == (question["position"] <= 10), where
        assert len(question["options"]) == len(set(question["options"])) == 4, where
        assert question["explanation"], where
        if question["listening"]:
            assert question["speech"][-1][0] == "Q", where
        else:
            assert question["shown"], where
