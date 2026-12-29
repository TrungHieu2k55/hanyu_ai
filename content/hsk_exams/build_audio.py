"""Read the listening questions aloud into cau-1.mp3 … cau-10.mp3 per level.

Usage: python build_audio.py MODEL_DIR LEVEL[:QUESTION]...
Needs: pip install sherpa-onnx soundfile numpy
MODEL_DIR is kokoro-int8-multi-lang-v1_1 from the sherpa-onnx releases. The
Kokoro-82M-v1.1-zh voices are synthetic and licensed Apache 2.0.
"""

import re
import sys
from pathlib import Path

import numpy as np
import sherpa_onnx
import soundfile

from questions import SOURCE, load

OUTPUT = SOURCE.with_name("de_thi")
# Different people for the woman, the man and the examiner.
VOICES = {"F": 5, "M": 60, "Q": 20}
SPEED = {1: 0.8, 2: 0.82, 3: 0.88, 4: 0.94, 5: 1.0, 6: 1.0}
PAUSE, BEFORE_QUESTION = 0.6, 1.2


def main(model: str, wanted: list[str]) -> None:
    root = Path(model)
    files = {
        "model": "model.int8.onnx",
        "voices": "voices.bin",
        "tokens": "tokens.txt",
        "data_dir": "espeak-ng-data",
    }
    config = sherpa_onnx.OfflineTtsConfig(
        model=sherpa_onnx.OfflineTtsModelConfig(
            kokoro=sherpa_onnx.OfflineTtsKokoroModelConfig(
                **{key: str(root / name) for key, name in files.items()},
                lexicon=f"{root / 'lexicon-us-en.txt'},{root / 'lexicon-zh.txt'}",
            ),
            num_threads=3,
        ),
        rule_fsts=",".join(str(root / f"{n}-zh.fst") for n in ("date", "number", "phone")),
        max_num_sentences=1,
    )
    tts = sherpa_onnx.OfflineTts(config)
    for item in wanted:
        level, _, only = item.partition(":")
        level = int(level)
        folder = OUTPUT / f"hsk{level}"
        folder.mkdir(parents=True, exist_ok=True)
        for question in load(level)[:10]:
            if only and question["position"] != int(only):
                continue
            parts = []
            for speaker, line in question["speech"]:
                gap = BEFORE_QUESTION if speaker == "Q" else PAUSE
                text = f"问：{line}" if speaker == "Q" else line
                spoken = tts.generate(
                    re.sub("[“”]", "", text), sid=VOICES[speaker], speed=SPEED[level]
                )
                rate = spoken.sample_rate
                samples = np.asarray(spoken.samples, dtype=np.float32)
                loudness = np.sqrt(np.mean(samples**2))
                samples = np.clip(samples * (0.08 / loudness), -0.98, 0.98)
                parts += [np.zeros(int(rate * gap), np.float32), samples]
            parts.append(np.zeros(int(rate * 0.5), np.float32))
            soundfile.write(
                folder / f"cau-{question['position']}.mp3", np.concatenate(parts), rate
            )
        print(f"HSK {item}: xong", flush=True)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2:])
