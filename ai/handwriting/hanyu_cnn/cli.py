"""Run from ai/handwriting: python -m hanyu_cnn.cli --help."""

import argparse
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description="Hanyu self-built handwriting CNN tools")
    commands = parser.add_subparsers(dest="command", required=True)
    inspect = commands.add_parser("inspect-model", help="Random weights; synthetic forward/backward only")
    inspect.add_argument("--classes", type=int, required=True)
    coverage = commands.add_parser("coverage", help="Compare supplied vocabulary against actual class map")
    coverage.add_argument("--vocabulary", type=Path, required=True)
    coverage.add_argument("--class-map", type=Path, required=True)
    convert = commands.add_parser("convert-gnt", help="Convert CASIA-style GNT files to this dataset contract")
    convert.add_argument("--train-root", type=Path, action="append", required=True,
                         help="Repeat for each training-part directory")
    convert.add_argument("--test-root", type=Path, required=True)
    convert.add_argument("--output", type=Path, required=True)
    convert.add_argument("--evidence-ref", required=True)
    convert.add_argument("--permission-ref", required=True)
    convert.add_argument("--allow-kaggle-processing", action="store_true")
    convert.add_argument("--validation-fraction", type=float, default=0.1)
    convert.add_argument("--characters-from", type=Path,
                         help="Optional class map whose characters limit/order the conversion")
    for name in ("validate", "train"):
        command = commands.add_parser(name)
        command.add_argument("--manifest", type=Path, required=True)
        command.add_argument("--root", type=Path, required=True)
        command.add_argument("--class-map", type=Path, required=True)
        command.add_argument("--sources", type=Path, required=True)
        command.add_argument("--platform", choices=("local", "kaggle"), default="local")
        command.add_argument("--minimum-per-class", type=int, default=5,
                             help="Minimum samples/class in each split; not a guarantee of model quality")
        command.add_argument("--cache-dir", type=Path, help="Reuse a gated snapshot of the cached pixels")
        if name == "train":
            command.add_argument("--resume-from", type=Path, help="Use a specific last.pt checkpoint")
            command.add_argument("--output", type=Path, required=True)
            command.add_argument("--device", choices=("cpu", "cuda"), default="cpu")
            command.add_argument("--epochs", type=int, default=30)
            command.add_argument("--batch-size", type=int, default=64)
    args = parser.parse_args()
    if args.command == "inspect-model":
        import torch
        from .model import ARCHITECTURE_VERSION, HanziCNN
        torch.set_num_threads(2)
        model = HanziCNN(args.classes)
        logits = model(torch.zeros(2, 1, 64, 64))
        torch.nn.functional.cross_entropy(logits, torch.tensor([0, args.classes - 1])).backward()
        result = {"status": "SYNTHETIC_SHAPE_AND_GRADIENT_CHECK_ONLY_NOT_TRAINED",
                  "architecture": ARCHITECTURE_VERSION, "output_shape": list(logits.shape),
                  "parameters": sum(p.numel() for p in model.parameters()),
                  "torch": str(torch.__version__), "cuda_available": torch.cuda.is_available(),
                  "accuracy": None, "published": False}
    elif args.command == "coverage":
        from .coverage import coverage_report
        from .data import load_classes
        result = coverage_report(args.vocabulary, load_classes(args.class_map, require_frozen=False))
    elif args.command == "convert-gnt":
        from .gnt import convert_gnt_dataset
        result = convert_gnt_dataset(
            train_roots=args.train_root, test_root=args.test_root, output=args.output,
            evidence_ref=args.evidence_ref, permission_ref=args.permission_ref,
            kaggle_processing_allowed=args.allow_kaggle_processing,
            validation_fraction=args.validation_fraction, characters_from=args.characters_from)
    else:
        options = {"platform": args.platform, "minimum_per_class": args.minimum_per_class}
        cache_path = None
        gate_reused = False
        if args.cache_dir is None:
            from .data import validate_dataset
            data = validate_dataset(args.manifest, args.root, args.class_map, args.sources, **options)
        else:
            from .cache import prepare_cached_dataset
            data, cache_path, gate_reused = prepare_cached_dataset(
                args.manifest, args.root, args.class_map, args.sources, args.cache_dir, **options
            )
        if args.command == "validate":
            result = {**data.summary(), "gate_reused": gate_reused}
        else:
            from .cache import load_cache
            from .training import TrainConfig, train
            local_checkpoint = args.output / "last.pt"
            resume = args.resume_from or (local_checkpoint if local_checkpoint.is_file() else None)
            pixels = load_cache(cache_path, data, in_memory=False) if cache_path is not None else None
            result = train(data, args.output, TrainConfig(epochs=args.epochs, batch_size=args.batch_size),
                           device_name=args.device, resume_from=resume, cache=pixels)
            result["gate_reused"] = gate_reused
    print(json.dumps(result, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
