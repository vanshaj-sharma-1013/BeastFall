"""Step 3 of the gates: paints the shared texture of all parts.

    python bake.py <work folder> <width of the texture> [part ...]

Every spot of the light models looks for the real surface of the sculpture, and takes over its colour, which way
it faces, and where fire glows through. Writes bake_<part>.npz; pack.py puts them together into the pictures.
"""
import sys
import time

import numpy as np
from scipy import ndimage as ndi

from clay import noise
from shape import IRON, SKULL_AT, SKULL_SIZE, SKULL_TURN, Skin, scar


def paint_places(low, wide):
    """Which triangle covers each texel, and where in it. Edges are drawn a little wider."""
    uv = low["uv"] * [wide, -wide] + [0, wide]
    owner = np.full((wide, wide), -1, np.int32)
    where = np.zeros((wide, wide, 3), np.float32)
    for spread in (1.0, 0.0):                         # First with a rim, then exactly.
        for t, corners in enumerate(uv):
            a, b, c = corners
            area = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
            if abs(area) < 1e-9:
                continue
            x0, y0 = np.maximum(np.floor(corners.min(0) - 0.5 - spread), 0).astype(int)
            x1, y1 = np.minimum(np.ceil(corners.max(0) + 0.5 + spread), wide - 1).astype(int)
            if x1 < x0 or y1 < y0:
                continue
            x, y = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
            w0 = ((b[0] - x) * (c[1] - y) - (b[1] - y) * (c[0] - x)) / area
            w1 = ((c[0] - x) * (a[1] - y) - (c[1] - y) * (a[0] - x)) / area
            w = np.stack([w0, w1, 1 - w0 - w1], -1)
            room = spread * np.array([np.hypot(*(c - b)), np.hypot(*(a - c)), np.hypot(*(b - a))]) / abs(area) + 1e-4
            hit = (w >= -room).all(-1)
            owner[y0:y1 + 1, x0:x1 + 1][hit] = t
            where[y0:y1 + 1, x0:x1 + 1][hit] = w[hit]
    return owner, where


