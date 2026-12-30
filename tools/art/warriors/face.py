"""Building blocks for faces: canvases that look at the head from any side, the outline of an eye, shaping and painting.
All lengths are millimetres; x is the warrior's left, y up, z its front."""
import numpy as np, cv2
from scipy import ndimage as nd
ss = lambda e0, e1, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - e0) / (e1 - e0), 0, 1))
G = lambda x, s: np.exp(-.5 * (np.asarray(x, float) / s) ** 2)
unit = lambda v: np.asarray(v, float) / np.linalg.norm(v)
def mix(c, col, m): m = np.asarray(m, float)[..., None]; return c * (1 - m) + np.asarray(col, float) * m

class Canvas:
    """A picture plane at `o`, seen from the direction `n`. a runs to the right of the picture (outwards for eyes), b up."""
    def __init__(s, o, n, half=(45, 38), K=8, side=1, up=(0, 1, 0)):
        s.o = np.array(o, float); s.n = unit(n); r = unit(np.cross(up, s.n)); s.u = np.cross(s.n, r); s.r = r * side; s.side = side; s.K = K; s.half = half
        s.W, s.H = int(2 * half[0] * K), int(2 * half[1] * K); s.a, s.b = np.meshgrid(-half[0] + (np.arange(s.W) + .5) / K, half[1] - (np.arange(s.H) + .5) / K)
    def local(s, p): q = np.asarray(p, float) - s.o; return q @ s.r, q @ s.u, q @ s.n
    def world(s, a, b, c): return s.o + np.asarray(a)[..., None] * s.r + np.asarray(b)[..., None] * s.u + np.asarray(c)[..., None] * s.n
    def take(s, splats, front=60, back=60):
        """The original file seen from here."""
        X = s.world(s.a, s.b, np.zeros_like(s.a)).reshape(-1, 3) / 1000; c, cov, dep = splats.look(X, np.broadcast_to(s.n, X.shape), front / 1000, back / 1000); s.img = c.reshape(s.H, s.W, 3).astype(float); s.cover = cov.reshape(s.H, s.W); s.depth = dep.reshape(s.H, s.W) * 1000; return s
    def sample(s, m, a, b, fill=0.0):
        y, x = (s.half[1] - b) * s.K - .5, (a + s.half[0]) * s.K - .5
        if m.ndim == 2: return nd.map_coordinates(m, [y, x], order=1, mode="constant", cval=fill)
        return np.stack([nd.map_coordinates(m[..., i], [y, x], order=1, mode="nearest") for i in range(m.shape[-1])], -1)

def almond(cv, inn, out, up, lo):
    """Outline of an eye. inn/out: corners (a, b). up/lo: (height, where the arch peaks 0..1, how full it is).
    Returns the distance to the outline (inside is positive), the upper and lower edge, and the way from corner to corner."""
    s = np.clip((cv.a - inn[0]) / (out[0] - inn[0]), 0, 1); line = inn[1] + (out[1] - inn[1]) * s; arch = lambda h, p, q: h * np.maximum(np.sin(np.pi * s ** (np.log(.5) / np.log(p))), 0) ** q
    t, l = line + arch(*up), line - arch(*lo); m = ((cv.b < t) & (cv.b > l) & (cv.a > inn[0]) & (cv.a < out[0])).astype(np.uint8)
    d = cv2.distanceTransform(m, cv2.DIST_L2, 5) - cv2.distanceTransform(1 - m, cv2.DIST_L2, 5); return nd.gaussian_filter(d / cv.K, .25 * cv.K), t, l, s

