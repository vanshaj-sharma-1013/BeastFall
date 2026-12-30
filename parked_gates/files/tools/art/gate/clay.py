"""Sculpting with distance fields: a grid that knows how far every spot is from the surface, shapes to
add to it or cut out of it, and the mesh of the result. Used by shape.py. Only needs numpy and scipy."""
import numpy as np
from scipy.spatial import cKDTree

STONE, BONE, HORN = 0, 1, 2


def turn(x=0.0, y=0.0, z=0.0):
    """Rotation matrix from degrees around x, then y, then z."""
    x, y, z = np.radians([x, y, z])
    rx = np.array([[1, 0, 0], [0, np.cos(x), -np.sin(x)], [0, np.sin(x), np.cos(x)]])
    ry = np.array([[np.cos(y), 0, np.sin(y)], [0, 1, 0], [-np.sin(y), 0, np.cos(y)]])
    rz = np.array([[np.cos(z), -np.sin(z), 0], [np.sin(z), np.cos(z), 0], [0, 0, 1]])
    return rz @ ry @ rx


class Shape:
    """A box around it, and a function from points (n, 3) to distances."""
    def __init__(self, lo, hi, far):
        self.lo, self.hi, self.far = np.asarray(lo, float), np.asarray(hi, float), far

    def mirrored(self):
        flip = np.array([-1.0, 1.0, 1.0])
        return Shape([-self.hi[0], self.lo[1], self.lo[2]], [-self.lo[0], self.hi[1], self.hi[2]], lambda p: self.far(p * flip))

    def placed(self, at, rotation=np.eye(3), size=1.0):
        corners = np.array([[x, y, z] for x in (self.lo[0], self.hi[0]) for y in (self.lo[1], self.hi[1]) for z in (self.lo[2], self.hi[2])])
        corners = corners * size @ rotation.T + at
        return Shape(corners.min(0), corners.max(0), lambda p: self.far((p - at) @ rotation / size) * size)


def ellipsoid(c, r, rotation=np.eye(3)):
    c, r = np.asarray(c, float), np.asarray(r, float)
    def far(p):
        q = (p - c) @ rotation
        a = np.linalg.norm(q / r, axis=-1)
        return a * (a - 1.0) / np.maximum(np.linalg.norm(q / (r * r), axis=-1), 1e-6)
    return Shape(c - r.max(), c + r.max(), far)


def block(c, half, rotation=np.eye(3), edge=0.05):
    c, half = np.asarray(c, float), np.asarray(half, float)
    def far(p):
        q = np.abs((p - c) @ rotation) - (half - edge)
        return np.linalg.norm(np.maximum(q, 0.0), axis=-1) + np.minimum(q.max(-1), 0.0) - edge
    reach = np.linalg.norm(half)
    return Shape(c - reach, c + reach, far)


def path(points, radii, steps=160, ridges=0, depth=0.0, squash=1.0):
    """A bent cone through the points. `ridges` rings along it, cut `depth` of the radius deep."""
    points, radii = np.asarray(points, float), np.asarray(radii, float)
    t = np.linspace(0, len(points) - 1, steps)
    def spline(v):
        v = np.concatenate([[2 * v[0] - v[1]], v, [2 * v[-1] - v[-2]]])
        i = np.minimum(t.astype(int), len(points) - 2)
        f = (t - i).reshape((-1,) + (1,) * (v.ndim - 1))
        a, b, c, d = v[i], v[i + 1], v[i + 2], v[i + 3]
        return 0.5 * (2 * b + (c - a) * f + (2 * a - 5 * b + 4 * c - d) * f ** 2 + (3 * b - a - 3 * c + d) * f ** 3)
    line, r = spline(points), np.maximum(spline(radii), 0.004)
    if ridges:
        along = np.concatenate([[0], np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))])
        saw = (along / along[-1]) ** 0.85 * ridges % 1.0
        r = r * (1.0 + depth * (np.minimum(saw / 0.75, (1 - saw) / 0.25) - 0.6))
    tree = cKDTree(line)
    def far(p):
        shape = p.shape[:-1]
        d, i = tree.query(p.reshape(-1, 3), workers=-1)
        return (d - r[i]).reshape(shape)
    return Shape(line.min(0) - r.max(), line.max(0) + r.max(), far)


