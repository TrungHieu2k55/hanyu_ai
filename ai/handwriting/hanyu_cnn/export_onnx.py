
"""Export a verified handwriting checkpoint for FastAPI's single-image inference."""

import argparse
import json
from collections.abc import Iterable
from pathlib import Path
from tempfile import TemporaryDirectory

import numpy as np
import torch
from PIL import Image, ImageDraw

from .data import digest, load_classes
from .model import ARCHITECTURE_VERSION, CenterShiftEnsemble, HanziCNN
from .preprocess import PreprocessConfig, preprocess

INPUT_NAME = "ink"
OUTPUT_NAME = "logits"
ONNX_OPSET = 17
RTOL = 1e-4
ATOL = 5e-4
MAX_BACKEND_BYTES = 64 * 1024 * 1024


def _load_model(checkpoint_path: Path, class_map_path: Path):
    classes = load_classes(class_map_path)
    if len(classes) < 3:
        raise ValueError("The recognition API requires at least three class labels")

    checksum = digest(class_map_path)
    checkpoint = torch.load(checkpoint_path, map_location="cpu", weights_only=True)
    meta = checkpoint["metadata"]
    config = PreprocessConfig()
    if meta["architecture"] != ARCHITECTURE_VERSION:
        raise ValueError("The checkpoint architecture does not match the handwriting model")
    if meta["classes"] != classes or meta["data"]["class_map_sha256"] != checksum:
        raise ValueError("The class map order or checksum differs from the checkpoint")
    if meta["preprocess"] != config.to_dict():
        raise ValueError("The checkpoint preprocessing differs from FastAPI's current defaults")

    model = HanziCNN(len(classes)).eval()
    model.load_state_dict(checkpoint["model_state_dict"], strict=True)
    return model, config, len(classes), checkpoint["epoch"], checksum


def _synthetic_samples(config: PreprocessConfig):
    size = (120, 120)
    grayscale = Image.new("L", size, 255)
    ImageDraw.Draw(grayscale).line((24, 24, 93, 93), fill=0, width=7)
    rgb = Image.new("RGB", size, "white")
    ImageDraw.Draw(rgb).rectangle((30, 24, 90, 96), outline="black", width=8)
    transparent = Image.new("RGBA", size)
    drawing = ImageDraw.Draw(transparent)
    drawing.line((26, 52, 94, 52), fill=(0, 0, 0, 255), width=6)
    drawing.line((60, 23, 60, 97), fill=(0, 0, 0, 255), width=6)
    return [preprocess(image, config) for image in (grayscale, rgb, transparent)]


def export_checkpoint(
    checkpoint_path: Path,
    class_map_path: Path,
    output_path: Path,
    *,
    sample_paths: Iterable[Path] = (),
    center_shifts: bool = False,
) -> dict:
    """Write ONNX only after CPU parity passes. Samples are for parity, not accuracy."""
    import onnx
    import onnxruntime

    if output_path.suffix.lower() != ".onnx":
        raise ValueError("The model output path must end in .onnx")
    if output_path.exists():
        raise FileExistsError(f"Choose a new ONNX output path: {output_path}")

    model, config, class_count, epoch, class_map_sha256 = _load_model(
        checkpoint_path, class_map_path
    )
    if center_shifts:
        model = CenterShiftEnsemble(model).eval()
    output_path.parent.mkdir(parents=True, exist_ok=True)
    synthetic = _synthetic_samples(config)
    supplied_count = 0
    max_abs_error = 0.0

    with TemporaryDirectory(prefix=".hanyu-export-", dir=output_path.parent) as stage:
        candidate = Path(stage) / output_path.name
        torch.onnx.export(
            model,
            (torch.from_numpy(synthetic[0][None]),),
            str(candidate),
            input_names=[INPUT_NAME],
            output_names=[OUTPUT_NAME],
            opset_version=ONNX_OPSET,
            dynamo=False,
            external_data=False,
        )
        payload = candidate.read_bytes()
        if len(payload) > MAX_BACKEND_BYTES:
            raise ValueError("Export exceeds FastAPI's 64 MiB ONNX artifact limit")
        onnx.checker.check_model(onnx.load_model_from_string(payload))
        options = onnxruntime.SessionOptions()
        options.intra_op_num_threads = 1
        session = onnxruntime.InferenceSession(
            payload,
            sess_options=options,
            providers=["CPUExecutionProvider"],
        )

        def compare(ink: np.ndarray, sample: str) -> float:
            input_array = ink[None]
            with torch.inference_mode():
                expected = model(torch.from_numpy(input_array)).numpy()
            actual = session.run([OUTPUT_NAME], {INPUT_NAME: input_array})[0]
            if actual.shape != (1, class_count) or expected.shape != actual.shape:
                raise ValueError(f"Unexpected logit shape for {sample}: {actual.shape}")
            if not np.isfinite(expected).all() or not np.isfinite(actual).all():
                raise ValueError(f"Non-finite logits for {sample}")
            np.testing.assert_allclose(actual, expected, rtol=RTOL, atol=ATOL, err_msg=sample)
            actual_top3 = np.argsort(-actual[0], kind="stable")[:3]
            expected_top3 = np.argsort(-expected[0], kind="stable")[:3]
            np.testing.assert_array_equal(actual_top3, expected_top3, err_msg=sample)
            return float(np.max(np.abs(actual - expected)))

        for index, ink in enumerate(synthetic, 1):
            max_abs_error = max(max_abs_error, compare(ink, f"synthetic image {index}"))
        for path in sample_paths:
            with Image.open(path) as image:
                ink = preprocess(image, config)
            max_abs_error = max(max_abs_error, compare(ink, path.name))
            supplied_count += 1

        if output_path.exists():
            raise FileExistsError(f"Choose a new ONNX output path: {output_path}")
        candidate.rename(output_path)

    return {
        "output": str(output_path.resolve()),
        "sha256": digest(output_path),
        "class_map_sha256": class_map_sha256,
        "checkpoint_epoch": epoch,
        "inference_variant": "center-shifts" if center_shifts else "single-pass",
        "class_count": class_count,
        "preprocess_version": config.version,
        "input_shape": [1, 1, config.size, config.size],
        "output_shape": [1, class_count],
        "opset": ONNX_OPSET,
        "parity": {
            "synthetic_images": len(synthetic),
            "sample_images": supplied_count,
            "max_absolute_logit_error": max_abs_error,
            "ordered_top3_match": True,
        },
    }


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--checkpoint", required=True, type=Path)
    parser.add_argument("--class-map", required=True, type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument(
        "--sample", action="append", default=[], type=Path,
        help="Image to include in parity checks. Repeat for multiple inputs.",
    )
    parser.add_argument("--center-shifts", action="store_true", help="Export candidate with shifted-input averaging.")
    args = parser.parse_args()
    report = export_checkpoint(
        args.checkpoint, args.class_map, args.output,
        sample_paths=args.sample, center_shifts=args.center_shifts,
    )
    print(json.dumps(report, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