def clear(c, mask, sig, soft=2.0, K=8):
    """Takes out what is under the mask and lets the colours around it flow in."""
    keep = 1 - np.clip(mask, 0, 1); q = 4; small = lambda x: cv2.resize(x, None, fx=1 / q, fy=1 / q, interpolation=cv2.INTER_AREA); k = small(keep); f = None
    for sg in (sig, sig * 2.5, sig * 6):
        w = nd.gaussian_filter(k, sg * K / q) ; v = np.stack([nd.gaussian_filter(small(c[..., i]) * k, sg * K / q) for i in range(3)], -1); est = v / np.maximum(w, 1e-6)[..., None]; g = np.clip(w / .08, 0, 1)[..., None]
        f = est if f is None else f * fw + est * (1 - fw); fw = np.maximum(g, 0) if sg == sig else np.maximum(fw, g)
        if sg == sig: f = est * g + np.zeros_like(est); fw = g
    f = nd.gaussian_filter(f, (sig * .4 * K / q, sig * .4 * K / q, 0)); f = cv2.resize(f, (c.shape[1], c.shape[0]), interpolation=cv2.INTER_CUBIC); m = np.maximum(nd.gaussian_filter(np.clip(mask, 0, 1), soft * K / 2), np.clip(mask, 0, 1))[..., None]
    return c * (1 - m) + f * m

def strands(cv, da, db, seed=1, long=7.0, thin=.45):
    """Fine hair: noise smeared along the direction (da, db). About -2..2."""
    rng = np.random.default_rng(seed); n = nd.gaussian_filter(rng.standard_normal((cv.H, cv.W)), thin * cv.K * .5); L = np.hypot(da, db) + 1e-9; da, db = da / L, db / L; yy, xx = np.mgrid[0:cv.H, 0:cv.W].astype(float); f = np.zeros_like(n); N = 11
    for t in np.linspace(-long / 2, long / 2, N): f += cv2.remap(n.astype(np.float32), (xx + da * t * cv.K).astype(np.float32), (yy - db * t * cv.K).astype(np.float32), cv2.INTER_LINEAR, borderMode=cv2.BORDER_REFLECT) * (1 - .8 * abs(t) / (long / 2))
    return f / f.std()

