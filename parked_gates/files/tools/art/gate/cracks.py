"""Step 6 of the gates: cracked ground that repeats without a seam, for the burnt ground at the gates and the
floor of the arena.

    python cracks.py <project folder>

Writes world/art/cracks.png: red is how far the next large crack is, green the next small one, blue a
different value for each piece of ground.
"""
import sys

import numpy as np
from PIL import Image
from scipy.spatial import cKDTree

wide = 512
rng = np.random.default_rng(4)
y, x = np.mgrid[0:wide, 0:wide] / wide


def ripple(seed, waves):
    r = np.random.default_rng(seed)
    total = np.zeros((wide, wide))
    for _ in range(26):
        kx, ky = r.integers(-waves, waves + 1, 2)
        total += r.normal() * np.sin(2 * np.pi * (kx * x + ky * y) + r.uniform(0, 6.28)) / (1 + np.hypot(kx, ky))
    return total / total.std()


def cells(many, seed, bend):
    r = np.random.default_rng(seed)
    side = int(np.sqrt(many))
    grid = np.stack(np.meshgrid(np.arange(side), np.arange(side)), -1).reshape(-1, 2)
    points = (grid + r.uniform(0.08, 0.92, grid.shape)) / side
    around = np.concatenate([points + [i, j] for i in (-1, 0, 1) for j in (-1, 0, 1)])
    p = np.stack([x + bend * ripple(seed + 1, 9), y + bend * ripple(seed + 2, 9)], -1).reshape(-1, 2)
    d, i = cKDTree(around).query(p, k=2, workers=-1)
    a, b = around[i[:, 0]], around[i[:, 1]]
    gap = (d[:, 1] ** 2 - d[:, 0] ** 2) / (2 * np.linalg.norm(a - b, axis=1))
    return gap.reshape(wide, wide) * side, (r.uniform(0, 1, len(points))[i[:, 0] % len(points)]).reshape(wide, wide)


large, value = cells(36, 11, 0.007)
small, _ = cells(256, 21, 0.003)
picture = np.stack([np.clip(large * 2.4, 0, 1), np.clip(small * 2.0, 0, 1), value], -1)
Image.fromarray((picture * 255).astype(np.uint8)).save(sys.argv[1] + "/world/art/cracks.png", optimize=True)
