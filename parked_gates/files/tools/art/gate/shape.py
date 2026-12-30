"""Step 1 of the gates: sculpts the hell's gate, the claws along the way to it, splinters of rock and a heap
of skulls.

    python shape.py <work folder> <grid step in m, 0.035 for the real one> [part ...]

Writes <part>_high.npz for each part. The numbers are metres; the gate looks along +z and stands on y = 0.
"""
import sys
import time

import numpy as np
from scipy import ndimage as ndi

from clay import BONE, HORN, STONE, Clay, Cracks, Shape, block, ellipsoid, noise, path, shard, turn

IRON = ("lock", "link")
SKULL_AT = np.array([0.0, 6.35, 0.25])
SKULL_TURN = turn(x=17)      # It looks down at whoever comes.
SKULL_SIZE = 1.18


def skull(clay):
    def put(shape, what='add', once=False, **how):
        shape = shape.placed(SKULL_AT, SKULL_TURN, SKULL_SIZE)
        if once:
            getattr(clay, what)(shape, **how)
        else:
            clay.both(shape, what, **how)

    # Braincase, face and snout.
    put(ellipsoid((0, 0.62, -0.75), (1.28, 0.98, 1.45)), once=True, blend=0.1, kind=BONE)
    put(ellipsoid((0, 0.22, 0.45), (1.16, 0.80, 1.15)), once=True, blend=0.35, kind=BONE)
    put(path([(0, 0.25, 0.8), (0, 0.02, 1.55), (0, -0.28, 2.2), (0, -0.42, 2.5)], [0.80, 0.70, 0.60, 0.42]), once=True, blend=0.30, kind=BONE)
    put(ellipsoid((0.42, -0.45, 1.35), (0.66, 0.48, 1.25), turn(y=10)), blend=0.25, kind=BONE)
    put(path([(0, 0.78, 0.7), (0, 0.55, 1.5), (0, 0.18, 2.3)], [0.30, 0.22, 0.15]), once=True, blend=0.18, kind=BONE)
    # Cheekbones, thin and wide.
    put(path([(0.80, -0.42, 1.25), (1.45, -0.42, 0.95), (1.98, -0.16, 0.25), (1.90, 0.10, -0.55), (1.35, 0.30, -1.10)], [0.30, 0.27, 0.23, 0.22, 0.24]), blend=0.16, kind=BONE)
    put(ellipsoid((1.36, 0.22, -0.30), (0.40, 0.62, 0.62)), 'cut', blend=0.12)
    # Angry brows, and the eyes under them.
    put(ellipsoid((0.80, 0.24, 1.32), (0.56, 0.35, 0.80), turn(z=24) @ turn(y=16)), 'cut', blend=0.07)
    put(path([(0.20, 0.36, 1.62), (0.75, 0.62, 1.42), (1.28, 0.98, 0.95), (1.62, 1.20, 0.35)], [0.24, 0.27, 0.25, 0.12]), blend=0.09, kind=BONE)
    # The nose: a heart upside down.
    put(ellipsoid((0.17, -0.10, 2.62), (0.16, 0.34, 0.55), turn(z=-16)), 'cut', blend=0.04)
    # Crest and spikes over the forehead.
    put(path([(0, 0.75, 1.0), (0, 1.35, 0.45), (0, 1.62, -0.4), (0, 1.35, -1.6)], [0.10, 0.17, 0.18, 0.10]), once=True, blend=0.15, kind=BONE)
    for z, y, tall in ((0.75, 1.10, 0.50), (0.25, 1.45, 0.75), (-0.35, 1.60, 0.95), (-0.95, 1.55, 0.7)):
        put(path([(0, y - 0.2, z), (0, y + tall * 0.55, z - 0.05), (0, y + tall, z - 0.32)], [0.17, 0.10, 0.015]), once=True, blend=0.06, kind=HORN)
    # Upper teeth on the edge of the jaw.
    gum = path([(1.08, -0.70, 0.1), (1.05, -0.78, 1.0), (0.84, -0.84, 1.9), (0.42, -0.84, 2.42), (0.0, -0.80, 2.55)], [0.17, 0.2, 0.2, 0.18, 0.18])
    put(gum, blend=0.12, kind=BONE)
    for x, z, tall, r, back in ((0.13, 2.58, 0.46, 0.095, 0.03), (0.37, 2.50, 0.56, 0.11, 0.04), (0.95, 1.62, 0.66, 0.15, 0.10), (1.03, 1.20, 0.58, 0.14, 0.1), (1.07, 0.80, 0.50, 0.13, 0.1), (1.08, 0.42, 0.42, 0.12, 0.08)):
        put(path([(x, -0.72, z), (x, -0.84 - tall * 0.5, z + 0.03), (x * 0.98, -0.84 - tall, z - back)], [r, r * 0.8, 0.012]), blend=0.035, kind=BONE)
    put(path([(0.70, -0.55, 2.22), (0.76, -1.05, 2.40), (0.76, -1.70, 2.36), (0.66, -2.40, 2.05)], [0.22, 0.245, 0.17, 0.014]), blend=0.05, kind=BONE)
    # Horns.
    put(path([(0.75, 0.95, -0.35), (1.65, 1.35, -0.55), (2.85, 1.50, -0.55), (3.85, 2.15, -0.10), (4.10, 3.35, 0.55), (3.45, 4.45, 1.05)], [0.50, 0.52, 0.45, 0.35, 0.21, 0.018], 420, ridges=24, depth=0.16), blend=0.13, kind=HORN)
    put(path([(1.35, 0.95, 0.35), (1.95, 0.90, 0.75), (2.45, 1.10, 1.35), (2.60, 1.65, 1.85)], [0.23, 0.20, 0.13, 0.012], 200, ridges=12, depth=0.14), blend=0.07, kind=HORN)
    put(path([(1.75, -0.30, 0.45), (2.30, -0.45, 0.85), (2.62, -0.25, 1.45)], [0.17, 0.13, 0.012], 120, ridges=8, depth=0.12), blend=0.07, kind=HORN)