def paint_eye(cv, c, E):
    """Paints one eye over the colours c. E: see the warriors' settings."""
    e, up, lo, s = cv.e, cv.up, cv.lo, cv.s; a, b = cv.a, cv.b; q = 1.0 / cv.K; light = cv.side * E.get("light", -1)
    d = np.clip(-e, 0, 99); above = b > (up + lo) / 2
    for col, amount, reach, where in E.get("shade", ()):       # soft shade or light around the lids
        w = {"all": 1.0, "up": ss(-2, 3, b - (up + lo) / 2), "low": ss(2, -3, b - (up + lo) / 2), "in": ss(4, -8, a), "out": ss(-4, 8, a)}[where]; c = mix(c, col, amount * np.exp(-d / reach) * w)
    for col, amount, at, wide, where in E.get("rims", ()):     # a band at some distance from the lids
        w = {"all": 1.0, "up": ss(-1, 3, b - up), "low": ss(1, -3, b - lo)}[where]; c = mix(c, col, amount * G(d - at, wide) * w * ss(E["inn"][0] - 6, E["inn"][0] + 4, a) * ss(E["out"][0] + 8, E["out"][0] - 4, a))
    ca, cb, R = E["iris"]; x, y = a - ca, b - cb; r = np.hypot(x, y) / R; th = np.arctan2(y, x); inner, mid, outer, ring = [np.array(v, float) for v in E["cols"]]
    ball = np.ones(c.shape) * np.array(E.get("ball", (.16, .10, .07))); ball = mix(ball, np.array(E.get("ball", (.16, .10, .07))) * 1.9, .5 * ss(1.0, 1.5, r) * ss(-6, 2, b - lo - 5))
    fib = .5 + .32 * np.sin(th * 41 + 3 * np.sin(th * 5)) * np.cos(th * 17 + 1.3) + .18 * np.sin(th * 83 + 2 * np.sin(th * 9)); g1, g2 = ss(.25, .62, r)[..., None], ss(.55, .98, r)[..., None]
    iris = (inner * (1 - g1) + mid * g1) * (1 - g2) + outer * g2; iris = iris * (1 + E.get("fibre", .26) * (fib - .5) * ss(.2, .45, r))[..., None]
    iris = iris * (1 + .42 * ss(.35, -.9, y / R) * ss(.15, .6, r) - .22 * ss(.1, .9, y / R))[..., None]; iris = mix(iris, ring, .95 * ss(.80, .97, r)); m = ss(1 + .5 * q / R * 2, 1 - .5 * q / R * 2, r); ball = ball * (1 - m[..., None]) + iris * m[..., None]
    kind = E["pupil"]
    if kind[0] == "round": pd = kind[1] - np.hypot(x, y)
    elif kind[0] == "slit": pd = np.minimum(kind[1] * np.clip(1 - (y / kind[2]) ** 2, 0, 1) ** .75 - np.abs(x), (kind[2] - np.abs(y)) * .6)
    else: ex = np.maximum(np.abs(x) - (kind[1] - kind[2]), 0); pd = kind[2] - np.hypot(ex, y * (1 - .12 * ss(0, kind[1], np.abs(x))))
    ball = mix(ball, np.array(ring) * .5, .55 * ss(-R * .12, 0, pd)); ball = mix(ball, (.012, .010, .012), ss(-.3, .3, pd))
    ball = ball * (1 - E.get("lidshade", .62) * np.exp(-np.clip(up - b, 0, 99) / (.20 * (E["up"][0] + E["lo"][0]) + 1)))[..., None] * (1 - .35 * ss(2.5, 0, e))[..., None]
    k = R / 13.8; ha, hb = E.get("glint", (-.36, .38)); hx, hy = x - light * -ha * R, y - hb * R
    ball = mix(ball, (1, 1, .98), .97 * ss(1.12, .84, np.hypot(hx / (2.9 * k), hy / (3.3 * k)))); ball = mix(ball, (1, .97, .88), .50 * ss(1.3, .4, np.hypot((x - light * ha * R * 1.05) / (1.9 * k), (y + hb * R * 1.15) / (1.6 * k))))
    Em = ss(-.28, .30, e)[..., None]; c = c * (1 - Em) + ball * Em
    # The rim of the lids: wide and dark above, thin below, drawn out a little at both corners.
    ink, wu, wl = E["rim"]; inn, out = E["inn"], E["out"]; wide = np.where(above, wu * (.35 + .65 * ss(0, .45, s)), wl * (.5 + .5 * np.sin(np.pi * s))); rim = ss(-.5, .1, e + wide) * ss(E.get("over", .7) + .4, E.get("over", .7) - .3, e)
    tin, tout = E.get("tails", (7, 6)); w1 = np.clip((a - (inn[0] - tin)) / tin, 0, 1) * (a <= inn[0] + 1); l1 = inn[1] + E.get("tear", .45) * (a - inn[0]); w2 = np.clip((out[0] + tout - a) / tout, 0, 1) * (a >= out[0] - 1); l2 = out[1] + E.get("wing", .3) * (a - out[0])
    tail = np.maximum(ss(1.5 * w1 + .3, 1.2 * w1 - .3, np.abs(b - l1)) * ss(0, .25, w1), ss(wu * .75 * w2 + .3, wu * .6 * w2 - .3, np.abs(b - l2 - wu * .25)) * ss(0, .2, w2)); ink_m = nd.gaussian_filter(np.maximum(rim, tail), .16 * cv.K); c = mix(c, ink, .97 * ink_m)
    c = mix(c, np.array(E.get("wet", (.62, .45, .40))), E.get("wetness", .35) * G(e - .5, .35) * ss(.2, -.6, b - lo - 1.2) * np.sin(np.pi * s))                      # moist lower edge
    return np.clip(c, 0, 1)

# ---- shaping the dense body ------------------------------------------------------------------------------------------
def normals(V, F):
    n = np.zeros_like(V); f = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        for c in range(3): n[:, c] += np.bincount(F[:, k], f[:, c], len(V))
    return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-20)

