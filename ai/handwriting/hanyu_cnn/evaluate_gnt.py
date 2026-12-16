"""Evaluate a frozen checkpoint on the original CASIA HWDB1.1 GNT test archive."""

import argparse
import hashlib
import json
import os
import struct
from collections import Counter
from pathlib import Path, PurePosixPath
from zipfile import ZipFile

import torch
from torch.utils.data import DataLoader, IterableDataset

from .data import digest, load_classes
from .gnt import _normalized_image, read_gnt_stream
from .model import ARCHITECTURE_VERSION, CenterShiftEnsemble, HanziCNN
from .preprocess import InvalidInk, PreprocessConfig, preprocess_uint8
from .training import validate


class ArchiveTestSplit(IterableDataset):
    """Stream the official ZIP with the same polarity and ink rules used for training."""

    def __init__(self, archive: Path, classes: list[str], config: PreprocessConfig):
        self.archive = archive
        self.indices = {character: index for index, character in enumerate(classes)}
        self.config = config
        self.counts: Counter = Counter()

    def __iter__(self):
        self.counts.clear()
        seen = set()
        with ZipFile(self.archive) as archive:
            writers = sorted(
                (entry for entry in archive.infolist()
                 if not entry.is_dir() and PurePosixPath(entry.filename).suffix.lower() == ".gnt"),
                key=lambda entry: entry.filename,
            )
            if len(writers) != 60 or len({PurePosixPath(e.filename).name for e in writers}) != 60:
                raise ValueError("Expected the original CASIA HWDB1.1 Test archive with 60 distinct GNT files")
            for position, writer in enumerate(writers, 1):
                with archive.open(writer) as stream:
                    for record in read_gnt_stream(stream, writer.filename):
                        self.counts["records"] += 1
                        label = self.indices.get(record.character)
                        if label is None:
                            self.counts["outside_class_map"] += 1
                            continue
                        image = _normalized_image(record)
                        # Dimensions and normalized pixels identify the same content as canonical PNG encoding.
                        sha = hashlib.sha256(struct.pack("<HH", *image.size) + image.tobytes()).digest()
                        if sha in seen:
                            self.counts["test_internal_duplicates"] += 1
                            continue
                        seen.add(sha)
                        try:
                            pixels = preprocess_uint8(image, self.config)
                        except InvalidInk as error:
                            if str(error) != "Blank canvas or insufficient ink":
                                raise
                            self.counts["insufficient_ink"] += 1
                            continue
                        self.counts["scored"] += 1
                        yield torch.from_numpy(pixels[None]), label
                if position % 10 == 0 or position == len(writers):
                    print(f"Read {position}/{len(writers)} writers, scored {self.counts['scored']} images", flush=True)


def evaluate(checkpoint_path: Path, class_map_path: Path, archive_path: Path, *,
             batch_size: int = 96, device_name: str = "cpu", center_shifts: bool = False) -> dict:
    labels = load_classes(class_map_path)
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
    metadata = checkpoint["metadata"]
    class_map_sha = digest(class_map_path)
    if (metadata["classes"] != labels or metadata["data"]["class_map_sha256"] != class_map_sha
            or metadata["architecture"] != ARCHITECTURE_VERSION):
        raise ValueError("Checkpoint architecture or ordered class map does not match")
    config = PreprocessConfig()
    if metadata["preprocess"] != config.to_dict():
        raise ValueError("Checkpoint preprocessing differs from the current backend default")
    device = torch.device(device_name)
    model = HanziCNN(len(labels))
    model.load_state_dict(checkpoint["model_state_dict"], strict=True)
    if center_shifts:
        model = CenterShiftEnsemble(model)
    model.to(device, memory_format=torch.channels_last)
    samples = ArchiveTestSplit(archive_path, labels, config)
    loader = DataLoader(samples, batch_size=batch_size, num_workers=0, pin_memory=device.type == "cuda")
    metrics = validate(model, loader, device, len(labels))
    if metrics["samples"] != samples.counts["scored"]:
        raise ValueError("Evaluated sample count is inconsistent")
    expected = metadata["data"]["split_samples"]["test"]
    return {
        "status": "RESEARCH_TEST_NOT_PUBLISHED",
        "dataset": "CASIA HWDB1.1 original Gnt1.1Test archive",
        "test_writers": 60,
        "classes": len(labels),
        "checkpoint_epoch": checkpoint["epoch"],
        "inference_variant": "center-shifts" if center_shifts else "single-pass",
        "checkpoint_sha256": digest(checkpoint_path),
        "class_map_sha256": class_map_sha,
        "test_archive_sha256": digest(archive_path),
        "training_manifest_sha256": metadata["data"]["manifest_sha256"],
        "checkpoint_expected_test_samples": expected,
        "input_counts": dict(samples.counts),
        "device": str(device),
        "metrics": metrics,
        "limitations": [
            "The raw official test ZIP was reconstructed locally. The exact gated Kaggle sample list "
            "and cross-split image deduplication were not verified by this run.",
            "Scanned single characters from CASIA are separate from user-drawn Flutter canvas inputs.",
        ],
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("checkpoint", "class-map", "test-zip", "output"):
        parser.add_argument("--" + name, type=Path, required=True)
    parser.add_argument("--batch-size", type=int, default=96)
    parser.add_argument("--threads", type=int, default=min(8, os.cpu_count() or 1))
    parser.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
    parser.add_argument("--center-shifts", action="store_true")
    args = parser.parse_args()
    torch.set_num_threads(args.threads)
    report = evaluate(
        args.checkpoint, args.class_map, args.test_zip,
        batch_size=args.batch_size, device_name=args.device, center_shifts=args.center_shifts,
    )
    text = json.dumps(report, ensure_ascii=False, indent=2) + "\n"
    args.output.write_text(text, encoding="utf-8")
    print(text)


if __name__ == "__main__":
    main()