def scar(p):
    """Three claw marks across the brow and one eye, seen from the front: 1 in the middle of a mark, 0 beside it."""
    q = (p - SKULL_AT) @ SKULL_TURN / SKULL_SIZE
    most = np.zeros(len(p), np.float32)
    for i, (x, y, long) in enumerate(((-0.98, 1.06, 1.45), (-0.62, 1.34, 1.95), (-0.18, 1.36, 1.55))):
        along = np.array([0.62, -0.785])
        off = q[:, :2] - [x, y]
        t = np.clip(off @ along / long, 0, 1)
        bend = 0.10 * np.sin(np.pi * t)
        far = np.abs(off @ [along[1], -along[0]] + bend) + 3 * np.abs(off @ along - t * long)
        wide = 0.075 * np.sqrt(np.clip(np.minimum(t * 5, (1 - t) * 2.2), 0, 1)) + 1e-4
        most = np.maximum(most, np.clip(1 - far / wide, 0, 1))
    return most * (q[:, 2] > -0.35)


def pillars(clay):
    rng = np.random.default_rng(5)
    for side in (-1, 1):
        y = -0.9
        while y < 5.6:
            tall = rng.uniform(0.75, 1.25)
            t = np.clip(y / 6.0, 0, 1)
            clay.add(block((side * (2.95 - 0.35 * t) + rng.uniform(-0.09, 0.09), y + tall / 2, -0.35 + rng.uniform(-0.08, 0.08)),
                           ((1.0 - 0.18 * t) * rng.uniform(0.92, 1.06), tall / 2 + 0.03, (1.12 - 0.22 * t) * rng.uniform(0.92, 1.06)),
                           turn(rng.uniform(-3, 3), rng.uniform(-13, 13), rng.uniform(-3, 3)), 0.09), blend=0.03)
            y += tall
    # The arch behind the skull.
    clay.add(path([(-2.65, 4.9, -0.6), (-2.1, 6.1, -0.65), (-0.9, 6.9, -0.7), (0.9, 6.9, -0.7), (2.1, 6.1, -0.65), (2.65, 4.9, -0.6)], [0.85, 0.85, 0.8, 0.8, 0.85, 0.85]), blend=0.25)


