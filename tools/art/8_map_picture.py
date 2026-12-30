"""Step 8: the pictures of the map screen, made from the island's own pictures.

    python tools/art/8_map_picture.py <project folder>

Writes ui/art/island.png (the painted island with light and shadow on its hills) and
ui/art/island_regions.png (red: number of the region x 32, green: land). Run it after 7_fit_30km.py.
"""
import json
import sys

import numpy as np
from PIL import Image
from scipy import ndimage as nd

project = sys.argv[1] if len(sys.argv) > 1 else "."
world = json.load(open(project + "/data/world_rules.json", encoding="utf8"))
FULL = world["streaming"]["max_height_m_full_scale"]
SEA = world["streaming"]["sea_level"] * FULL
SIZE = world["streaming"]["full_world_size_km"] * 1000.0

raw = np.asarray(Image.open(project + "/world/heightmap_30km.png")).astype(np.float32)
height = (raw[..., 0] + raw[..., 1] * 256.0) / 65535.0 * FULL - SEA
N = height.shape[0]
land = height > 0
ground = np.asarray(Image.open(project + "/world/ground_color_30km.png")).astype(np.float32) / 255
color, hot = ground[..., :3], ground[..., 3]


def step(a, b, x):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


# Light from the upper left, as on every map: once for the big shapes and once for the small ones.
def light(sharp, steepness):
    h = nd.gaussian_filter(np.maximum(height, 0), sharp)
    gy, gx = np.gradient(h, SIZE / N)
    gx, gy = gx * steepness, gy * steepness
    return (gx * 0.55 + gy * 0.62 + 0.62) / np.sqrt(1 + gx * gx + gy * gy) / 0.62


shade = 0.55 * light(6, 3.2) + 0.45 * light(1.0, 1.6)
shade = np.clip(1 + (shade - 1) * 0.85, 0.32, 1.55)
high = step(250, 650, height)
# The bright greens are toned down, so that marks and names stand out.
green = np.clip((color[..., 1] - np.maximum(color[..., 0], color[..., 2])) * 5.0, 0, 1)[..., None] * land[..., None]
grey = color.mean(-1, keepdims=True)
color = color * (1 - green) + (grey + (color - grey) * 0.74) * np.array((0.86, 0.84, 0.90)) * green
picture = color * shade[..., None] * (1.12 + 0.10 * high[..., None])
glow = np.clip(hot, 0, 1)[..., None] * land[..., None]
picture = picture * (1 - glow) + np.array((1.0, 0.42, 0.08)) * glow
# The sea gets darker away from the coast, with a pale line along the beach.
away = nd.distance_transform_edt(~land)
sea = color * (1.05 - 0.45 * step(8, 190, away))[..., None] + 0.16 * np.exp(-((away - 2.0) / 1.7) ** 2)[..., None]
picture = np.where(land[..., None], picture, sea)
picture = np.clip(picture, 0, 1)
Image.fromarray((picture * 255 + 0.5).astype(np.uint8)).save(project + "/ui/art/island.png", optimize=True)

mask = np.asarray(Image.open(project + "/world/biome_mask_30km.png").convert("RGB")).astype(np.int32)
wanted = np.array([[int(world["regions"][r]["mask_color"][i:i + 2], 16) for i in (1, 3, 5)] for r in world["region_order"]])
region = np.argmin(((mask[:, :, None, :] - wanted) ** 2).sum(-1), axis=-1).astype(np.uint8)
is_land = np.asarray(Image.fromarray(land).resize(mask.shape[1::-1], Image.NEAREST))
out = np.zeros(mask.shape, np.uint8)
out[..., 0] = region * 32
out[..., 1] = is_land * 255
Image.fromarray(out).save(project + "/ui/art/island_regions.png", optimize=True)
print("saved", picture.shape, "regions", np.bincount(region.ravel()))
