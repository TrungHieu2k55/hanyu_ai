"""Dataset contracts, leakage checks and lazy loading. No dataset download side effects."""

import csv
import hashlib
import json
import unicodedata
from concurrent.futures import ThreadPoolExecutor
from collections import Counter
from dataclasses import dataclass
from pathlib import Path

from PIL import Image

from .preprocess import PreprocessConfig, preprocess


def digest(path: Path) -> str:
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
    return sha.hexdigest()


def is_hanzi(character: str) -> bool:
    name = unicodedata.name(character, "")
    return name.startswith(("CJK UNIFIED IDEOGRAPH", "CJK COMPATIBILITY IDEOGRAPH")) or character == "〇"


def load_classes(path: Path, *, require_frozen: bool = True) -> list[str]:
    content = json.loads(path.read_text(encoding="utf-8-sig"))
    entries = content.get("classes", [])
    if require_frozen and content.get("frozen") is not True:
        raise ValueError("Class map is not frozen/reviewed")
    if len(entries) < 2 or [e.get("index") for e in entries] != list(range(len(entries))):
        raise ValueError("Class indices must be contiguous from zero, at least two classes")
    characters = [e.get("character", "") for e in entries]
    if len(set(characters)) != len(characters) or any(len(c) != 1 or not is_hanzi(c) for c in characters):
        raise ValueError("Each class must contain a distinct single Hanzi")
    return characters


@dataclass(frozen=True)
class Sample:
    sample_id: str
    path: Path
    class_index: int
    split: str
    writer_key: tuple[str, str]


@dataclass(frozen=True)
class ValidatedDataset:
    samples: tuple[Sample, ...]
    classes: tuple[str, ...]
    manifest_sha256: str
    class_map_sha256: str
    sources_sha256: str

    def summary(self):
        return {
            "status": "STRUCTURAL_CHECKS_PASSED_NOT_A_QUALITY_CERTIFICATE",
            "classes": len(self.classes), "samples": len(self.samples),
            "split_samples": dict(Counter(s.split for s in self.samples)),
            "split_writers": {split: len({s.writer_key for s in self.samples if s.split == split})
                              for split in ("train", "validation", "test")},
            "manifest_sha256": self.manifest_sha256,
            "class_map_sha256": self.class_map_sha256,
            "sources_sha256": self.sources_sha256,
        }


PAHCC_D0_SOURCE = "PaHCC-d0"
PAHCC_RESEARCH_STATUS = "RESEARCH_ONLY_PERMISSION_UNVERIFIED"

REQUIRED_COLUMNS = {
    "sample_id", "relative_path", "sha256", "writer_id", "writer_namespace",
    "source_id", "class_index", "character", "quality_status", "split", "permission_ref",
}


def _parallel_digests(rows, root: Path, workers: int) -> dict:
    """SHA-256 of images in threads, keyed by manifest line. Unsafe/missing paths are left to
    the sequential checks (which raise the proper error)."""
    lines, paths = [], []
    for line, row in enumerate(rows, 2):
        relative = row.get("relative_path") or ""
        if not relative or "\\" in relative or ":" in relative or relative.startswith("/"):
            continue
        try:
            path = (root / relative).resolve(strict=True)
        except OSError:
            continue
        if path.is_relative_to(root) and path.is_file():
            lines.append(line)
            paths.append(path)
    with ThreadPoolExecutor(workers) as pool:
        return dict(zip(lines, pool.map(digest, paths)))


