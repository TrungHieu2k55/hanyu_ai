"""Research baseline training. Validation selects checkpoints; test remains untouched."""

import json
import platform
import random
import shutil
from dataclasses import asdict, dataclass
from pathlib import Path

import numpy as np
import torch
from torch import nn
from torch.nn import functional as F
from torch.utils.data import DataLoader, WeightedRandomSampler

from .data import InkDataset, ValidatedDataset, digest
from .model import ARCHITECTURE_VERSION, HanziCNN
from .preprocess import PreprocessConfig


@dataclass(frozen=True)
class TrainConfig:
    epochs: int = 30
    batch_size: int = 64
    learning_rate: float = 0.001
    patience: int = 5
    seed: int = 42
    augment: bool = False
    canvas_fraction: float = 0.0

    def __post_init__(self):
        if min(self.epochs, self.batch_size, self.patience) < 1 or self.learning_rate <= 0:
            raise ValueError("Invalid training configuration")
        if not 0 <= self.canvas_fraction < 1:
            raise ValueError("Invalid canvas sampling fraction")


def _batch(images: torch.Tensor, device: torch.device) -> torch.Tensor:
    """Cached batches arrive as uint8; scaling on the device equals preprocess() bit for bit."""
    images = images.to(device, non_blocking=True)
    return images.float().div_(255) if images.dtype == torch.uint8 else images


def augment_ink(images: torch.Tensor) -> torch.Tensor:
    """Perturb normalized ink while keeping the background at zero."""
    noise = torch.rand((len(images), 5), device=images.device) * 2 - 1
    angle = noise[:, 0] * 0.10
    scale = 1 + noise[:, 1] * 0.08
    cosine, sine = angle.cos() * scale, angle.sin() * scale
    affine = torch.stack((
        cosine, -sine, noise[:, 2] * 0.08,
        sine, cosine, noise[:, 3] * 0.08,
    ), dim=1).reshape(len(images), 2, 3)
    grid = F.affine_grid(affine, images.shape, align_corners=False)
    warped = F.grid_sample(images, grid, align_corners=False)
    strength = (noise[:, 4].clamp_min(0) * 0.35).reshape(-1, 1, 1, 1)
    return warped.lerp(F.max_pool2d(warped, 3, stride=1, padding=1), strength)


def validate(model: nn.Module, batches: DataLoader, device: torch.device, classes: int) -> dict:
    model.eval()
    total, correct, top3, loss_sum = 0, 0, 0, 0.0
    true_counts = torch.zeros(classes, dtype=torch.int64)
    predicted_counts = torch.zeros_like(true_counts)
    true_positives = torch.zeros_like(true_counts)
    criterion = nn.CrossEntropyLoss(reduction="sum")
    with torch.inference_mode():
        for images, labels in batches:
            logits = model(_batch(images, device))
            targets = labels.to(device)
            loss_sum += criterion(logits, targets).item()
            prediction = logits.argmax(1).cpu()
            top = logits.topk(min(3, classes), dim=1).indices.cpu()
            total += len(labels)
            correct += (prediction == labels).sum().item()
            top3 += (top == labels[:, None]).any(1).sum().item()
            true_counts += torch.bincount(labels, minlength=classes)
            predicted_counts += torch.bincount(prediction, minlength=classes)
            true_positives += torch.bincount(labels[prediction == labels], minlength=classes)
    if total == 0:
        raise ValueError("Empty validation set")
    f1 = 2 * true_positives.float() / (true_counts + predicted_counts).clamp_min(1)
    return {"loss": loss_sum / total, "top1": correct / total, "top3": top3 / total,
            "macro_f1": f1.mean().item(), "samples": total}