def splinters(clay):
    for i, (foot, tip, width) in enumerate((
            ((3.6, -0.9, -0.3), (5.05, 5.6, -0.5), 0.80), ((3.5, -0.9, -1.2), (3.95, 7.6, -1.5), 0.85), ((3.9, -0.9, 0.6), (5.35, 3.4, 1.0), 0.62),
            ((3.2, -0.9, 0.9), (3.95, 2.5, 1.9), 0.50), ((2.4, 3.0, -1.0), (3.2, 9.1, -1.7), 0.62), ((1.5, 5.5, -1.1), (1.9, 9.8, -2.1), 0.55),
            ((4.2, -0.9, -1.2), (5.45, 2.6, -1.9), 0.6))):
        clay.add(shard(foot, tip, width, 5 + i % 2, i), blend=0.03)
        a, b = np.array(foot), np.array(tip)
        a, b = a * [-1, 1, 1] + [0.1 * (i % 3 - 1), 0, 0.15 * (i % 2)], b * [-1, 0.93 + 0.05 * (i % 3), 1] + [0.12, 0, -0.1]
        clay.add(shard(a, b, width * 0.95, 6 - i % 2, i + 20), blend=0.03)


def jaw(clay):
    """The lower jaw lies open on the ground. Its front is broken away, so there is a way in."""
    clay.both(path([(2.35, 0.55, -0.5), (2.45, 0.20, 0.6), (2.30, 0.02, 1.7), (1.95, -0.10, 2.6), (1.70, -0.25, 3.0)], [0.42, 0.40, 0.36, 0.30, 0.16]), blend=0.12, kind=BONE)
    for x, z, tall, r, lean in ((2.12, 2.35, 1.75, 0.24, 0.10), (2.32, 1.65, 0.70, 0.15, 0.06), (2.38, 1.15, 0.62, 0.14, 0.05), (2.40, 0.70, 0.55, 0.13, 0.04)):
        clay.both(path([(x, 0.05, z), (x + lean, tall * 0.55, z + 0.05), (x - lean * 0.8, tall + 0.2, z - lean)], [r, r * 0.85, 0.012]), blend=0.04, kind=BONE)


def hands(clay):
    """The beast crouches behind the gate and holds on to the pillars."""
    for i in range(4):
        y, reach = 4.55 - 0.52 * i, (0.0, 0.22, 0.16, -0.10)[i]
        drop = 0.10 + 0.07 * i
        bones = [(3.75, y + 0.10, -1.15), (4.22, y + 0.14, -0.35), (4.05, y + 0.05, 0.62), (3.42, y - drop, 1.10), (2.66 - reach, y - drop * 2.2, 1.12)]
        clay.both(path(bones[:4], [0.23, 0.21, 0.20, 0.18], 90), blend=0.03, kind=BONE)
        for knuckle, r in ((bones[1], 0.30), (bones[2], 0.285), (bones[3], 0.235)):
            clay.both(ellipsoid(knuckle, (r, r * 0.88, r)), blend=0.09, kind=BONE)
        clay.both(path([bones[3], ((bones[3][0] + bones[4][0]) / 2, y - drop * 1.35, 1.36), bones[4]], [0.20, 0.15, 0.010], 90, ridges=7, depth=0.08), blend=0.04, kind=HORN)
    clay.both(path([(3.75, 5.0, -1.2), (3.95, 3.9, -1.25), (3.80, 2.7, -1.2)], [0.42, 0.50, 0.38]), blend=0.12, kind=BONE)


def steps(clay):
    rng = np.random.default_rng(9)
    for i in range(15):                                  # broken slabs around the way in
        a = np.pi * (0.04 + 0.92 * i / 14) + rng.uniform(-0.06, 0.06)
        r = rng.uniform(3.0, 4.6)
        clay.add(block((np.cos(a) * r, -0.12 + rng.uniform(-0.05, 0.03), 0.4 + np.sin(a) * r * 0.85), (rng.uniform(0.45, 0.85), 0.16, rng.uniform(0.4, 0.75)),
                       turn(rng.uniform(-6, 6), rng.uniform(0, 180), rng.uniform(-6, 6)), 0.04), blend=0.02)
    clay.add(block((0, -0.25, 0.2), (2.6, 0.30, 2.3), turn(y=3), 0.06), blend=0.02)


