"""Step 4 of the gates: puts the painted parts together.

    python pack.py <work folder> <width> <project folder>

Writes world/art/gate_color.png, gate_facing.png (which way each spot faces, in the space of the model) and
gate_glow.png (where fire shows through)."""
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as ndi

work, wide, project = sys.argv[1], int(sys.argv[2]), sys.argv[3]
layers = {"color": np.zeros((wide, wide, 3), np.float32), "facing": np.zeros((wide, wide, 3), np.float32), "glow": np.zeros((wide, wide), np.float32)}
known = np.zeros((wide, wide), bool)
for part in ("gate", "claw", "spire", "heap", "lock", "link"):
    z = np.load(f"{work}/bake_{part}.npz")
    at = z["rows"].astype(int), z["cols"].astype(int)
    known[at] = True
    for name, layer in layers.items():
        layer[at] = z[name]
near = ndi.distance_transform_edt(~known, return_distances=False, return_indices=True)   # No dark seams from afar.
layers = {name: layer[tuple(near)] for name, layer in layers.items()}
to_srgb = lambda c: np.where(c <= 0.0031308, c * 12.92, 1.055 * np.maximum(c, 1e-6) ** (1 / 2.4) - 0.055)
save = lambda name, a: Image.fromarray((np.clip(a, 0, 1) * 255 + 0.5).astype(np.uint8)).save(f"{project}/world/art/gate_{name}.png", optimize=True)
save("color", layers["color"])
save("facing", layers["facing"] * 0.5 + 0.5)
half = layers["glow"].reshape(wide // 2, 2, wide // 2, 2).mean((1, 3))
save("glow", half)
print("covered %.0f%%" % (known.mean() * 100))
