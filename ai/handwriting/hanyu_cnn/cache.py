"""One-pass parallel blank filter + preprocessed-pixel cache.

The cache stores the exact output of ``preprocess`` as uint8 (pixel = k/255), so training
reads memory instead of decoding and resizing a PNG for every sample in every epoch.
"""

import csv
import json
import os
from multiprocessing import Pool
from pathlib import Path
from uuid import uuid4

import numpy as np
from PIL import Image

from .data import Sample, ValidatedDataset, digest, load_classes, validate_dataset
from .preprocess import InvalidInk, PreprocessConfig, preprocess_uint8

BLANK = "Blank canvas or insufficient ink"
_CONFIG = PreprocessConfig()


def _init(config):
    global _CONFIG
    _CONFIG = config


def _work(path: str):
    try:
        with Image.open(path) as image:
            return preprocess_uint8(image, _CONFIG)
    except InvalidInk as error:
        if str(error) != BLANK:
            raise
        return None


def _meta_path(cache: Path) -> Path:
    return cache.with_suffix(".json")


def build_filtered_manifest_and_cache(raw_manifest: Path, root: Path, filtered: Path, rejected: Path,
                                      cache: Path, config: PreprocessConfig = PreprocessConfig(),
                                      *, workers: int | None = None, progress: int = 50000) -> dict:
    """Drop blank images from the manifest and cache pixels of the rest, in manifest order.

    Reuses earlier output when raw manifest, preprocessing and output files are unchanged."""
    workers = workers if workers is not None else (os.cpu_count() or 1)
    if workers < 1 or progress < 1:
        raise ValueError("workers and progress must be positive")
    root = root.resolve(strict=True)
    raw_sha = digest(raw_manifest)
    meta_file = _meta_path(cache)
    if meta_file.is_file() and filtered.is_file() and rejected.is_file() and cache.is_file():
        try:
            meta = json.loads(meta_file.read_text(encoding="utf-8"))
            if (meta["raw_manifest_sha256"] == raw_sha
                    and meta["preprocess"] == config.to_dict()
                    and meta["filtered_sha256"] == digest(filtered)
                    and meta["rejected_sha256"] == digest(rejected)):
                _open_pixels(cache, meta, config)
                return dict(meta, reused=True)
        except (OSError, ValueError, KeyError, TypeError, EOFError):
            pass
    # Invalidate the old manifest-to-cache binding before rebuilding.
    meta_file.unlink(missing_ok=True)
    with raw_manifest.open(encoding="utf-8-sig", newline="") as stream:
        reader = csv.DictReader(stream)
        fields = reader.fieldnames
        if not fields or "relative_path" not in fields:
            raise ValueError("Manifest has no relative_path column")
        rows = list(reader)
    if not rows:
        raise ValueError("Manifest has no samples")
    paths = []
    for line, row in enumerate(rows, 2):
        path = (root / row["relative_path"]).resolve(strict=True)
        if not path.is_relative_to(root):
            raise ValueError(f"Manifest record {line}: image outside dataset root")
        paths.append(str(path))
    pixels = np.lib.format.open_memmap(cache, mode="w+", dtype=np.uint8,
                                       shape=(len(rows), config.size, config.size))
    accepted = rejected_count = 0
    with filtered.open("w", encoding="utf-8", newline="") as target, \
            rejected.open("w", encoding="utf-8", newline="") as bad, \
            Pool(workers, initializer=_init, initargs=(config,)) as pool:
        writer = csv.DictWriter(target, fieldnames=fields)
        bad_writer = csv.DictWriter(bad, fieldnames=fields + ["rejection_reason"])
        writer.writeheader()
        bad_writer.writeheader()
        for row, result in zip(rows, pool.imap(_work, paths, chunksize=256)):
            if result is None:
                bad_writer.writerow(dict(row, rejection_reason=BLANK))
                rejected_count += 1
            else:
                pixels[accepted] = result
                writer.writerow(row)
                accepted += 1
            done = accepted + rejected_count
            if done % progress == 0:
                print("Scanned:", done, "rejected:", rejected_count, flush=True)
    pixels.flush()
    del pixels
    meta = {"raw_manifest_sha256": raw_sha, "filtered_sha256": digest(filtered),
            "rejected_sha256": digest(rejected), "preprocess": config.to_dict(), "accepted": accepted, "rejected_blank": rejected_count,
            "rows_allocated": len(rows), "generation": uuid4().hex}
    pending_meta = meta_file.with_suffix(".json.tmp")
    pending_meta.write_text(json.dumps(meta, indent=2), encoding="utf-8")
    pending_meta.replace(meta_file)
    return dict(meta, reused=False)