def small_skull(at, size, rotation):
    """A round skull, as it lies around in places like this."""
    def far(p):
        d = ellipsoid((0, 0.1, -0.05), (0.42, 0.44, 0.52)).far(p)
        d = np.minimum(d, ellipsoid((0, -0.22, 0.22), (0.30, 0.30, 0.28)).far(p) + 0.0)
        q = np.abs(p) * [1, 0, 0] + p * [0, 1, 1]
        d = np.maximum(d, -ellipsoid((0.185, -0.03, 0.44), (0.155, 0.145, 0.26)).far(q))
        d = np.maximum(d, -ellipsoid((0.04, -0.21, 0.5), (0.065, 0.11, 0.16)).far(q))
        teeth = np.maximum(np.abs(p[..., 1] + 0.42) - 0.09, np.maximum(0.03 - np.abs((p[..., 0] / 0.075 + 0.5) % 1 - 0.5) * 0.075, 0.40 - p[..., 2]))
        return np.maximum(d, -teeth)
    return Shape((-0.55, -0.6, -0.6), (0.55, 0.6, 0.6), far).placed(np.asarray(at, float), rotation, size)


def gate(step):
    clay = Clay((-6.0, -0.9, -2.7), (6.0, 12.2, 4.2), step)
    pillars(clay)
    splinters(clay)
    steps(clay)
    jaw(clay)
    hands(clay)
    skull(clay)
    # The way through, cut clean.
    clay.cut(Shape((-1.75, -0.02, -3), (1.75, 5.6, 0.9), lambda p: np.maximum(np.maximum(
        np.hypot(p[..., 0], np.maximum(p[..., 1] - 3.6, 0)) - 1.72, -p[..., 1] + 0.02), p[..., 2] - 0.85)), blend=0.06)
    rng = np.random.default_rng(3)
    for i, (x, y, z, size) in enumerate(((3.05, 0.22, 1.55, 0.62), (3.6, 0.16, 1.95, 0.5), (-3.1, 0.20, 1.6, 0.6), (-3.55, 0.15, 2.05, 0.52), (-2.85, 0.14, 2.35, 0.46), (3.3, 0.14, 2.45, 0.44), (3.2, 0.62, 1.70, 0.5), (-3.3, 0.58, 1.8, 0.48), (4.2, 0.12, 1.7, 0.5), (-4.2, 0.12, 1.75, 0.46))):
        clay.add(small_skull((x, y, z), size * 1.15, turn(rng.uniform(-18, 6), rng.uniform(-28, 28) - x * 7, rng.uniform(-22, 22))), blend=0.015, kind=BONE)
    return clay


def claw(step):
    """One of the ribs that stand along the way."""
    clay = Clay((-1.4, -0.9, -0.8), (1.6, 4.6, 0.8), step)
    clay.add(path([(0.10, -0.8, 0), (0.62, 0.9, 0.02), (0.75, 2.2, 0.0), (0.25, 3.4, -0.05), (-0.85, 4.25, -0.12)], [0.34, 0.33, 0.27, 0.19, 0.012], 260), kind=BONE)
    clay.add(path([(0.62, 1.0, 0), (1.0, 1.35, 0.02), (1.22, 1.95, 0.05)], [0.18, 0.11, 0.012]), blend=0.06, kind=BONE)
    clay.add(path([(0.72, 2.1, 0), (1.02, 2.4, -0.02), (1.15, 2.85, -0.04)], [0.14, 0.09, 0.012]), blend=0.05, kind=BONE)
    for i in range(7):
        a = i * 0.9
        clay.add(shard((np.cos(a) * 0.42 + 0.12, -0.8, np.sin(a) * 0.38), (np.cos(a) * 0.75 + 0.15, 0.22 + 0.12 * (i % 3), np.sin(a) * 0.62), 0.24, 5, 40 + i), blend=0.02)
    return clay


def spire(step):
    clay = Clay((-1.9, -0.9, -1.9), (1.9, 6.6, 1.9), step)
    for i, (foot, tip, width) in enumerate((((0, -0.9, 0), (0.35, 6.4, 0.1), 0.85), ((0.6, -0.9, 0.2), (1.45, 3.9, 0.5), 0.6), ((-0.6, -0.9, 0.3), (-1.4, 3.1, 0.65), 0.55), ((0.1, -0.9, -0.6), (0.1, 4.5, -1.35), 0.6), ((-0.2, -0.9, 0.7), (-0.35, 2.0, 1.55), 0.45), ((0.8, -0.9, -0.5), (1.6, 1.8, -1.1), 0.42))):
        clay.add(shard(foot, tip, width, 5 + i % 2, 60 + i), blend=0.03)
    return clay