def shard(foot, tip, width, sides=5, seed=0, flat=0.75):
    """A splinter of rock with flat faces."""
    rng = np.random.default_rng(seed)
    foot, tip = np.asarray(foot, float), np.asarray(tip, float)
    up = tip - foot
    tall = np.linalg.norm(up)
    up = up / tall
    side = np.cross(up, [0.0, 0.0, 1.0] if abs(up[2]) < 0.8 else [1.0, 0.0, 0.0])
    side /= np.linalg.norm(side)
    other = np.cross(up, side)
    faces = []
    for i in range(sides):
        a = (i + rng.uniform(-0.3, 0.3)) / sides * 2 * np.pi
        w = width * rng.uniform(0.75, 1.1)
        out = side * np.cos(a) + other * np.sin(a) * flat
        out /= np.linalg.norm(out)
        n = out * tall + up * w                       # from the edge at the foot to the tip
        n /= np.linalg.norm(n)
        faces.append((n, n @ tip))
    cut = up * 1.0 + side * rng.uniform(-0.6, 0.6)    # the very tip is broken off
    cut /= np.linalg.norm(cut)
    faces.append((cut, cut @ (tip - up * tall * rng.uniform(0.03, 0.10))))
    faces.append((-up, -up @ foot))
    def far(p):
        d = np.full(p.shape[:-1], -9.0, np.float32)
        for n, h in faces:
            d = np.maximum(d, p @ n - h)
        return d
    reach = width * 1.3
    return Shape(np.minimum(foot, tip) - reach, np.maximum(foot, tip) + reach, far)


class Clay:
    def __init__(self, lo, hi, step):
        self.lo, self.step = np.asarray(lo, float), step
        self.n = tuple(np.ceil((np.asarray(hi, float) - lo) / step).astype(int) + 1)
        self.d = np.full(self.n, 1.0, np.float32)
        self.kind = np.zeros(self.n + (3,), np.float16)   # how much stone, bone, horn
        self.kind[..., 0] = 1

    def _box(self, shape, room):
        a = np.clip(np.floor((shape.lo - room - self.lo) / self.step).astype(int), 0, np.array(self.n) - 1)
        b = np.clip(np.ceil((shape.hi + room - self.lo) / self.step).astype(int) + 1, 1, self.n)
        if (b <= a).any():
            return None, None
        axes = [self.lo[i] + self.step * np.arange(a[i], b[i]) for i in range(3)]
        return tuple(slice(i, j) for i, j in zip(a, b)), np.stack(np.meshgrid(*axes, indexing='ij'), -1).astype(np.float32)

    def add(self, shape, blend=0.08, kind=STONE):
        box, p = self._box(shape, blend + self.step * 3)
        if box is None:
            return
        new, old = shape.far(p).astype(np.float32), self.d[box]
        h = np.clip(0.5 + 0.5 * (old - new) / max(blend, 1e-4), 0, 1)     # 1 where the new shape is
        self.d[box] = old * (1 - h) + new * h - blend * h * (1 - h)
        here = np.zeros(3, np.float32)
        here[kind] = 1
        self.kind[box] = self.kind[box] * (1 - h[..., None]) + here * h[..., None]

    def cut(self, shape, blend=0.05):
        box, p = self._box(shape, blend + self.step * 3)
        if box is None:
            return
        new, old = -shape.far(p).astype(np.float32), self.d[box]
        h = np.clip(0.5 - 0.5 * (old - new) / max(blend, 1e-4), 0, 1)
        self.d[box] = old * (1 - h) + new * h + blend * h * (1 - h)

    def both(self, shape, what='add', **how):
        for one in (shape, shape.mirrored()):
            getattr(self, what)(one, **how)

    def near(self, room):
        """Grid places close to the surface, and where they are."""
        at = np.nonzero(np.abs(self.d) < room)
        return at, (np.stack(at, -1) * self.step + self.lo).astype(np.float32)

    def mesh(self):
        """Surface nets: one vertex in every cell that the surface goes through."""
        d = self.d.copy()
        for axis in range(3):                               # closed at the edge of the block
            for side in (0, -1):
                d[(slice(None),) * axis + (side,)] = np.maximum(d[(slice(None),) * axis + (side,)], self.step)
        inside = d < 0
        count = sum(inside[i:d.shape[0] - 1 + i, j:d.shape[1] - 1 + j, k:d.shape[2] - 1 + k].astype(np.int8)
                    for i in (0, 1) for j in (0, 1) for k in (0, 1))
        cells = np.nonzero((count > 0) & (count < 8))
        c = np.stack(cells, -1)
        total, hits = np.zeros((len(c), 3)), np.zeros(len(c))
        for axis in range(3):
            for u in (0, 1):
                for v in (0, 1):
                    a = c.copy()
                    a[:, (axis + 1) % 3] += u
                    a[:, (axis + 2) % 3] += v
                    b = a.copy()
                    b[:, axis] += 1
                    da, db = d[tuple(a.T)], d[tuple(b.T)]
                    cross = (da < 0) != (db < 0)
                    t = np.where(cross, da / np.where(cross, da - db, 1), 0)
                    place = a.astype(float)
                    place[:, axis] += t
                    total += place * cross[:, None]
                    hits += cross
        v = total / hits[:, None] * self.step + self.lo
        number = np.full(np.array(d.shape) - 1, -1, np.int64)
        number[cells] = np.arange(len(c))
        faces = []
        for axis in range(3):
            u, w = (axis + 1) % 3, (axis + 2) % 3
            low = [slice(None)] * 3
            low[axis] = slice(0, -1)
            high = [slice(None)] * 3
            high[axis] = slice(1, None)
            change = inside[tuple(low)] != inside[tuple(high)]
            e = np.stack(np.nonzero(change), -1)
            e = e[(e[:, u] > 0) & (e[:, w] > 0) & (e[:, u] < d.shape[u] - 1) & (e[:, w] < d.shape[w] - 1)]
            quad = []
            for du, dw in ((-1, -1), (0, -1), (0, 0), (-1, 0)):
                q = e.copy()
                q[:, u] += du
                q[:, w] += dw
                quad.append(number[tuple(q.T)])
            quad = np.stack(quad, -1)
            out = inside[tuple(e.T)]
            quad[~out] = quad[~out][:, ::-1]
            faces.append(quad)
        faces = np.concatenate(faces)
        return v.astype(np.float32), faces[(faces >= 0).all(1)]


