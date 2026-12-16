"""Convert CASIA-style offline ``.gnt`` files into the Hanyu dataset contract."""

import csv
import hashlib
import json
import struct
from dataclasses import dataclass
from pathlib import Path
from typing import BinaryIO

from PIL import Image, ImageOps

from .data import REQUIRED_COLUMNS, digest, is_hanzi, load_classes


@dataclass(frozen=True)
class GntRecord:
    character: str
    width: int
    height: int
    pixels: bytes


def _decode_tag(tag: bytes) -> str:
    candidates = []
    for encoding in ("gb18030", "utf-16le", "utf-16be"):
        try:
            character = tag.decode(encoding)
        except UnicodeDecodeError:
            continue
        if len(character) == 1 and character.isprintable():
            candidates.append(character)
    if not candidates:
        raise ValueError(f"unsupported tag bytes {tag.hex()}")
    return next((character for character in candidates if is_hanzi(character)), candidates[0])


def read_gnt(path: Path):
    """Yield records from a GNT file and reject truncated or malformed input."""
    with path.open("rb") as stream:
        yield from read_gnt_stream(stream, str(path))


def read_gnt_stream(stream: BinaryIO, source: str):
    """Read GNT records from an already open binary stream."""
    record_number = 0
    while True:
        size_bytes = stream.read(4)
        if not size_bytes:
            return
        record_number += 1
        if len(size_bytes) != 4:
            raise ValueError(f"{source}: truncated size at record {record_number}")
        sample_size = struct.unpack("<I", size_bytes)[0]
        header = stream.read(6)
        if len(header) != 6:
            raise ValueError(f"{source}: truncated header at record {record_number}")
        tag, width, height = header[:2], *struct.unpack("<HH", header[2:])
        pixel_count = width * height
        if width < 1 or height < 1 or sample_size != 10 + pixel_count:
            raise ValueError(f"{source}: invalid dimensions/size at record {record_number}")
        pixels = stream.read(pixel_count)
        if len(pixels) != pixel_count:
            raise ValueError(f"{source}: truncated bitmap at record {record_number}")
        try:
            character = _decode_tag(tag)
        except ValueError as error:
            raise ValueError(f"{source}: invalid tag at record {record_number}: {error}") from error
        yield GntRecord(character, width, height, pixels)


def _writer_split(train_files: list[Path], validation_fraction: float) -> dict[Path, str]:
    if len(train_files) < 2:
        raise ValueError("At least two training writer files are required for writer-disjoint validation")
    count = min(len(train_files) - 1, max(1, round(len(train_files) * validation_fraction)))
    ranked = sorted(train_files, key=lambda p: hashlib.sha256(p.as_posix().encode()).digest())
    validation = set(ranked[:count])
    return {path: "validation" if path in validation else "train" for path in train_files}


def _gnt_files(root: Path) -> list[Path]:
    return sorted(path for path in root.rglob("*") if path.is_file() and path.suffix.lower() == ".gnt")


def _normalized_image(record: GntRecord) -> Image.Image:
    """Return black ink on white, independent of the GNT bitmap polarity."""
    image = Image.frombytes("L", (record.width, record.height), record.pixels)
    pixels = image.load()
    border = ([pixels[x, 0] for x in range(record.width)] +
              [pixels[x, record.height - 1] for x in range(record.width)] +
              [pixels[0, y] for y in range(record.height)] +
              [pixels[record.width - 1, y] for y in range(record.height)])
    if sum(border) / len(border) < 127.5:
        image = ImageOps.invert(image)
    return image


def convert_gnt_dataset(*, train_roots: list[Path], test_root: Path, output: Path,
                        evidence_ref: str, permission_ref: str,
                        kaggle_processing_allowed: bool,
                        validation_fraction: float = 0.1,
                        characters_from: Path | None = None,
                        source_id: str = "CASIA-HWDB1.1") -> dict:
    """Convert GNT files and emit images plus manifest/class/source metadata."""
    if output.exists():
        raise FileExistsError(f"Output already exists: {output}")
    if not 0 < validation_fraction < 1:
        raise ValueError("validation_fraction must be between zero and one")
    if not evidence_ref.strip() or not permission_ref.strip():
        raise ValueError("Evidence and permission references are required")

    train_files = sorted(path for root in train_roots for path in _gnt_files(root))
    test_files = _gnt_files(test_root)
    if not train_files or not test_files:
        raise ValueError("No .gnt files found in train or test roots")
    splits = _writer_split(train_files, validation_fraction)
    splits.update({path: "test" for path in test_files})
    selected = None
    ordered_characters = None
    if characters_from is not None:
        ordered_characters = load_classes(characters_from, require_frozen=False)
        selected = set(ordered_characters)

    images = output / "images"
    images.mkdir(parents=True)
    pending = []
    content_hashes = set()
    discovered = set()
    split_counts = {"train": 0, "validation": 0, "test": 0}
    for gnt_path, split in splits.items():
        writer_id = f"{gnt_path.parent.name}-{gnt_path.stem}"
        for record_number, record in enumerate(read_gnt(gnt_path), 1):
            if not is_hanzi(record.character):
                continue
            if selected is not None and record.character not in selected:
                continue
            codepoint = f"U{ord(record.character):04X}"
            relative = Path(split) / codepoint / f"{writer_id}-{record_number:05d}.png"
            destination = images / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            _normalized_image(record).save(destination)
            image_hash = digest(destination)
            if image_hash in content_hashes:
                destination.unlink()
                continue
            content_hashes.add(image_hash)
            discovered.add(record.character)
            split_counts[split] += 1
            pending.append({
                "sample_id": f"{split}-{writer_id}-{record_number:05d}",
                "relative_path": relative.as_posix(), "sha256": image_hash,
                "writer_id": writer_id, "writer_namespace": "CASIA-HWDB1.1-file",
                "source_id": source_id, "character": record.character,
                "quality_status": "accepted", "split": split,
                "permission_ref": permission_ref,
            })

    characters = ordered_characters or sorted(discovered, key=ord)
    missing = set(characters) - discovered
    if missing:
        raise ValueError(f"Selected class map contains {len(missing)} absent characters")
    indices = {character: index for index, character in enumerate(characters)}
    for row in pending:
        row["class_index"] = str(indices[row["character"]])

    class_map = output / "class_map.json"
    class_map.write_text(json.dumps({
        "version": "casia-hwdb1.1-converted-v1", "frozen": True,
        "classes": [{"index": i, "character": c} for i, c in enumerate(characters)],
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    sources = output / "sources.json"
    sources.write_text(json.dumps({"sources": {source_id: {
        "evidence_ref": evidence_ref,
        "research_training_allowed": True,
        "kaggle_processing_allowed": kaggle_processing_allowed,
        "commercial_model_deployment_allowed": False,
        "status": "USER_CONFIRMED_FOR_RESEARCH_CONVERSION",
    }}}, ensure_ascii=False, indent=2), encoding="utf-8")
    manifest = output / "manifest.csv"
    fieldnames = list(REQUIRED_COLUMNS)
    with manifest.open("w", encoding="utf-8", newline="") as stream:
        writer = csv.DictWriter(stream, fieldnames=fieldnames)
        writer.writeheader()
        writer.writerows({key: row[key] for key in fieldnames} for row in pending)
    return {"output": str(output), "classes": len(characters), "samples": len(pending),
            "split_samples": split_counts}