def train(dataset: ValidatedDataset, output: Path, config: TrainConfig = TrainConfig(),
          preprocess_config: PreprocessConfig = PreprocessConfig(), *, device_name: str = "cpu",
          resume_from: Path | None = None, initialize_from: Path | None = None,
          cache=None, num_workers: int = 0, amp: bool = False) -> dict:
    """cache: uint8 pixels from cache.load_cache (skips PNG decoding every epoch).
    amp: fp16 autocast + GradScaler on CUDA (faster on T4; numerics differ slightly)."""
    # A new directory prevents accidental overwrite of an earlier experiment.
    if resume_from is not None and initialize_from is not None:
        raise ValueError("Choose resume or weight initialization, not both")
    checkpoint = None
    initial_weights = None
    initialized_sha = None
    if initialize_from is not None:
        initial_weights = torch.load(initialize_from, map_location="cpu", weights_only=True)
        previous = initial_weights["metadata"]
        if (previous["classes"] != list(dataset.classes)
                or previous["data"]["class_map_sha256"] != dataset.class_map_sha256
                or previous["architecture"] != ARCHITECTURE_VERSION
                or previous["preprocess"] != preprocess_config.to_dict()):
            raise ValueError("Initialization checkpoint does not match classes or preprocessing")
        initialized_sha = digest(initialize_from)
    dataset_summary = dataset.summary()
    if resume_from is not None:
        checkpoint = torch.load(resume_from, map_location="cpu", weights_only=True)
        previous = checkpoint["metadata"]
        if (previous["classes"] != list(dataset.classes)
                or previous["architecture"] != ARCHITECTURE_VERSION
                or previous["preprocess"] != preprocess_config.to_dict()
                or any(previous["data"][key] != dataset_summary[key] for key in
                       ("manifest_sha256", "class_map_sha256", "sources_sha256"))):
            raise ValueError("Resume checkpoint does not match dataset/classes/preprocessing")
        initialized_sha = previous.get("initialized_from_sha256")
        if any(previous["training"].get(key, False) != value for key, value in asdict(config).items()
               if key != "epochs"):
            raise ValueError("Resume training configuration changed (only total epochs may change)")
        if "history" not in checkpoint or "best_key" not in checkpoint:
            history_path = resume_from.parent / "history.json"
            if not history_path.is_file():
                raise ValueError("Legacy checkpoint requires its original history.json alongside last.pt")
            history = json.loads(history_path.read_text(encoding="utf-8"))
            history = [row for row in history if row["epoch"] <= checkpoint["epoch"]]
            if [row["epoch"] for row in history] != list(range(1, checkpoint["epoch"] + 1)):
                raise ValueError("Legacy checkpoint history is incomplete")
            checkpoint["history"] = history
            checkpoint["best_key"] = max((row["validation"]["macro_f1"],
                                           -row["validation"]["loss"]) for row in history)
    output.mkdir(parents=True, exist_ok=checkpoint is not None)
    if checkpoint is not None:
        best_source = resume_from.parent / "best-validation.pt"
        if not best_source.is_file():
            raise ValueError("Resume requires best-validation.pt next to last.pt")
        for source, name in ((best_source, "best-validation.pt"), (resume_from, "last.pt")):
            target = output / name
            if source.resolve() != target.resolve():
                temporary = target.with_suffix(".pt.tmp")
                shutil.copy2(source, temporary)
                temporary.replace(target)
        if checkpoint["epoch"] >= config.epochs or checkpoint["stale"] >= config.patience:
            history = checkpoint["history"]
            best_epoch = checkpoint["best_epoch"]
            metadata = {
                **previous, "training": asdict(config), "epochs_completed": checkpoint["epoch"],
                "best_epoch": best_epoch, "best_validation": history[best_epoch - 1]["validation"],
            }
            (output / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")
            (output / "run.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding="utf-8")
            print(f"Reusing checkpoint at epoch {checkpoint['epoch']}; no epochs to run", flush=True)
            return {**metadata, "reused": True}
    random.seed(config.seed)
    np.random.seed(config.seed)
    torch.manual_seed(config.seed)
    device = torch.device(device_name)
    if device.type == "cuda" and not torch.cuda.is_available():
        raise ValueError("CUDA requested but not available")
    generator = torch.Generator().manual_seed(config.seed)
    amp = amp and device.type == "cuda"
    if device.type == "cuda":
        torch.backends.cudnn.benchmark = amp
    loader_options = {"num_workers": num_workers, "pin_memory": device.type == "cuda",
                      "persistent_workers": num_workers > 0}
    training = InkDataset(dataset, "train", preprocess_config, cache)
    sampler = None
    if config.canvas_fraction:
        is_canvas = [sample.writer_key[0] == "canvas" for sample in training.samples]
        n_canvas = sum(is_canvas)
        n_replay = len(is_canvas) - n_canvas
        if not n_canvas or not n_replay:
            raise ValueError("Balanced sampling needs canvas and replay data")
        weights = [
            config.canvas_fraction / n_canvas if canvas
            else (1 - config.canvas_fraction) / n_replay for canvas in is_canvas
        ]
        sampler = WeightedRandomSampler(weights, len(training), generator=generator)
    train_loader = DataLoader(training, batch_size=config.batch_size, shuffle=sampler is None,
                              sampler=sampler, generator=generator, **loader_options)
    validation_loader = DataLoader(InkDataset(dataset, "validation", preprocess_config, cache),
                                   batch_size=config.batch_size, shuffle=False, **loader_options)
    model = HanziCNN(len(dataset.classes)).to(device)
    if initial_weights is not None:
        model.load_state_dict(initial_weights["model_state_dict"], strict=True)
        del initial_weights
    optimizer = torch.optim.Adam(model.parameters(), lr=config.learning_rate)
    criterion = nn.CrossEntropyLoss()
    scaler = torch.amp.GradScaler("cuda", enabled=amp)
    metadata = {
        "status": "RESEARCH_TRAINING_NOT_PUBLISHED", "published": False,
        "architecture": ARCHITECTURE_VERSION, "classes": list(dataset.classes),
        "training": asdict(config), "preprocess": preprocess_config.to_dict(),
        "data": dataset_summary, "test_metrics": None,
        "initialized_from_sha256": initialized_sha,
        "environment": {"python": platform.python_version(), "torch": str(torch.__version__),
                        "numpy": np.__version__, "device": str(device), "cuda": torch.version.cuda,
                        "gpu": torch.cuda.get_device_name(device) if device.type == "cuda" else None},
        "limitations": ["Uncertainty calibration requires separate validation",
                        "Reproducibility across hardware is not guaranteed",
                        "Resume is at completed epoch boundaries; export/deployment requires separate verification"],
    }
    (output / "run.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding="utf-8")
    best_key, stale, best_epoch = (-1.0, float("-inf")), 0, 0
    history = []
    start_epoch = 1
    if checkpoint is not None:
        model.load_state_dict(checkpoint["model_state_dict"])
        optimizer.load_state_dict(checkpoint["optimizer_state_dict"])
        if amp and checkpoint.get("scaler"):
            scaler.load_state_dict(checkpoint["scaler"])
        history = checkpoint["history"]
        best_key = tuple(checkpoint["best_key"])
        stale, best_epoch = checkpoint["stale"], checkpoint["best_epoch"]
        start_epoch = checkpoint["epoch"] + 1
        torch.set_rng_state(checkpoint["torch_rng"])
        generator.set_state(checkpoint["loader_rng"])
        random.setstate(checkpoint["python_rng"])
        rng = checkpoint["numpy_rng"]
        np.random.set_state((rng["algorithm"], np.array(rng["state"], dtype=np.uint32),
                             rng["position"], rng["has_gaussian"], rng["cached_gaussian"]))
        if device.type == "cuda" and checkpoint["cuda_rng"]:
            torch.cuda.set_rng_state_all(checkpoint["cuda_rng"])
        print(f"Resuming after epoch {checkpoint['epoch']}; target total epochs={config.epochs}", flush=True)
    for epoch in range(start_epoch, config.epochs + 1):
        if stale >= config.patience:
            break
        model.train()
        loss_total = torch.zeros((), device=device)  # no per-step GPU sync
        count = 0
        for images, labels in train_loader:
            optimizer.zero_grad(set_to_none=True)
            inputs = _batch(images, device)
            if config.augment:
                inputs = augment_ink(inputs)
            with torch.autocast(device.type, dtype=torch.float16, enabled=amp):
                loss = criterion(model(inputs), labels.to(device, non_blocking=True))
            scaler.scale(loss).backward()
            scaler.step(optimizer)
            scaler.update()
            loss_total += loss.detach().float() * len(labels)
            count += len(labels)
        loss_sum = loss_total.item()
        if not np.isfinite(loss_sum):
            raise ValueError("Non-finite training loss")
        result = validate(model, validation_loader, device, len(dataset.classes))
        if not all(np.isfinite(value) for value in result.values()):
            raise ValueError("Non-finite validation metrics")
        history.append({"epoch": epoch, "train_loss": loss_sum / count, "validation": result})
        key = (result["macro_f1"], -result["loss"])
        if key > best_key:
            best_key, stale, best_epoch = key, 0, epoch
        else:
            stale += 1
        state = {"epoch": epoch, "model_state_dict": model.state_dict(),
                 "optimizer_state_dict": optimizer.state_dict(), "metadata": metadata,
                 "validation": result, "torch_rng": torch.get_rng_state(),
                 "loader_rng": generator.get_state(), "python_rng": random.getstate(),
                 "numpy_rng": {"algorithm": np.random.get_state()[0],
                               "state": np.random.get_state()[1].tolist(),
                               "position": np.random.get_state()[2],
                               "has_gaussian": np.random.get_state()[3],
                               "cached_gaussian": np.random.get_state()[4]},
                 "cuda_rng": torch.cuda.get_rng_state_all() if device.type == "cuda" else [],
                 "best_epoch": best_epoch, "stale": stale,
                 "history": history, "best_key": best_key,
                 "scaler": scaler.state_dict() if amp else None}
        # Replace only a fully written checkpoint, preserving the previous epoch on interruption.
        torch.save(state, output / "last.pt.tmp")
        if best_epoch == epoch:
            torch.save(state, output / "best-validation.pt.tmp")
            (output / "best-validation.pt.tmp").replace(output / "best-validation.pt")
        (output / "last.pt.tmp").replace(output / "last.pt")
        (output / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")
        print(f"Epoch {epoch}/{config.epochs}: loss={loss_sum / count:.4f}, "
              f"val_top1={result['top1']:.4f}, val_f1={result['macro_f1']:.4f}; saved last.pt", flush=True)
        if stale >= config.patience:
            break
    (output / "history.json").write_text(json.dumps(history, indent=2), encoding="utf-8")
    metadata.update({"epochs_completed": len(history), "best_epoch": best_epoch,
                     "best_validation": history[best_epoch - 1]["validation"]})
    (output / "run.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2), encoding="utf-8")
    return metadata