def main():
    work, wide = sys.argv[1], int(sys.argv[2])
    for part in sys.argv[3:]:
        start = time.time()
        low = np.load(f"{work}/{part}_low.npz")
        z = np.load(f"{work}/{part}_clay.npz")
        d, kinds, lo, step = z["d"].astype(np.float32), z["kind"], z["lo"], float(z["step"])
        owner, where = paint_places(low, wide)
        rows, cols = np.nonzero(owner >= 0)
        t, w = owner[rows, cols], where[rows, cols][..., None]
        p = (low["v"][low["f"][t]] * w).sum(1).astype(np.float32)
        n = (low["n"][low["f"][t]] * w).sum(1)
        n = (n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-6)).astype(np.float32)
        far = lambda q: ndi.map_coordinates(d, ((q - lo) / step).T, order=1, mode="nearest", prefilter=False)

        # Along the normal to the real surface.
        reach = 0.17
        offsets = np.linspace(reach, -reach, 15)
        best, gap = np.zeros(len(p), np.float32), np.full(len(p), 9.0, np.float32)
        before = None
        for i, o in enumerate(offsets):
            now = far(p + n * o)
            if before is not None:
                cross = (before >= 0) & (now < 0)     # From the air into the clay.
                at = offsets[i - 1] + (o - offsets[i - 1]) * before / np.where(cross, before - now, 1)
                closer = cross & (np.abs(at) < gap)
                best[closer], gap[closer] = at[closer], np.abs(at[closer])
            before = now
        p = p + n * best[:, None]

        kind = np.stack([ndi.map_coordinates(kinds[..., i], ((p - lo) / step).T, order=1, mode="nearest", prefilter=False) for i in range(3)], -1).astype(np.float32) / 255
        kind /= np.maximum(kind.sum(1, keepdims=True), 1e-3)
        stone, bone, horn = kind.T
        iron = part in IRON
        skin = Skin(part)

        def fine(q):
            """What is too small for the clay, in metres."""
            grain = 0.0035 * noise(q, 0.16, 21, 3)
            if iron:
                return grain * 1.2
            crack, _, _ = skin.small.at(q + noise(q, 0.4, 34, 2)[:, None] * 0.03)
            chips = 0.012 * np.exp(-(crack / 0.012) ** 2)
            fibre = noise(q * [1.0, 0.35, 1.0], 0.05, 23, 2) * 0.0014
            return stone * (grain * 1.6 - chips) + bone * (grain * 0.8 + fibre - chips * 0.35 * (noise(q, 1.1, 35, 1) > 0.25)) + horn * (grain + fibre * 1.5)

        e, facing = 0.016, []
        for axis in range(3):
            side = np.zeros(3, np.float32)
            side[axis] = e
            facing.append((far(p + side * 1.6) - far(p - side * 1.6)) / 1.6 - (fine(p + side * 0.5) - fine(p - side * 0.5)) / 0.5)
        facing = np.stack(facing, -1)
        long = np.linalg.norm(facing, axis=1, keepdims=True)
        facing = np.where(long > 1e-5, facing / np.maximum(long, 1e-5), n)
        facing = np.where((facing * n).sum(1, keepdims=True) < -0.3, n, facing)

        # How much of the sky it sees: how full the space in front of it is, near and further away.
        solid = (d < 0).astype(np.float32)
        light = np.ones(len(p), np.float32)
        for size, strength in ((0.10, 0.75), (0.30, 0.85), (0.85, 0.75)):
            every = max(1, int(size / step / 2.2))
            soft = ndi.gaussian_filter(solid[::every, ::every, ::every], size / step / every)
            full = ndi.map_coordinates(soft, ((p + n * size - lo) / step / every).T, order=1, mode="nearest", prefilter=False)
            light *= 1 - strength * np.clip((full - 0.16) / 0.5, 0, 1)
        edge = np.clip(-ndi.map_coordinates(ndi.gaussian_filter(solid, 0.05 / step), ((p - lo) / step).T, order=1, mode="nearest", prefilter=False) * 4 + 1.75, 0, 1)

        big, small = skin.cells(p, kind)
        tone, spots = noise(p, 1.6, 41, 3), noise(p, 0.35, 42, 3)
        heat = skin.heat(p)
        mix = lambda a, b, f: np.asarray(a) * (1 - f[:, None]) + np.asarray(b) * f[:, None]
        rock = mix((0.115, 0.108, 0.115), (0.215, 0.198, 0.195), np.clip(0.42 + 0.30 * big[1] + 0.35 * tone, 0, 1))
        rock = mix(rock, (0.36, 0.33, 0.31), 0.55 * edge * np.clip(0.6 + spots, 0, 1))
        rock = mix(rock, (0.10, 0.052, 0.042), 0.55 * heat)
        ivory = mix((0.33, 0.265, 0.19), (0.46, 0.395, 0.30), np.clip(0.5 + 0.6 * tone, 0, 1))
        ivory = mix(ivory, (0.21, 0.145, 0.09), np.clip(0.6 * (1 - light) + 0.6 * np.clip(spots - 0.05, 0, 1), 0, 1))
        ivory = mix(ivory, (0.085, 0.040, 0.028), np.clip((0.60 - light) * 1.7, 0, 1))
        if part == "gate":                            # Soot runs down from the eyes, and the fangs have been used.
            q = (p - SKULL_AT) @ SKULL_TURN / SKULL_SIZE
            streak = 0.5 + 0.9 * noise(np.stack([q[:, 0] * 1.0, q[:, 1] * 0.12, q[:, 2] * 0.2], -1).astype(np.float32), 0.16, 51, 2)
            soot = np.exp(-((np.abs(q[:, 0]) - 0.86) / 0.42) ** 2) * np.clip((0.30 - q[:, 1]) * 4, 0, 1) * np.clip((q[:, 1] + 1.15) * 1.3, 0, 1) * (q[:, 2] > 0.3)
            ivory = mix(ivory, (0.030, 0.020, 0.018), np.clip(soot * streak * 1.25, 0, 0.92))
            fang = np.clip((-1.02 - q[:, 1]) * 0.9, 0, 1) * (q[:, 2] > 1.2)
            ivory = mix(ivory, (0.120, 0.016, 0.012), np.clip(fang * (0.75 + 0.6 * streak), 0, 0.9))
        ivory = mix(ivory, (0.075, 0.034, 0.024), 0.70 * np.clip(heat * 1.2 - 0.25, 0, 1))
        black = mix((0.085, 0.066, 0.058), (0.235, 0.185, 0.150), np.clip(0.25 + 0.9 * edge * (0.6 + spots) + 0.3 * tone, 0, 1))
        color = rock * stone[:, None] + ivory * bone[:, None] + black * horn[:, None]
        glow = np.zeros(len(p), np.float32)
        if iron:
            color = mix((0.115, 0.108, 0.108), (0.33, 0.30, 0.28), np.clip(edge * (0.7 + 0.5 * spots), 0, 1))
            color = mix(color, (0.23, 0.095, 0.045), np.clip(1.5 * noise(p, 0.5, 43, 3) - 0.1, 0, 0.8))
            if part == "lock":
                glow = np.clip(1.4 - np.hypot(p[:, 0] / 0.085, p[:, 1] / 0.29) , 0, 1) ** 0.5 * (p[:, 2] > 0.02)
        else:
            # Fire in the cracks where it is hot, wider the hotter it is.
            crack = np.exp(-(big[0] / (0.010 + 0.030 * heat)) ** 2) * stone + 0.7 * np.exp(-(small[0] / (0.003 + 0.010 * heat)) ** 2) * stone * (heat > 0.45)
            glow = np.clip(crack * np.clip(heat * 1.7 - 0.22 + 0.25 * noise(p, 1.3, 44, 2), 0, 1), 0, 1)
            if part == "gate":
                q = (p - SKULL_AT) @ SKULL_TURN / SKULL_SIZE
                eye = np.linalg.norm((np.abs(q) * [1, 0, 0] + q * [0, 1, 1] - [0.78, 0.22, 0.78]) / [0.42, 0.30, 0.50], axis=1)
                nose = np.linalg.norm((np.abs(q) * [1, 0, 0] + q * [0, 1, 1] - [0.17, -0.10, 1.95]) / [0.16, 0.30, 0.40], axis=1)
                glow = np.maximum(glow, bone * np.clip(1.6 - eye * 1.05, 0, 1))
                glow = np.maximum(glow, bone * 0.7 * np.clip(1.35 - nose, 0, 1))
                glow = np.maximum(glow, bone * np.clip(scar(p) * 1.9 - 0.75, 0, 1))
        color = color * (0.30 + 0.70 * light)[:, None]
        np.savez(f"{work}/bake_{part}.npz", rows=rows.astype(np.int16), cols=cols.astype(np.int16), color=np.clip(color, 0, 1).astype(np.float16), facing=facing.astype(np.float16), glow=glow.astype(np.float16), light=light.astype(np.float16))
        print(part, len(p), "texels, surface found for %.1f%%" % (100 * (gap < 9).mean()), round(time.time() - start, 1), "s", flush=True)


if __name__ == "__main__":
    main()