def validate_dataset(manifest: Path, root: Path, class_map: Path, sources_path: Path,
                     *, platform: str = "local", minimum_per_class: int = 1,
                     config: PreprocessConfig = PreprocessConfig(), workers: int = 1,
                     check_ink: bool = True) -> ValidatedDataset:
    """workers>1 hashes images in threads; check_ink=False skips the per-image preprocess
    (only safe for a manifest already filtered by cache.build_filtered_manifest_and_cache)."""
    if platform not in {"local", "kaggle"} or minimum_per_class < 1:
        raise ValueError("Invalid platform or minimum class support")
    characters = load_classes(class_map)
    sources = json.loads(sources_path.read_text(encoding="utf-8-sig"))["sources"]
    root = root.resolve(strict=True)
    ids, hashes, writers = set(), set(), {}
    samples, support = [], Counter()
    with manifest.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        if not REQUIRED_COLUMNS.issubset(reader.fieldnames or []):
            raise ValueError("Manifest missing required columns")
        hashed = _parallel_digests(reader, root, workers) if workers > 1 else {}
        stream.seek(0)
        reader = csv.DictReader(stream)
        for line, row in enumerate(reader, 2):
            try:
                if any(not row.get(key, "").strip() for key in REQUIRED_COLUMNS):
                    raise ValueError("Missing field")
                source = sources.get(row["source_id"], {})
                if (row["source_id"] == PAHCC_D0_SOURCE
                        and source.get("usage_status") == PAHCC_RESEARCH_STATUS):
                    if row["split"] != "train" or not source.get("evidence_ref"):
                        raise ValueError("PaHCC d0 research import is limited to the training split")
                else:
                    if source.get("research_training_allowed") is not True or not source.get("evidence_ref"):
                        raise ValueError("Research training permission not recorded")
                    if platform == "kaggle" and source.get("kaggle_processing_allowed") is not True:
                        raise ValueError("Kaggle processing permission not recorded")
                if row["quality_status"] != "accepted":
                    raise ValueError("Only reviewed accepted samples may enter training manifest")
                label = int(row["class_index"])
                if not 0 <= label < len(characters) or row["character"] != characters[label]:
                    raise ValueError("Class index/character mismatch")
                split = row["split"]
                if split not in {"train", "validation", "test"}:
                    raise ValueError("Invalid split")
                writer = (row["writer_namespace"], row["writer_id"])
                if writer in writers and writers[writer] != split:
                    raise ValueError("Writer leakage across splits")
                writers[writer] = split
                # Manifest paths are portable POSIX-relative paths. Reject host-specific traversal.
                relative = row["relative_path"]
                if "\\" in relative or ":" in relative or relative.startswith("/"):
                    raise ValueError("Use portable relative image path")
                path = (root / relative).resolve(strict=True)
                if not path.is_relative_to(root) or not path.is_file():
                    raise ValueError("Image outside dataset root")
                sha = hashed.get(line) or digest(path)
                if sha != row["sha256"].lower():
                    raise ValueError("Image checksum mismatch")
                if row["sample_id"] in ids or sha in hashes:
                    raise ValueError("Duplicate sample ID or image content")
                if check_ink:
                    with Image.open(path) as image:
                        preprocess(image, config)
                ids.add(row["sample_id"])
                hashes.add(sha)
                samples.append(Sample(row["sample_id"], path, label, split, writer))
                support[(split, label)] += 1
            except (ValueError, OSError, TypeError) as error:
                raise ValueError(f"Manifest record {line}: {error}") from error
    for split in ("train", "validation", "test"):
        missing = [characters[i] for i in range(len(characters)) if support[(split, i)] < minimum_per_class]
        if missing:
            raise ValueError(f"Insufficient {split} coverage: {len(missing)} classes; first={missing[:10]}")
    return ValidatedDataset(tuple(samples), tuple(characters), digest(manifest), digest(class_map), digest(sources_path))


class InkDataset:
    """Duck-typed PyTorch Dataset, loaded lazily with the same preprocessing as inference."""
    def __init__(self, dataset: ValidatedDataset, split: str, config: PreprocessConfig = PreprocessConfig(),
                 cache=None):
        """cache: optional uint8 array (N,H,W) of preprocessed pixels aligned with dataset.samples
        (see cache.load_cache). Items then come back as uint8 (1,H,W); divide by 255 on the device."""
        picked = [(i, s) for i, s in enumerate(dataset.samples) if s.split == split]
        self.samples = tuple(s for _, s in picked)
        self.indices = [i for i, _ in picked]
        self.config = config
        self.cache = cache

    def __len__(self):
        return len(self.samples)

    def __getitem__(self, index):
        import torch
        sample = self.samples[index]
        if self.cache is not None:
            pixels = self.cache[self.indices[index]][None]
            if not pixels.flags.writeable:
                pixels = pixels.copy()
            return torch.from_numpy(pixels), sample.class_index
        with Image.open(sample.path) as image:
            pixels = preprocess(image, self.config)
        return torch.from_numpy(pixels), sample.class_index
