"""Add the PaHCC printed domain to an existing CASIA training dataset."""

import csv
import hashlib
import io
import json
import re
from collections import Counter
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image

from .data import PAHCC_D0_SOURCE, PAHCC_RESEARCH_STATUS, REQUIRED_COLUMNS, digest, load_classes
from .preprocess import preprocess_uint8

SOURCE_URL = "https://nlpr.ia.ac.cn/databases/PaHCC/index.html"
FORMAT_VERSION = "normalize-border-v1"


def _normalized_png(raw: bytes) -> bytes:
    with Image.open(io.BytesIO(raw)) as image:
        if image.format != "PNG" or image.size != (64, 64) or image.mode != "L":
            raise ValueError("Expected a 64x64 grayscale PNG from PaHCC d0")
        pixels = np.asarray(image)
        border = np.concatenate((pixels[0], pixels[-1], pixels[:, 0], pixels[:, -1]))
        background = float(np.median(border))
        if background < 128:
            background = float(np.percentile(border, 90))
        if background < 128:
            raise ValueError("Unexpected PaHCC d0 background polarity")
        scaled = np.minimum(np.rint(pixels.astype(np.float32) * (255 / background)), 255)
        normalized = Image.fromarray(scaled.astype(np.uint8))
        preprocess_uint8(normalized)  # Reject unusable images before committing the manifest.
        result = io.BytesIO()
        normalized.save(result, format="PNG")
        return result.getvalue()


def prepare_mixed_dataset(casia: Path, printed: Path, *, evidence_ref: str = "",
                          permission_ref: str = "", kaggle_processing_allowed: bool = False,
                          platform: str = "kaggle") -> tuple[Path, dict]:
    """Append PaHCC d0 to CASIA train. Older notebooks can still pass their PaHCC options.

    The old options are retained for notebook compatibility. The source register always
    records the official PaHCC link and marks permission as unverified.
    """
    if platform not in {"local", "kaggle"}:
        raise ValueError("Unknown processing platform")

    casia = casia.resolve(strict=True)
    printed = printed.resolve(strict=True)
    manifest, class_map, sources_path = (
        casia / name for name in ("manifest.csv", "class_map.json", "sources.json")
    )
    sources = json.loads(sources_path.read_text(encoding="utf-8-sig"))
    if PAHCC_D0_SOURCE in sources["sources"]:
        raise ValueError("Expected an original CASIA source register")
    sources["sources"][PAHCC_D0_SOURCE] = {
        "evidence_ref": SOURCE_URL,
        "usage_status": PAHCC_RESEARCH_STATUS,
        "research_training_allowed": None,
        "kaggle_processing_allowed": None,
        "commercial_model_deployment_allowed": False,
        "domain": "printed-standard-fonts",
    }
    indices = {hanzi: index for index, hanzi in enumerate(load_classes(class_map))}
    candidates = []
    missing = set()
    for path in sorted(printed.glob("*/*.png")):
        if not path.resolve(strict=True).is_relative_to(printed):
            raise ValueError(f"PaHCC image points outside the data directory: {path.name}")
        label = path.parent.name
        if not re.fullmatch(r"[0-9a-fA-F]{4}", label):
            raise ValueError(f"Expected a two-byte GB2312 class directory: {label}")
        character = bytes.fromhex(label).decode("gb2312")
        if character not in indices:
            missing.add(character)
        candidates.append((path, character, digest(path)))
    if not candidates:
        raise ValueError("No images found. Pass the PaHCC d0 directory containing GB2312 class folders.")
    if missing:
        raise ValueError(f"{len(missing)} PaHCC labels absent from the CASIA class map: {''.join(sorted(missing))[:24]}")

    fingerprint = {
        "version": FORMAT_VERSION, "casia_manifest": digest(manifest),
        "casia_class_map": digest(class_map), "sources": sources,
        "printed_files": [(path.relative_to(printed).as_posix(), checksum) for path, _, checksum in candidates],
    }
    key = hashlib.sha256(json.dumps(fingerprint, ensure_ascii=False, sort_keys=True).encode()).hexdigest()
    parent = casia / "mixed-d0-v1"
    output = parent / key[:24]
    receipt = output / "mix.json"
    if receipt.is_file():
        report = json.loads(receipt.read_text(encoding="utf-8"))
        if report["fingerprint"] != key:
            raise ValueError("Mixed dataset fingerprint mismatch")
        return output, {**report, "reused": True}

    parent.mkdir(exist_ok=True)
    counts = Counter()
    with TemporaryDirectory(prefix=".build-", dir=parent) as temporary:
        staged = Path(temporary) / "snapshot"
        staged.mkdir()
        normalized_paths = staged / "printed"
        normalized_paths.mkdir()
        with manifest.open(encoding="utf-8-sig", newline="") as original, \
                (staged / "manifest.csv").open("w", encoding="utf-8", newline="") as target:
            reader = csv.DictReader(original)
            if not REQUIRED_COLUMNS.issubset(reader.fieldnames or []):
                raise ValueError("CASIA manifest is missing required columns")
            writer = csv.DictWriter(target, fieldnames=reader.fieldnames)
            writer.writeheader()
            for row in reader:
                row["relative_path"] = "images/" + row["relative_path"]
                writer.writerow(row)
                counts[f"casia_{row['split']}"] += 1
            for path, character, checksum in candidates:
                raw = path.read_bytes()
                if hashlib.sha256(raw).hexdigest() != checksum:
                    raise ValueError(f"PaHCC image changed while importing: {path.name}")
                try:
                    payload = _normalized_png(raw)
                except ValueError as error:
                    raise ValueError(f"PaHCC {path.parent.name}/{path.name}: {error}") from error
                code = path.parent.name.lower()
                name = f"{code}-{path.name}"
                (normalized_paths / name).write_bytes(payload)
                writer.writerow({
                    "sample_id": f"pahcc-d0-{name}", "source_id": PAHCC_D0_SOURCE,
                    "relative_path": (output.relative_to(casia) / "printed" / name).as_posix(),
                    "sha256": hashlib.sha256(payload).hexdigest(),
                    # The printed domain has no writer IDs and is used only for training.
                    "writer_namespace": PAHCC_D0_SOURCE, "writer_id": "printed-domain",
                    "class_index": indices[character], "character": character,
                    "quality_status": "accepted", "split": "train", "permission_ref": PAHCC_RESEARCH_STATUS,
                })
                counts["pahcc_d0_train"] += 1
        (staged / "sources.json").write_text(json.dumps(sources, ensure_ascii=False, indent=2), encoding="utf-8")
        report = {"fingerprint": key, **counts, "pahcc_classes": len({c for _, c, _ in candidates})}
        (staged / "mix.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        staged.rename(output)
    return output, {**report, "reused": False}