def refine(V, F, near):
    """Splits every triangle that has a corner in `near` into four, and its neighbours so that nothing gapes."""
    E = np.sort(np.r_[F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]], 1); T = len(F); pick = near[F].any(1); hot = np.r_[pick, pick, pick]; key = E[:, 0].astype(np.int64) * len(V) + E[:, 1]; hk = np.unique(key[hot]); at = np.searchsorted(hk, key); at = np.clip(at, 0, len(hk) - 1); has = hk[at] == key
    mid = (V[hk // len(V)] + V[hk % len(V)]) / 2; idx = np.where(has, len(V) + at, -1).reshape(3, T).T; out = [F[(idx < 0).all(1)]]
    for t in np.nonzero((idx >= 0).any(1))[0]:
        a, b, c = F[t]; ab, bc, ca = idx[t]; n = int(ab >= 0) + int(bc >= 0) + int(ca >= 0)
        if n == 3: out.append([[a, ab, ca], [ab, b, bc], [ca, bc, c], [ab, bc, ca]])
        else:
            poly = [a] + ([ab] if ab >= 0 else []) + [b] + ([bc] if bc >= 0 else []) + [c] + ([ca] if ca >= 0 else [])
            if n == 1: k = next(i for i, p in enumerate(poly) if p >= len(V)); q = poly[k:] + poly[:k]; out.append([[q[0], q[1], q[2]], [q[0], q[2], q[3]]])
            else: k = next(i for i, p in enumerate(poly) if p >= len(V) and poly[(i + 2) % 5] >= len(V)); q = poly[k:] + poly[:k]; out.append([[q[0], q[1], q[2]], [q[0], q[2], q[3]], [q[0], q[3], q[4]]])
    return np.r_[V, mid], np.concatenate([np.asarray(o, dtype=np.int64).reshape(-1, 3) for o in out])

class Shape:
    """The dense body, in mm."""
    def __init__(s, path):
        d = np.load(path); s.d = {k: d[k] for k in d.files}; s.V = d["v"].astype(float) * 1000; s.F = d["f"].astype(np.int64); s.zoom = []
    def split(s, c, r): s.V, s.F = refine(s.V, s.F, np.linalg.norm(s.V - np.array(c, float), axis=1) < r)
    def front(s, cv, reach=60, cell=1.5):
        """Height of the skin over a canvas, seen from its side, as a function of (a, b)."""
        a, b, c = cv.local(s.V); N = normals(s.V, s.F) @ cv.n; m = (np.abs(a) < cv.half[0] + 6) & (np.abs(b) < cv.half[1] + 6) & (np.abs(c) < reach) & (N > .05); W, H = int(2 * cv.half[0] / cell), int(2 * cv.half[1] / cell); i = np.floor((a[m] + cv.half[0]) / cell).astype(int); j = np.floor((cv.half[1] - b[m]) / cell).astype(int); ok = (i >= 0) & (i < W) & (j >= 0) & (j < H)
        h = np.full((H, W), -1e9); np.maximum.at(h, (j[ok], i[ok]), c[m][ok]); bad = h < -1e8; ix = nd.distance_transform_edt(bad, return_distances=False, return_indices=True); h = h[ix[0], ix[1]]; med = nd.median_filter(h, 3); return nd.gaussian_filter(np.where(np.abs(h - med) > 3, med, h), .8)
    def push(s, cv, target, weight, reach=40, behind=.02):
        """Moves the skin seen from the canvas to the height `target` where `weight` says so (both maps over the canvas)."""
        a, b, c = cv.local(s.V); N = normals(s.V, s.F) @ cv.n; near = (np.abs(a) < cv.half[0] - 1) & (np.abs(b) < cv.half[1] - 1) & (np.abs(c) < reach); h0 = cv2.resize(s.front(cv, reach), (cv.W, cv.H), interpolation=cv2.INTER_LINEAR); i = np.nonzero(near)[0]; h = cv.sample(h0, a[i], b[i]); vis = (c[i] > h - 5) & (N[i] > behind); i = i[vis]
        w = cv.sample(weight, a[i], b[i]); t = cv.sample(target, a[i], b[i]); s.V[i] += ((t - c[i]) * w)[:, None] * cv.n; return i
    def relax(s, pick, rounds, amount=.5):
        """Evens out the skin at the picked corners (0..1)."""
        E = np.r_[s.F[:, [0, 1]], s.F[:, [1, 2]], s.F[:, [2, 0]]]; hot = np.nonzero(pick > 0)[0]; m = np.isin(E[:, 0], hot) | np.isin(E[:, 1], hot); E = E[m]; i = np.r_[E[:, 0], E[:, 1]]; j = np.r_[E[:, 1], E[:, 0]]; n = np.bincount(i, minlength=len(s.V))
        for r in range(rounds):
            for k in (amount, -amount * 1.04):
                q = np.stack([np.bincount(i, s.V[j, c], len(s.V)) for c in range(3)], 1); s.V[hot] += (k * pick[hot])[:, None] * (q[hot] / np.maximum(n[hot], 1)[:, None] - s.V[hot])
    def save(s, path):
        d = dict(s.d); d["v"] = (s.V / 1000).astype(np.float32); d["f"] = s.F.astype(np.int32); d["n"] = normals(s.V, s.F).astype(np.float32); d["zoom"] = np.array(s.zoom, float); d.pop("thin", None); np.savez(path, **d)

def eye_canvas(shape, X0, E, side):
    """The canvas of one eye. Its direction may lean to the skin around it; its depth is the skin around the lids."""
    x, y, z = E["at"]; n = np.array(E["n"], float) * [side, 1, 1]; cv = Canvas((X0 + side * x + E.get("shift", {}).get(side, (0, 0))[0], y + E.get("shift", {}).get(side, (0, 0))[1], z), n, E.get("half", (46, 38)), 8, side); cv.e, cv.up, cv.lo, cv.s = almond(cv, E["inn"], E["out"], E["up"], E["lo"]); return cv

def shape_eye(shape, cv, E):
    """An eyeball in its socket with lids around it."""
    h = cv2.resize(shape.front(cv), (cv.W, cv.H), interpolation=cv2.INTER_LINEAR); e = cv.e; keep, far = E.get("blend", (4, 13)); ring = np.exp(-((-e - far) / 3) ** 2); q = 8; sm = lambda x: cv2.resize(x, None, fx=1 / q, fy=1 / q, interpolation=cv2.INTER_AREA); k = sm(((-e > far - 1) & (np.abs(cv.a) < cv.half[0] - 2) & (np.abs(cv.b) < cv.half[1] - 2)).astype(float)); f = 0; tot = 0
    for sg in (4, 9, 20): w = nd.gaussian_filter(k, sg * cv.K / q); v = nd.gaussian_filter(sm(h) * k, sg * cv.K / q); g = np.clip(w / .1, 0, 1) * (1 - tot); f = f + g * v / np.maximum(w, 1e-6); tot = tot + g
    calm = cv2.resize(nd.gaussian_filter(f / np.maximum(tot, 1e-6), 1.5), (cv.W, cv.H), interpolation=cv2.INTER_CUBIC); skin = calm + (h - calm) * ss(keep, far, -e)        # the skin without the old eye
    ca, cb = E.get("ball_at", ((E["inn"][0] + E["out"][0]) / 2, (E["inn"][1] + E["out"][1]) / 2 + (E["up"][0] - E["lo"][0]) / 2)); R = E["R"]; rim = (e > -2.5) & (e < 0); level = np.median(calm[rim]) + E.get("bulge", 1.5)
    rr = np.minimum(np.hypot(cv.a - ca, cv.b - cb), R * .97); ball = np.sqrt(R * R - rr ** 2) - R; ball = ball - np.median(ball[rim]) + level - E.get("sunk", 1.2); d = np.clip(-e, 0, 99); near_corner = .3 + .7 * np.sin(np.pi * np.clip(cv.s, .001, .999)) ** .5; lid = ball + E.get("lid", 1.9) * near_corner * ss(0, 1.6, d) + E.get("lid2", .8) * ss(-1, 3, cv.b - (cv.up + cv.lo) / 2) * ss(.3, 2.2, d)
    out = np.where(e > 0, ball, lid); w = ss(1.8, 7.5, d); t = out * (1 - w) + np.maximum(skin, 0 * skin + skin) * w; t -= E.get("fold", 1.1) * G(d - 6.0, 1.3) * ss(-1, 3, cv.b - cv.up) * ss(cv.half[0], cv.half[0] - 12, np.abs(cv.a))
    m = ss(far + 6, far, d) * ss(cv.half[0] - 1, cv.half[0] - 8, np.abs(cv.a)) * ss(cv.half[1] - 1, cv.half[1] - 8, np.abs(cv.b)); shape.push(cv, nd.gaussian_filter(t, .35 * cv.K), m); return level
