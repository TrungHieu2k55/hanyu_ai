"""Conservative geometric rejection for common non-Hanzi doodles.

This guard is specific to closed round outlines and five-point stars. It is
not a calibrated general OOD detector; it leaves uncertain ink to the CNN.
"""
from enum import Enum

import numpy as np


class Doodle(str, Enum):
    ROUND = "round"
    STAR = "star"


def _enclosed_fraction(mask: np.ndarray, area: int) -> float:
    """Measure empty pixels enclosed by connected ink, ignoring the background."""
    height, width = mask.shape
    seen = np.zeros_like(mask, dtype=bool)
    stack = [(0, x) for x in range(width)] + [(height - 1, x) for x in range(width)]
    stack += [(y, 0) for y in range(height)] + [(y, width - 1) for y in range(height)]
    while stack:
        y, x = stack.pop()
        if not (0 <= y < height and 0 <= x < width) or seen[y, x] or mask[y, x]:
            continue
        seen[y, x] = True
        stack.extend(((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)))
    return np.count_nonzero(~mask & ~seen) / area


def _star_cells(mask: np.ndarray) -> tuple[float, int]:
    """Share of the box taken by the closed middle cell, and all closed cells.

    Five crossing lines close off a wide middle cell and small cells around it.
    """
    ys, xs = np.nonzero(mask)
    box = mask[ys.min() : ys.max() + 1, xs.min() : xs.max() + 1]
    height, width = box.shape
    middle_y, middle_x = (height - 1) // 2, (width - 1) // 2
    seen = box.copy()
    closed = middle = 0
    for start in zip(*np.nonzero(~box)):
        if seen[start]:
            continue
        seen[start] = True
        stack, size, is_open, is_middle = [start], 0, False, False
        while stack:
            y, x = stack.pop()
            size += 1
            is_middle |= abs(y - middle_y) <= 6 and abs(x - middle_x) <= 6
            for cell in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if not (0 <= cell[0] < height and 0 <= cell[1] < width):
                    is_open = True
                elif not seen[cell]:
                    seen[cell] = True
                    stack.append(cell)
        if not is_open and size >= 3:
            closed += 1
            if is_middle:
                middle = max(middle, size)
    return middle / (height * width), closed


def _is_pentagram(x: np.ndarray, y: np.ndarray, mask: np.ndarray) -> bool:
    """Fit the five crossing lines even when the handwritten tips are uneven."""
    points = np.column_stack((x, y))
    radius = np.hypot(x, y)
    angles = np.arctan2(y, x)
    tips = []
    shortest = np.inf
    for _ in range(5):
        i = radius.argmax()
        if radius[i] < 0.6:
            return False
        shortest = min(shortest, radius[i])
        tips.append(i)
        # Suppress the rest of this arm, allowing for a skewed five-point star.
        radius[np.cos(angles - angles[i]) > 0.79] = 0
    tips.sort(key=angles.__getitem__)
    corners = points[tips]
    # Move from the outside of each round pen cap to the middle of the tip.
    corners *= 0.94
    ends = np.roll(corners, -2, axis=0)
    # Require ink all along each diagonal, not just around the outer vertices.
    steps = np.linspace(0, 1, 29)
    samples = corners[:, None] + (ends - corners)[:, None] * steps[None, :, None]
    near, wide = [], []
    distance_to_star = np.full(len(x), np.inf)
    for line in samples:
        dx = line[:, 0, None] - x
        dy = line[:, 1, None] - y
        squared = dx * dx + dy * dy
        np.minimum(distance_to_star, squared.min(axis=0), out=distance_to_star)
        closest = squared.min(axis=1)
        near.append(np.count_nonzero(closest < 0.1 ** 2))
        wide.append(np.count_nonzero(closest < 0.2 ** 2))
    if min(near) < 17:
        return False
    # Reject extra ink outside the five lines (e.g. strokes enclosing a box).
    on_lines = np.mean(distance_to_star < 0.16 ** 2)
    straight = shortest >= 0.68 and sum(near) >= 125 and on_lines > 0.965
    # A crooked star bends away from the straight lines. Accept that only when
    # the tips go all the way round and the lines close off a star's cells.
    around = np.sort(angles[tips])
    widest_gap = np.diff(around, append=around[0] + 2 * np.pi).max()
    crooked = (
        widest_gap < 1.9
        and min(wide) >= 25
        and sum(wide) >= 138
        and on_lines >= 0.87
        and np.mean(distance_to_star < 0.25 ** 2) >= 0.98
    )
    if not (straight or crooked):
        return False
    # Rough 早, 单 or 車 can cover the lines too, but their middle is not open.
    middle, closed = _star_cells(mask)
    return bool((straight and middle >= 0.015) or (middle >= 0.048 and closed >= 4))


def detect_doodle(ink: np.ndarray) -> Doodle | None:
    """Inspect the same 64x64 foreground tensor supplied to the CNN."""
    mask = ink[0] > 0.35
    ys, xs = np.nonzero(mask)
    if len(xs) < 24:
        return None
    width = xs.max() - xs.min() + 1
    height = ys.max() - ys.min() + 1
    if min(width, height) < 12 or min(width, height) / max(width, height) < 0.55:
        return None

    # Normalize each axis so a hand-drawn oval or slightly stretched star
    # can be compared without dependence on canvas dimensions or position.
    x = (xs - (xs.min() + xs.max()) / 2) / (width / 2)
    y = (ys - (ys.min() + ys.max()) / 2) / (height / 2)
    # Thin, asymmetric stars can miss angular bins or lack fivefold symmetry.
    # Test the crossing lines before applying the stricter radial coverage gate.
    if _is_pentagram(x, y, mask):
        return Doodle.STAR
    angles = np.mod(np.arctan2(y, x), 2 * np.pi)
    radius = np.hypot(x, y)
    bins = (angles * 72 / (2 * np.pi)).astype(int) % 72
    outer = np.zeros(72)
    inner = np.full(72, np.inf)
    np.maximum.at(outer, bins, radius)
    np.minimum.at(inner, bins, radius)
    covered = outer > 0
    if np.count_nonzero(covered) < 68:
        return None

    # Fill the few missing angular bins using their circular neighbors.
    indices = np.flatnonzero(covered)
    outer = np.interp(np.arange(72), indices, outer[covered], period=72)
    smooth = (np.roll(outer, 1) + outer + np.roll(outer, -1)) / 3
    radial_variation = np.std(smooth) / np.mean(smooth)
    harmonic = np.abs(np.fft.rfft(smooth - smooth.mean())) / len(smooth)
    inner_radius = np.percentile(inner[covered], 10)

    # A smooth empty-centered ring has little radial variation. A box such
    # as 口 has four corner peaks; 日 and 中 include ink through the center.
    if inner_radius >= 0.55 and radial_variation <= 0.075 and harmonic[4] < 0.045:
        return Doodle.ROUND

    # A five-point star has a dominant fivefold outer contour, including
    # self-intersecting pentagrams. Do not mistake fourfold boxes for stars.
    neighbors = max(harmonic[3], harmonic[4], harmonic[6], harmonic[7], 0.001)
    if (
        # The radial test is for outlines. A central stroke is often a Hanzi.
        radius.min() >= 0.25
        and harmonic[5] >= 0.075
        and harmonic[5] > 1.65 * neighbors
        and radial_variation >= 0.14
        and _enclosed_fraction(mask, width * height) >= 0.06
    ):
        return Doodle.STAR
    return None