def heap(step):
    clay = Clay((-1.3, -0.35, -1.0), (1.3, 1.25, 1.0), step)
    rng = np.random.default_rng(12)
    clay.add(ellipsoid((0, -0.25, 0), (1.1, 0.42, 0.8)), blend=0.02)
    for x, y, z, size in ((-0.62, 0.20, 0.35, 0.62), (0.05, 0.18, 0.50, 0.66), (0.66, 0.18, 0.30, 0.6), (-0.35, 0.22, -0.30, 0.6), (0.40, 0.22, -0.32, 0.62), (-0.28, 0.60, 0.08, 0.58), (0.34, 0.60, 0.05, 0.6), (0.02, 0.96, 0.02, 0.56)):
        clay.add(small_skull((x, y, z), size, turn(rng.uniform(-20, 10), rng.uniform(-45, 45) + (180 if z < 0 else 0), rng.uniform(-20, 20))), blend=0.012, kind=BONE)
    return clay


def lock(step):
    """The iron seal in the middle of the chains: a beast's eye with a claw-shaped keyhole."""
    clay = Clay((-1.0, -1.0, -0.4), (1.0, 1.0, 0.5), step)
    def disc(r, half, y=0.0):
        return Shape((-r, -r, -half), (r, r, half), lambda p: np.maximum(np.hypot(p[..., 0], p[..., 1] - y) - r, np.abs(p[..., 2]) - half))
    clay.add(disc(0.62, 0.13), blend=0.02)
    clay.cut(Shape((-0.5, -0.5, 0.05), (0.5, 0.5, 0.3), lambda p: np.maximum(np.hypot(p[..., 0], p[..., 1]) - 0.47, 0.07 - p[..., 2])), blend=0.03)
    clay.add(ellipsoid((0, 0, 0.02), (0.40, 0.40, 0.20)), blend=0.03)
    for i in range(8):
        a = np.pi * (i + 0.5) / 4
        clay.add(shard((np.cos(a) * 0.55, np.sin(a) * 0.55, 0.0), (np.cos(a) * 0.94, np.sin(a) * 0.94, 0.03), 0.17, 4, 80 + i), blend=0.02)
        clay.add(ellipsoid((np.cos(a + 0.39) * 0.545, np.sin(a + 0.39) * 0.545, 0.14), (0.055, 0.055, 0.05)), blend=0.01)
    clay.cut(ellipsoid((0, 0.0, 0.2), (0.075, 0.27, 0.22)), blend=0.02)
    return clay


def link(step):
    clay = Clay((-0.3, -0.4, -0.12), (0.3, 0.4, 0.12), step * 0.4)
    clay.add(Shape((-0.22, -0.33, -0.08), (0.22, 0.33, 0.08), lambda p: np.hypot(np.hypot(p[..., 0], np.maximum(np.abs(p[..., 1]) - 0.13, 0)) - 0.145, p[..., 2]) - 0.052), kind=STONE)
    return clay


# --- The skin ---------------------------------------------------------------------

