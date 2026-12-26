"""Deterministic multi-view inference with the registered ONNX weights."""
from collections.abc import Callable

import numpy as np
from PIL import Image, ImageFilter


def _pixels(image: Image.Image) -> np.ndarray:
    return np.asarray(image, dtype=np.float32)[None] / 255


def robust_logits(ink: np.ndarray, infer: Callable[[np.ndarray], np.ndarray]) -> np.ndarray:
    """Average logits over small center, rotation, width and scale variations.

    The original centered sample carries the largest weight. Each view uses
    the same frozen classes and classifier; no weights are modified.
    """
    image = Image.fromarray(np.rint(ink[0] * 255).astype(np.uint8))
    center = infer(ink)
    shifts = [np.roll(ink, step, axis=axis) for axis in (-1, -2) for step in (-2, 2)]
    rotations = [
        _pixels(image.rotate(angle, Image.Resampling.BILINEAR, fillcolor=0))
        for angle in (-6, 6)
    ]
    widths = [
        _pixels(image.filter(ImageFilter.MinFilter(3))),
        _pixels(image.filter(ImageFilter.MaxFilter(3))),
    ]
    scales = [
        _pixels(image.transform(
            image.size,
            Image.Transform.AFFINE,
            (scale, 0, 32 * (1 - scale), 0, scale, 32 * (1 - scale)),
            Image.Resampling.BILINEAR,
            fillcolor=0,
        ))
        for scale in (0.9, 1.1)
    ]
    result = 0.4 * center
    for weight, views in ((0.2, shifts), (0.15, rotations), (0.15, widths), (0.1, scales)):
        result += weight * np.mean([infer(view) for view in views], axis=0)
    return result
