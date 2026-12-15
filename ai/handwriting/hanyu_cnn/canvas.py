"""Evaluate app canvas samples or fine-tune a candidate with gated replay data."""

import argparse
import csv
import hashlib
import json
import random
import time
from collections import Counter, defaultdict
from dataclasses import dataclass
from pathlib import Path

import torch
from PIL import Image
from torch.utils.data import DataLoader, TensorDataset

from .cache import prepare_cached_dataset
from .data import Sample, ValidatedDataset, digest, load_classes
from .model import ARCHITECTURE_VERSION, CenterShiftEnsemble, HanziCNN
from .preprocess import PreprocessConfig, preprocess_uint8
from .training import TrainConfig, train

COLUMNS = {"relative_path", "sha256", "character", "writer_id", "split", "device", "kind"}
DEVICES = {"android", "ios", "web", "fixture"}
CONFIG = PreprocessConfig()


@dataclass(frozen=True)
class CanvasSample:
    sample: Sample
    sha256: str
    device: str
    kind: str


def load_canvas(root: Path, classes: list[str]) -> list[CanvasSample]:
    root = root.resolve(strict=True)
    indices = {character: i for i, character in enumerate(classes)}
    writers, seen, samples = {}, set(), []
    for manifest in sorted(root.rglob("canvas.csv")):
        if not manifest.resolve().is_relative_to(root):
            raise ValueError("Canvas manifest outside root")
        with manifest.open(encoding="utf-8-sig", newline="") as stream:
            reader = csv.DictReader(stream)
            if not COLUMNS.issubset(reader.fieldnames or []):
                raise ValueError(f"{manifest}: missing canvas columns")
            for line, row in enumerate(reader, 2):
                try:
                    if any(not (row[key] or "").strip() for key in COLUMNS):
                        raise ValueError("Missing field")
                    writer, split = row["writer_id"].strip().casefold(), row["split"]
                    kind, device = row["kind"], row["device"]
                    if split not in {"train", "validation", "test"} or device not in DEVICES:
                        raise ValueError("Invalid split or device")
                    if kind != ("fixture" if device == "fixture" else "human"):
                        raise ValueError("Canvas kind and device disagree")
                    if kind == "fixture" and split != "test":
                        raise ValueError("Fixtures are reserved for smoke evaluation")
                    if row["character"] not in indices:
                        raise ValueError("Character is outside the frozen class map")
                    if writers.setdefault(writer, split) != split:
                        raise ValueError("A writer appears in more than one split")
                    path = (manifest.parent / row["relative_path"]).resolve(strict=True)
                    if not path.is_relative_to(manifest.parent.resolve()) or not path.is_file():
                        raise ValueError("Image must be inside the export directory")
                    sha = digest(path)
                    if sha != row["sha256"].lower() or sha in seen:
                        raise ValueError("Image checksum mismatch or duplicate")
                    with Image.open(path) as image:
                        if image.format != "PNG" or image.size != (256, 256):
                            raise ValueError("Expected the 256×256 app PNG payload")
                        preprocess_uint8(image, CONFIG)
                    seen.add(sha)
                    sample = Sample(sha, path, indices[row["character"]], split, ("canvas", writer))
                    samples.append(CanvasSample(sample, sha, device, kind))
                except (ValueError, OSError, TypeError) as error:
                    raise ValueError(f"{manifest}:{line}: {error}") from error
    if not samples:
        raise ValueError("No usable samples in canvas.csv files")
    return samples


def fingerprint(samples: list[CanvasSample]) -> str:
    content = sorted(
        (item.sha256, item.sample.class_index, item.sample.split, *item.sample.writer_key,
         item.device, item.kind)
        for item in samples
    )
    return hashlib.sha256(json.dumps(content).encode()).hexdigest()


def evaluate(checkpoint_path, class_map, items, *, split="test", kind="human", center_shifts=False):
    labels = load_classes(class_map)
    selected = [item for item in items if item.sample.split == split and item.kind == kind]
    if not selected:
        raise ValueError(f"No {kind} canvas samples in {split}")
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
    metadata = checkpoint["metadata"]
    if (metadata["classes"] != labels
            or metadata["data"]["class_map_sha256"] != digest(class_map)
            or metadata["architecture"] != ARCHITECTURE_VERSION
            or metadata["preprocess"] != CONFIG.to_dict()):
        raise ValueError("Checkpoint, class order or preprocessing do not match")
    model = HanziCNN(len(labels))
    model.load_state_dict(checkpoint["model_state_dict"])
    if center_shifts:
        model = CenterShiftEnsemble(model)
    model.eval()

    def pixels(item):
        with Image.open(item.sample.path) as image:
            return torch.from_numpy(preprocess_uint8(image, CONFIG)[None])

    inputs = torch.stack([pixels(item) for item in selected]).float().div_(255)
    loader = DataLoader(TensorDataset(inputs), batch_size=32)
    stats, confusions = defaultdict(Counter), Counter()
    predictions = []
    elapsed = 0.0
    with torch.inference_mode():
        model(inputs[:1])  # warm up CPU kernels
        for (batch,) in loader:
            started = time.perf_counter()
            logits = model(batch)
            elapsed += time.perf_counter() - started
            predictions.extend(logits.topk(min(3, len(labels)), dim=1).indices.tolist())

    for item, ranked in zip(selected, predictions, strict=True):
        expected = item.sample.class_index
        for group in ("all", f"device:{item.device}", f"character:{labels[expected]}"):
            counts = stats[group]
            counts["samples"] += 1
            counts["correct_top1"] += expected == ranked[0]
            counts["correct_top3"] += expected in ranked
        if expected != ranked[0]:
            confusions[labels[expected], labels[ranked[0]]] += 1

    return {
        "status": "SYNTHETIC_SMOKE_ONLY" if kind == "fixture" else "CANVAS_EVALUATION",
        "checkpoint_sha256": digest(checkpoint_path),
        "inference_variant": "center-shifts" if center_shifts else "single-pass",
        "manifest_fingerprint": fingerprint(selected),
        "split": split,
        "classes_scored": len({item.sample.class_index for item in selected}),
        "classes_in_model": len(labels),
        "writers": len({item.sample.writer_key for item in selected}) if kind == "human" else 0,
        "cpu_batched_forward_ms_per_sample": 1000 * elapsed / len(selected),
        "metrics": {
            group: dict(counts, top1=counts["correct_top1"] / counts["samples"],
                        top3=counts["correct_top3"] / counts["samples"])
            for group, counts in sorted(stats.items())
        },
        "top_confusions": [
            {"expected": expected, "predicted": predicted, "count": count}
            for (expected, predicted), count in confusions.most_common(20)
        ],
    }