class Skin:
    """Everything finer than the shapes: broken faces, cracks, pores, and where fire shows through. shape.py cuts
    the large part of it into the clay; bake.py asks for all of it at every spot of the texture."""
    def __init__(self, part):
        lo, hi = {"gate": ((-6, -1, -3), (6, 12.5, 4.5))}.get(part, ((-2, -1, -2), (2, 7, 2)))
        self.part = part
        self.big = Cracks(lo, hi, 0.95, 1)
        self.small = Cracks(lo, hi, 0.36, 2)

    def heat(self, p):
        """How hot it is there: at the way in, at the foot, and around the eyes and scars."""
        x, y, z = p.T
        if self.part == "gate":
            door = np.hypot(np.maximum(np.abs(x) - 1.7, 0) * 0.8, np.maximum(y - 5.2, 0) * 0.9)
            hot = np.exp(-(door / 1.15) ** 2) * (z < 2.6)
            return np.clip(np.maximum(hot, 0.75 * np.exp(-(np.maximum(y, 0) / 1.1) ** 2)), 0, 1)
        return np.clip(np.exp(-(np.maximum(y - 0.1, 0) / {"spire": 1.5, "claw": 0.7}.get(self.part, 0.3)) ** 2), 0, 1)

    def cells(self, p, kind):
        wobble = np.stack([noise(p, 0.7, s, 2) for s in (31, 32, 33)], -1) * 0.10
        return self.big.at(p + wobble), self.small.at(p + wobble * 0.7)

    def marks(self, p, bone):
        return bone * 0.11 * np.sqrt(scar(p)) if self.part == "gate" else 0.0

    def carve(self, p, kind):
        """How far the surface sinks in at each spot, in metres. Negative comes out."""
        stone, bone, horn = kind.T
        big, small = self.cells(p, kind)
        faces = 0.055 * big[1] + 0.06 * np.clip(big[2] * 0.35, -1, 1) + 0.014 * small[1] + 0.018 * np.clip(small[2] * 0.5, -1, 1)
        crack = 0.085 * np.exp(-(big[0] / 0.032) ** 2)
        pits = noise(p, 0.5, 7, 3)
        dents = 0.045 * np.clip(noise(p, 1.0, 8, 3) - 0.25, 0, 1) + 0.008 * pits
        return stone * (faces + crack) + bone * (dents + 0.05 * np.exp(-(big[0] / 0.022) ** 2) * np.clip(noise(p, 2.2, 9, 1) * 6, 0, 1)) + self.marks(p, bone) + horn * 0.012 * pits


def finish(clay, part):
    """Breaks and wears the surface, less where something is thin, and takes away loose bits."""
    at, p = clay.near(0.30)
    kind = clay.kind[at].astype(np.float32)
    every = max(1, round(0.10 / clay.step))
    deep = -ndi.minimum_filter(clay.d[::every, ::every, ::every], max(3, round(0.9 / (every * clay.step))))
    thick = deep[tuple(np.minimum(i // every, n - 1) for i, n in zip(at, deep.shape))]
    clay.d[at] += Skin(part).carve(p, kind) * np.clip((thick - 0.05) / 0.40, 0.06, 1.0)
    parts, many = ndi.label(clay.d < 0)
    if many > 1:
        sizes = np.bincount(parts.ravel())
        sizes[0] = 0
        loose = (parts > 0) & (parts != sizes.argmax())
        clay.d[ndi.binary_dilation(loose, iterations=2) & (parts != sizes.argmax())] = clay.step


def plain(clay, every):
    """The sculpture without its fine wear and without hollows inside: what the light model is made from."""
    d = np.clip(clay.d, -0.2, 0.2)
    empty, _ = ndi.label(d >= 0)
    d[(empty != empty[0, -1, 0]) & (d >= 0)] = -clay.step
    small = Clay(clay.lo, clay.lo + (np.array(clay.n) // every - 1) * clay.step * every, clay.step * every)
    fine = ndi.gaussian_filter(d, 0.45 * every)[::every, ::every, ::every]
    small.d = fine[tuple(slice(0, n) for n in small.n)].copy()
    return small.mesh()


def main():
    work, step = sys.argv[1], float(sys.argv[2])
    makers = {"gate": gate, "claw": claw, "spire": spire, "heap": heap, "lock": lock, "link": link}
    for part in sys.argv[3:] or makers:
        start = time.time()
        clay = makers[part](step if part == "gate" else step * 0.6)
        v, f = plain(clay, 1 if part in IRON or part == "claw" else 2)
        np.savez(f"{work}/{part}_plain.npz", v=v, f=f)
        if part not in IRON:
            finish(clay, part)
        v, f = clay.mesh()
        i = np.clip(np.round((v - clay.lo) / clay.step).astype(int), 0, np.array(clay.n) - 1)
        np.savez(f"{work}/{part}_high.npz", v=v, f=f, kind=clay.kind[tuple(i.T)].astype(np.float32))
        np.savez(f"{work}/{part}_clay.npz", d=clay.d.astype(np.float16), kind=(clay.kind * 255).astype(np.uint8), lo=clay.lo, step=clay.step)
        print(part, clay.n, len(v), "vertices", round(time.time() - start, 1), "s", flush=True)


if __name__ == "__main__":
    main()