def _open_pixels(cache: Path, meta, config: PreprocessConfig) -> np.ndarray:
    pixels = np.load(cache, mmap_mode="r", allow_pickle=False)
    expected = (meta["rows_allocated"], config.size, config.size)
    if pixels.dtype != np.uint8 or pixels.shape != expected or not 0 <= meta["accepted"] <= expected[0]:
        raise ValueError("Cache has unexpected dimensions or pixel type")
    return pixels


def load_cache(cache: Path, dataset, config: PreprocessConfig = PreprocessConfig(), *,
               in_memory: bool = True) -> np.ndarray:
    """Verify the cache binding and return pixels, optionally memory-mapped from disk."""
    meta = json.loads(_meta_path(cache).read_text(encoding="utf-8"))
    if meta["preprocess"] != config.to_dict():
        raise ValueError("Cache was built with different preprocessing")
    if meta["filtered_sha256"] != dataset.manifest_sha256:
        raise ValueError("Cache does not match the validated manifest")
    if meta["accepted"] != len(dataset.samples):
        raise ValueError("Cache sample count differs from dataset")
    pixels = _open_pixels(cache, meta, config)[:meta["accepted"]]
    return np.array(pixels, copy=True, order="C") if in_memory else pixels


def prepare_cached_dataset(raw_manifest: Path, root: Path, class_map: Path, sources: Path,
                           output: Path, *, platform: str = "local", minimum_per_class: int = 1,
                           config: PreprocessConfig = PreprocessConfig(), workers: int | None = None
                           ) -> tuple[ValidatedDataset, Path, bool]:
    """Gate a fixed pixel snapshot once. Repeat runs read manifests, never raw images."""
    root = root.resolve(strict=True)
    output.mkdir(parents=True, exist_ok=True)
    filtered = output / "manifest.filtered.csv"
    rejected = output / "rejected-ink.csv"
    cache = output / "ink-cache.npy"
    gate = output / "dataset-gate.json"
    cache_report = build_filtered_manifest_and_cache(
        raw_manifest, root, filtered, rejected, cache, config, workers=workers
    )
    key = {
        "schema": 1,
        "platform": platform,
        "minimum_per_class": minimum_per_class,
        "preprocess": config.to_dict(),
        "manifest_sha256": cache_report["filtered_sha256"],
        "class_map_sha256": digest(class_map),
        "sources_sha256": digest(sources),
        "pixel_cache_generation": cache_report.get("generation"),
    }
    if cache_report["reused"] and gate.is_file():
        try:
            saved = json.loads(gate.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            saved = None
        if saved == key:
            with filtered.open(encoding="utf-8", newline="") as stream:
                samples = tuple(
                    Sample(row["sample_id"], root / row["relative_path"],
                           int(row["class_index"]), row["split"],
                           (row["writer_namespace"], row["writer_id"]))
                    for row in csv.DictReader(stream)
                )
            dataset = ValidatedDataset(
                samples, tuple(load_classes(class_map)), key["manifest_sha256"],
                key["class_map_sha256"], key["sources_sha256"]
            )
            return dataset, cache, True

    dataset = validate_dataset(
        filtered, root, class_map, sources, platform=platform, minimum_per_class=minimum_per_class,
        config=config, workers=min(16, workers or os.cpu_count() or 1), check_ink=False
    )
    if (dataset.manifest_sha256, dataset.class_map_sha256, dataset.sources_sha256) != (
        key["manifest_sha256"], key["class_map_sha256"], key["sources_sha256"]
    ):
        raise ValueError("Dataset inputs changed during validation; retry with a stable snapshot")
    pending = gate.with_suffix(".json.tmp")
    pending.write_text(json.dumps(key, indent=2), encoding="utf-8")
    pending.replace(gate)
    return dataset, cache, False