def fine_tune(checkpoint, class_map, items, replay_root, replay_cache, output, *,
              epochs=8, replay_per_class=4, platform="kaggle", replay_minimum=5):
    subset = [item for item in items if item.kind == "human"]
    for split in ("train", "validation", "test"):
        if not any(item.sample.split == split for item in subset):
            raise ValueError(f"Need real app samples in {split}, with writers separated")
    if replay_per_class < 1:
        raise ValueError("Replay samples per class must be positive")

    replay, _, reused = prepare_cached_dataset(
        replay_cache / "manifest.csv", replay_root, class_map, replay_cache / "sources.json",
        replay_cache, platform=platform, minimum_per_class=replay_minimum,
    )
    grouped = defaultdict(list)
    for sample in replay.samples:
        if sample.split == "train":
            grouped[sample.class_index].append(sample)
    randomizer = random.Random(42)
    previous_samples = [sample for index in sorted(grouped)
                        for sample in randomizer.sample(grouped[index],
                                                       min(replay_per_class, len(grouped[index])))]
    replay_hashes = {digest(sample.path) for sample in previous_samples}
    if replay_hashes.intersection(item.sha256 for item in subset):
        raise ValueError("Canvas and replay datasets share image content")

    # Preserve replay coverage without touching its validation or original test images.
    samples = tuple(previous_samples) + tuple(item.sample for item in subset)
    experiment_hash = hashlib.sha256(
        f"{replay.manifest_sha256}:{replay_per_class}:{fingerprint(subset)}".encode()
    ).hexdigest()
    data = ValidatedDataset(samples, replay.classes, experiment_hash,
                            replay.class_map_sha256, replay.sources_sha256)
    resume = output / "last.pt"
    if resume.is_file():
        saved = torch.load(resume, map_location="cpu", weights_only=True)
        if saved["metadata"].get("initialized_from_sha256") != digest(checkpoint):
            raise ValueError("Resume candidate was initialized from different weights")
    candidate = train(
        data, output,
        TrainConfig(epochs=epochs, patience=3, learning_rate=0.0001, augment=True, canvas_fraction=0.40),
        initialize_from=None if resume.is_file() else checkpoint,
        resume_from=resume if resume.is_file() else None,
        device_name="cuda" if torch.cuda.is_available() else "cpu",
        amp=torch.cuda.is_available(),
    )
    return dict(candidate, replay_samples=len(previous_samples), replay_gate_reused=reused)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    for mode in ("evaluate", "fine-tune"):
        command = modes.add_parser(mode)
        for name in ("canvas-root", "checkpoint", "class-map", "output"):
            command.add_argument("--" + name, required=True, type=Path)
    score = modes.choices["evaluate"]
    score.add_argument("--kind", choices=("fixture", "human"), default="human")
    score.add_argument("--split", choices=("validation", "test"), default="test")
    tuning = modes.choices["fine-tune"]
    tuning.add_argument("--replay-root", required=True, type=Path)
    tuning.add_argument("--replay-cache", required=True, type=Path)
    tuning.add_argument("--platform", choices=("local", "kaggle"), default="kaggle")
    tuning.add_argument("--epochs", default=8, type=int)
    tuning.add_argument("--replay-per-class", default=4, type=int)
    tuning.add_argument("--replay-minimum", default=5, type=int)
    score.add_argument("--center-shifts", action="store_true")
    args = parser.parse_args()
    torch.set_num_threads(2)
    items = load_canvas(args.canvas_root, load_classes(args.class_map))
    if args.mode == "evaluate":
        report = evaluate(
            args.checkpoint, args.class_map, items, split=args.split, kind=args.kind,
            center_shifts=args.center_shifts,
        )
        args.output.parent.mkdir(parents=True, exist_ok=True)
        with args.output.open("x", encoding="utf-8") as stream:
            json.dump(report, stream, ensure_ascii=False, indent=2)
    else:
        report = fine_tune(
            args.checkpoint, args.class_map, items, args.replay_root, args.replay_cache,
            args.output, epochs=args.epochs, replay_per_class=args.replay_per_class,
            platform=args.platform, replay_minimum=args.replay_minimum,
        )
    summary = report.get("metrics", {}).get("all", report.get("best_validation"))
    print(json.dumps({"status": report["status"], "result": summary}, ensure_ascii=False))


if __name__ == "__main__":
    main()
