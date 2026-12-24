#!/usr/bin/env python3
"""Draw the wear map of the effects: three grey masks that decide where a shape breaks first.

    python tools/build_effect_textures.py

Red holds long fibres for blades and wind, green round lumps for smoke and flames, and blue
the borders of cells for cracks. All three repeat at the edges. The same seed gives the same
file. Needs numpy and Pillow.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image

SIZE = 256
SEED = 20
TARGET = Path(__file__).resolve().parents[1] / "assets/effects/wear.png"


def value_noise(chance: np.random.Generator, across: int, down: int) -> np.ndarray:
    """Smooth noise with this many cells in x and y that repeats at the edges."""
    grid = chance.random((down, across))
    x = np.arange(SIZE) * across / SIZE
    y = np.arange(SIZE) * down / SIZE
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = x - x0, y - y0
    fx, fy = fx * fx * (3 - 2 * fx), (fy * fy * (3 - 2 * fy))[:, None]
    x1, y1 = (x0 + 1) % across, (y0 + 1) % down
    top = grid[np.ix_(y0, x0)] * (1 - fx) + grid[np.ix_(y0, x1)] * fx
    low = grid[np.ix_(y1, x0)] * (1 - fx) + grid[np.ix_(y1, x1)] * fx
    return top * (1 - fy) + low * fy


def cells(chance: np.random.Generator, count: int) -> tuple[np.ndarray, np.ndarray]:
    """Distance to the nearest and the second nearest of the points of a repeating grid."""
    points = (np.stack(np.meshgrid(range(count), range(count)), -1) + chance.random((count, count, 2))) / count
    points = points.reshape(-1, 2)
    y, x = np.mgrid[0:SIZE, 0:SIZE] / SIZE
    near = np.full((SIZE, SIZE), 9.0)
    second = near.copy()
    for px, py in points:
        dx = np.abs(x - px)
        dy = np.abs(y - py)
        away = np.hypot(np.minimum(dx, 1 - dx), np.minimum(dy, 1 - dy)) * count
        second = np.where(away < near, near, np.minimum(second, away))
        near = np.minimum(near, away)
    return near, second


def even(mask: np.ndarray) -> np.ndarray:
    """Every value covers the same area, so a moving threshold wears a shape away evenly."""
    ranks = np.empty(mask.size)
    ranks[np.argsort(mask, axis=None, kind="stable")] = np.linspace(0.0, 1.0, mask.size)
    return ranks.reshape(mask.shape)


def main() -> None:
    chance = np.random.default_rng(SEED)
    fibres = value_noise(chance, 3, 24) * 0.55 + value_noise(chance, 6, 64) * 0.3 + value_noise(chance, 16, 32) * 0.15
    near, _ = cells(chance, 5)
    small, _ = cells(chance, 11)
    lumps = (1 - near) * 0.65 + (1 - small) * 0.35
    first, second = cells(chance, 7)
    cracks = np.clip((second - first) * 1.6, 0.0, 1.0)
    picture = np.stack([even(fibres), even(lumps), cracks], -1)
    TARGET.parent.mkdir(parents=True, exist_ok=True)
    Image.fromarray((picture * 255 + 0.5).astype(np.uint8), "RGB").save(TARGET, optimize=True)
    print(f"{TARGET.name}: {TARGET.stat().st_size // 1024} KB")


if __name__ == "__main__":
    main()