def noise(p, size, seed=0, octaves=3):
    """Smooth random values around 0, about -1..1. `size` is how wide the largest bumps are."""
    rng = np.random.default_rng(seed)
    total, weight = np.zeros(len(p), np.float32), 1.0
    for octave in range(octaves):
        table = rng.uniform(-1, 1, (32, 32, 32)).astype(np.float32)
        q = p / size * 2 ** octave + rng.uniform(0, 32, 3).astype(np.float32)
        i = np.floor(q).astype(np.int32)
        f = (q - i).astype(np.float32)
        f = f * f * (3 - 2 * f)
        i &= 31
        j = (i + 1) & 31
        x0, y0, z0, x1, y1, z1 = *i.T, *j.T
        fx, fy, fz = f.T
        a = table[x0, y0, z0] * (1 - fx) + table[x1, y0, z0] * fx
        b = table[x0, y1, z0] * (1 - fx) + table[x1, y1, z0] * fx
        c = table[x0, y0, z1] * (1 - fx) + table[x1, y0, z1] * fx
        e = table[x0, y1, z1] * (1 - fx) + table[x1, y1, z1] * fx
        total += weight * ((a * (1 - fy) + b * fy) * (1 - fz) + (c * (1 - fy) + e * fy) * fz)
        weight *= 0.5
    return total * 1.5


class Cracks:
    """Cells of broken rock: the distance to the edge between two of them, and a value for each cell."""
    def __init__(self, lo, hi, size, seed):
        rng = np.random.default_rng(seed)
        lo, hi = np.asarray(lo, float) - size, np.asarray(hi, float) + size
        many = np.ceil((hi - lo) / size).astype(int)
        grid = np.stack(np.meshgrid(*[np.arange(n) for n in many], indexing='ij'), -1).reshape(-1, 3)
        self.seeds = lo + (grid + rng.uniform(0.05, 0.95, grid.shape)) * size
        self.value = rng.uniform(-1, 1, len(self.seeds)).astype(np.float32)
        self.lean = rng.normal(0, 1, (len(self.seeds), 3)).astype(np.float32)
        self.tree = cKDTree(self.seeds)

    def at(self, p):
        d, i = self.tree.query(p, k=2, workers=-1)
        a, b = self.seeds[i[:, 0]], self.seeds[i[:, 1]]
        gap = (d[:, 1] ** 2 - d[:, 0] ** 2) / np.maximum(2 * np.linalg.norm(a - b, axis=1), 1e-6)
        return gap.astype(np.float32), self.value[i[:, 0]], np.einsum('ij,ij->i', self.lean[i[:, 0]], p - a).astype(np.float32)
