"""Claws and thin feathers as small closed pieces of their own, which sit in the finger, toe or hood they belong to. A body
worked out on a grid turns them into wires and stumps; made like this they keep their exact shape with few triangles.
Every piece brings its corners, triangles, where to cut it for the texture, and a dense set of coloured spots."""
import numpy as np; from itertools import combinations; from scipy.interpolate import PchipInterpolator as Smooth; from scipy.spatial import cKDTree
import toes as T_
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((np.asarray(x, float) - a) / (b - a), 0, 1))
unit = lambda v: v / (np.linalg.norm(v, axis=-1, keepdims=True) + 1e-12)

def frame(t):
    """Sideways and upwards across a path that runs along t."""
    e1 = unit(np.cross(t, [0, 1, 0])); return e1, np.cross(e1, t)

def spots(path, rw, rh, t, rng, along=1.25, around=1.35, step=.5):
    """Rings of small discs around a path: place, direction, angle from the top, place on the path."""
    n_ = np.r_[0, np.cumsum(np.hypot(np.linalg.norm(np.diff(path, axis=0), axis=1), np.diff(rw)))]; at = np.interp(np.arange(0, n_[-1], along), n_, np.arange(len(path))); pp, nn, th_, uu = [], [], [], []; dr = np.gradient(rw, step)
    for q in at:
        i = int(q); f = q - i; j = min(i + 1, len(path) - 1); c0 = path[i] * (1 - f) + path[j] * f; a, b = rw[i] * (1 - f) + rw[j] * f, rh[i] * (1 - f) + rh[j] * f; tt = t[i]; e1, e2 = frame(tt); m = max(int(2 * np.pi * (a + b) / 2 / around), 5); th = (np.arange(m) + rng.uniform()) / m * 2 * np.pi
        pp.append(c0 + np.sin(th)[:, None] * a * e1 + np.cos(th)[:, None] * b * e2); no = unit(np.sin(th)[:, None] / a * e1 + np.cos(th)[:, None] / b * e2); nn.append(unit(no - tt * np.clip(dr[i], -3, 3))); th_.append(np.abs((th + np.pi) % (2 * np.pi) - np.pi)); uu.append(np.full(m, q))
    return np.concatenate(pp), np.concatenate(nn), np.concatenate(th_), np.concatenate(uu)

def horn(base, end, th, q, rng, light=(.66, .52, .11)):
    """Colour of a claw: `base` and `end` are the colours of its back near the finger and near the point (or a function of the place along it)."""
    col = base(q) if callable(base) else np.array(base) + (np.array(end) - np.array(base)) * ss(.35, .95, q)[:, None]
    col = col * (light[0] + light[1] * np.clip(np.cos(th), -.4, 1))[:, None] * (1 - .30 * ss(.10, .0, q))[:, None]; col = col + light[2] * np.exp(-((th - .25) / .22) ** 2)[:, None] * np.sin(np.pi * np.clip(q * .9 + .08, 0, 1))[:, None]
    return (col * (1 + rng.normal(0, .02, (len(col), 1)))).clip(0, 1)

def plug(path, rw, rh, t, end, rng, share=1.0, less=1.3, rounded=5):
    """Discs for the body under a piece: they follow it up to `end`, a little thinner, and close there, so that no torn rim is left where the old one was taken out."""
    n = end + 1; u = np.arange(n); k = np.sqrt(1 - np.clip((u - (end - rounded)) / (rounded + .3), 0, 1) ** 2); a, b = [np.maximum(q[:n] * share - less, 1.0) * k for q in (rw, rh)]; pp, nn, th, uu = spots(path[:n], a, b, t[:n], rng, 1.1, 1.2); return pp, nn
def web(A, B, rng, out=2.2, deep=13.0):
    """Discs between the roots of two fingers: a round edge that closes the palm there and reaches well back into it, so that nothing stays hollow. A, B: (place, direction, half width, half height)."""
    (p, t, w, h), (q, s, v, g) = A, B; d = np.linalg.norm(q - p); x = np.linspace(0, 1, max(int(d / 1.1), 4)); o = unit(unit(t * [1, 0, 1]) + unit(s * [1, 0, 1])); up = np.array([0, 1., 0]); P, N = [], []
    for k in x:
        c = p * (1 - k) + q * k; b = max((h * (1 - k) + g * k) * .92 - 1.0, 1.5); a = deep; c = c + o * (out - a); m = int(2 * np.pi * (a + b) / 2 / 1.2); th = (np.arange(m) + rng.uniform()) / m * 2 * np.pi
        P.append(c + np.cos(th)[:, None] * a * o + np.sin(th)[:, None] * b * up); N.append(unit(np.cos(th)[:, None] / a * o + np.sin(th)[:, None] / b * up))
    return np.concatenate(P), np.concatenate(N)
def discs(pp, nn, w=1.3, h=.4): return (np.eye(3)[None] - nn[:, :, None] * nn[:, None, :]) * w ** 2 + nn[:, :, None] * nn[:, None, :] * h ** 2

class Pieces:
    def __init__(s): s.v, s.n, s.f, s.chart, s.seam, s.id, s.dp, s.dn, s.dc, s.cap, s.soft, s.roots, s.collar, s.lean = [[] for _ in range(14)]; s.nv = s.k = s.nc = 0      # soft: flesh, whose light and paint go over into the body; roots: where a piece leaves the body (x, y, z, radius)
    def add(s, v, n, f, chart, seam, dp, dn, dc, soft=False, lean=None):
        w = np.cross(v[f[:, 1]] - v[f[:, 0]], v[f[:, 2]] - v[f[:, 0]]); mid = v[f].mean(1); inside = v.mean(0); turn = (w * n[f].mean(1)).sum(1) < 0; f = f.copy(); f[turn] = f[turn][:, [0, 2, 1]]
        s.v.append(v); s.n.append(n); s.f.append(f + s.nv); s.chart.append(np.asarray(chart) + s.nc); s.cap.append(np.asarray(chart) == np.max(chart)); s.seam.append(np.asarray(seam, int).reshape(-1, 2) + s.nv); s.id.append(np.full(len(f), s.k)); s.soft.append(np.full(len(f), soft)); s.lean.append(np.zeros(len(v)) if lean is None else lean); s.dp.append(dp); s.dn.append(dn); s.dc.append(dc); s.nv += len(v); s.nc += int(np.max(chart)) + 1; s.k += 1

    def claw(s, path, rw, rh, t, start, colour, rng, sides=8, at=(.22, .48, .72, .90)):
        """path in steps of .5 mm; the part before `start` hides in the finger."""
        n = len(path); idx = [0] + [int(round(start + a * (n - 1 - start))) for a in at]; dr = np.gradient(rw, .5); V, N = [], []; th = np.arange(sides) / sides * 2 * np.pi
        for i in idx: e1, e2 = frame(t[i]); V.append(path[i] + 1.03 * (np.sin(th)[:, None] * rw[i] * e1 + np.cos(th)[:, None] * rh[i] * e2)); N.append(unit(unit(np.sin(th)[:, None] / rw[i] * e1 + np.cos(th)[:, None] / rh[i] * e2) - t[i] * np.clip(dr[i], -1.2, 1.2)))
        V = np.concatenate(V + [path[-1:], path[:1] - t[:1] * .5]); N = np.concatenate(N + [t[-1:], -t[:1]]); r = len(idx); tip, low = r * sides, r * sides + 1; F, C = [], []
        for a in range(r - 1):
            for k in range(sides): p, q = a * sides + k, a * sides + (k + 1) % sides; F += [(p, q, q + sides), (p, q + sides, p + sides)]; C += [0, 0]
        for k in range(sides): F += [((r - 1) * sides + k, (r - 1) * sides + (k + 1) % sides, tip), ((k + 1) % sides, k, low)]; C += [0, 1]
        h = sides // 2; seam = [(a * sides + h, (a + 1) * sides + h) for a in range(r - 1)] + [((r - 1) * sides + h, tip)]
        pp, nn, th_, uu = spots(path, rw, rh, t, rng); s.add(V, N, np.array(F), C, seam, pp, nn, colour(th_, np.clip((uu - start) / (n - start), 0, 1)))

    def finger(s, path, rw, rh, t, start, cap, dp, dn, dc, sides=8, rings=None):
        """A finger, hidden in the palm before `start` and round from `cap` on. The rings go where they follow its shape best.
        The second ring is a collar: later on it is laid on the skin of the finished palm, so that the finger grows out of it."""
        n = len(path); shape = np.c_[path, rw, rh]
        if rings is None:
            tries = np.unique(np.linspace(start, cap, 15).round().astype(int))[1:-1]; best = None; u = np.arange(start, cap + 1)
            for pick in combinations(tries, 3 if cap - start > 50 else 2):
                q = np.array([start, *pick, cap]); e = np.max([np.abs(np.interp(u, q, shape[q, c]) - shape[start:cap + 1, c]).max() for c in range(5)]) + .05 * np.ptp(np.diff(q)) / 10
                if best is None or e < best[0]: best = (e, q)
            rings = [*best[1], cap + int(.52 * (n - 1 - cap)), cap + int(.84 * (n - 1 - cap))]
        back = max(start - 10, 2); idx = [0, back] + sorted(set(int(i) for i in rings if i > back + 2)); dr, dh = np.gradient(rw, .5), np.gradient(rh, .5); V, N = [], []; th = np.arange(sides) / sides * 2 * np.pi; wide = 2 / (1 + np.cos(np.pi / sides))
        for i in idx: e1, e2 = frame(t[i]); V.append(path[i] + wide * (np.sin(th)[:, None] * rw[i] * e1 + np.cos(th)[:, None] * rh[i] * e2)); k = np.clip(np.sin(th) ** 2 * dr[i] + np.cos(th) ** 2 * dh[i], -2.5, .6); N.append(unit(unit(np.sin(th)[:, None] / rw[i] * e1 + np.cos(th)[:, None] / rh[i] * e2) - t[i] * k[:, None]))
        V = np.concatenate(V + [path[-1:] + t[-1:] * .2, path[:1] - t[:1] * .5]); N = np.concatenate(N + [t[-1:], -t[:1]]); r = len(idx); tip, low = r * sides, r * sides + 1; F, C = [], []
        for a in range(r - 1):
            for k in range(sides): p, q = a * sides + k, a * sides + (k + 1) % sides; F += [(p, q, q + sides), (p, q + sides, p + sides)]; C += [0, 0]
        for k in range(sides): F += [((r - 1) * sides + k, (r - 1) * sides + (k + 1) % sides, tip), ((k + 1) % sides, k, low)]; C += [0, 1]
        h = sides // 2; seam = [(a * sides + h, (a + 1) * sides + h) for a in range(r - 1)] + [((r - 1) * sides + h, tip)]; lean = np.zeros(len(V)); lean[sides:2 * sides] = 1; lean[2 * sides:3 * sides] = .4
        s.collar += [(s.nv + sides + k, *path[back], 2.1 * max(rw[start], rh[start])) for k in range(sides)]; s.add(V, N, np.array(F), C, seam, dp, dn, dc, True, lean)

    def blade(s, top, low, side, thick, outer, inner, at):
        """A feather: upper and lower edge (n x 3, mm), which way its outer face looks (+1 or -1 along x), half its thickness, colour functions of both faces."""
        n = len(top); mid = (top + low) / 2; e2 = (top - low) / 2; h = np.linalg.norm(e2, axis=1); up = e2 / h[:, None]; t = unit(np.gradient(mid, axis=0)); e1 = unit(np.cross(up, t)); e1 *= np.sign(e1[:, :1]) * side; ring = np.radians([0, 58, 122, 180, 238, 302]); V, N = [], []
        for i in at: V.append(mid[i] + np.cos(ring)[:, None] * h[i] * up[i] + np.sin(ring)[:, None] * 1.12 * thick[i] * e1[i]); N.append(unit(np.cos(ring)[:, None] * .55 * up[i] + np.sin(ring)[:, None] * e1[i]))
        r = len(at); V = np.concatenate(V + [mid[-1:], mid[at[0]][None] - t[at[0]] * .5]); N = np.concatenate(N + [t[-1:], -t[:1]]); tip, lo_ = 6 * r, 6 * r + 1; F, C = [], []
        for a in range(r - 1):
            for k in range(6): p, q = a * 6 + k, a * 6 + (k + 1) % 6; F += [(p, q, q + 6), (p, q + 6, p + 6)]; C += [k // 3] * 2
        for k in range(6): F += [((r - 1) * 6 + k, (r - 1) * 6 + (k + 1) % 6, tip), ((k + 1) % 6, k, lo_)]; C += [k // 3, 2]
        w = np.linspace(-1, 1, 25); dp, dn, dc = [], [], []
        for i in range(n):
            for q, face in ((1, outer), (-1, inner)): p = mid[i] + w[:, None] * h[i] * up[i] + q * (thick[i] * np.sqrt(1 - w * w))[:, None] * e1[i]; dp.append(p); dn.append(unit(w[:, None] * .4 * up[i] + q * e1[i])); dc.append(face(p, q * e1[i]))
        s.add(V, N, np.array(F), C, [], np.concatenate(dp), np.concatenate(dn), np.concatenate(dc))

    def splats(s, like):
        """The coloured spots as splats, so that the pieces show up wherever the original is drawn."""
        if not s.k: return {q: like[q][:0] for q in ("pos", "rgb", "alpha", "cov")}
        p, n, c = [np.concatenate(q) for q in (s.dp, s.dn, s.dc)]; nn = n[:, :, None] * n[:, None, :]; return dict(pos=p / 1000, rgb=c, alpha=np.full(len(p), .97), cov=((np.eye(3)[None] - nn) * 1.3 ** 2 + nn * .4 ** 2) / 1e6)
    def save(s, file):
        e = np.zeros((0, 3)); J = lambda q, d: np.concatenate(q) if q else d
        np.savez(file, v=(J(s.v, e) / 1000).astype(np.float32), n=J(s.n, e).astype(np.float32), f=J(s.f, e).astype(np.int32), chart=J(s.chart, np.zeros(0)).astype(np.int32), seam=J(s.seam, np.zeros((0, 2))).astype(np.int32), id=J(s.id, np.zeros(0)).astype(np.int32), cap=J(s.cap, np.zeros(0)).astype(bool), soft=J(s.soft, np.zeros(0)).astype(bool), roots=np.array(s.roots, float).reshape(-1, 4) / 1000, collar=np.array(s.collar, float).reshape(-1, 5) * [1, .001, .001, .001, .001], lean=J(s.lean, np.zeros(0)).astype(np.float32), dp=(J(s.dp, e) / 1000).astype(np.float32), dn=J(s.dn, e).astype(np.float32), dc=J(s.dc, e).astype(np.float32))

# The claws of the toes. DARK: brighter splats than this belong to the toe and stay. BLUNT: how round the point is.
DARK = dict(raccoon=.33, barn_owl=.42, bengal_tiger=.40, coyote=.34, peregrine_falcon=.52, lynx=.30); BLUNT = dict(raccoon=2.5, coyote=2.5, bengal_tiger=2.1, painted_dog=2.2, lynx=2.3)
WIPE = dict(coyote=((1, 552, 503, 40),))                                  # a second claw on one toe goes
def toe_claws(id, g, S, pieces, say=print):
    """Which splats of the old claws to leave out, and discs that close the toes there; the new claws go to `pieces`. A claw's back is followed on the original from
    above and, where it turns down to the ground, from the front; its middle runs half its width below that."""
    P = g["pos"] * 1000; C = g["rgb"]; W = np.array([.3, .59, .11]); lum = C @ W; gone = np.zeros(len(P), bool); plugs = []
    if id not in T_.TOES: return gone, plugs
    l, r, w = T_.FRAME[id]; K = 700 / (w * 1000); rng = np.random.default_rng(6); todo = []; zone = np.nonzero(P[:, 1] < 75)[0]; Q = P[zone]; dark = DARK.get(id, 9)
    def look(X, D, near, far): X = np.asarray(X) / 1000; c, v, d = S.look(X, np.broadcast_to(np.asarray(D, float), X.shape), near, far); return c, v, d * 1000
    for side, claws, (cx, cz) in ((1, T_.TOES[id][0], l), (-1, T_.TOES[id][1], r)):
        for c in claws:
            q = np.array([[(x - (350 if side > 0 else 1050)) / K + cx * 1000, (y - 350) / K + cz * 1000, h / K] for x, y, h in c]); s = np.r_[0, np.cumsum(np.linalg.norm(np.diff(q[:, :2], axis=0), axis=1))]; L = s[-1]; fx, fz = Smooth(s, q[:, 0]), Smooth(s, q[:, 1]); a = unit(np.array([q[2, 0] - q[1, 0], 0, q[2, 1] - q[1, 1]])); across = np.array([a[2], 0, -a[0]])
            top, front = [], []
            for h in np.linspace(.04, .90, 18) * L:
                X = np.array([[fx(h), 30, fz(h)] + d * across for d in (-1.5, 0, 1.5)]); col, cov, dep = look(X, [0, 1, 0], .08, .05); ok = (cov > .6) & (col @ W < dark)
                if ok.sum() > 1: top.append((h, 30 + np.median(dep[ok]), *np.median(col[ok], 0)))
            end = np.array([fx(L), 0, fz(L)])
            for y in np.arange(1.5, 60, 1.0):
                X = np.array([end + [0, y, 0] + d * across for d in (-1.2, 0, 1.2)]); col, cov, dep = look(X, a, .03, .05); ok = (cov > .55) & (col @ W < dark) & (dep > -24)
                if ok.sum() > 1: front.append((L + np.median(dep[ok]), y, *np.median(col[ok], 0)))
            todo.append((side, q, s, L, fx, fz, np.array(top), np.array(front)))
    lows = []; rest = []
    for side, q, s, L, fx, fz, top, front in todo:
        # one line over the claw's back: from above as long as it lies flat, from the front where it hangs
        if len(front) > 5:
            reach = np.convolve(np.pad(front[:, 0], 2, mode="edge"), np.ones(5) / 5, "valid"); far = reach.max(); k_ = np.nonzero(reach > far - .22 * L)[0].max(); knee = front[k_, 1]                      # height at which it starts to hang
            low_ = k_
            while low_ > 0 and reach[low_ - 1] > far - max(4.5, .13 * L) and front[low_, 1] - front[low_ - 1, 1] < 4: low_ -= 1     # below that it goes back under the toe
            low_ = min(low_, int(reach.argmax())); f_ = front[low_:k_ + 1]; t_ = top[(top[:, 1] > knee - 1) & (top[:, 0] < far - 2)]
            if len(t_) < 3: t_ = top[top[:, 0] < .6 * L]
            line = np.r_[t_[:, :2], f_[::-1, :2]]
        else: line = top[:, :2]
        for _ in range(2):                                                                             # points that jump out of the line
            d = np.r_[0, np.hypot(*(line[2:] + line[:-2] - 2 * line[1:-1]).T) / 2, 0]; line = line[d < 3.0]
        n_ = np.r_[0, np.cumsum(np.maximum(np.hypot(*np.diff(line, axis=0).T), 1e-3))]; u = np.arange(0, n_[-1], .5); line = np.stack([np.interp(u, n_, line[:, k]) for k in (0, 1)], 1)
        k = np.exp(-.5 * (np.arange(-14, 15) / 5.) ** 2); k /= k.sum()
        for _ in range(2): line = np.stack([np.convolve(np.pad(line[:, i], 14, mode="reflect", reflect_type="odd"), k, "valid") for i in (0, 1)], 1)
        n_ = np.r_[0, np.cumsum(np.hypot(*np.diff(line, axis=0).T))]; A = n_[-1]; u = np.arange(0, A, .5); line = np.stack([np.interp(u, n_, line[:, i]) for i in (0, 1)], 1); f = u / A
        w0 = np.interp(line[0, 0], s, q[:, 2]) if line[0, 0] < s[1] else q[1, 2]; m = float(np.clip(np.interp(s[1], line[:, 0], f), .30, .55)); g0 = Smooth([0, m, 1], [w0, q[1, 2], q[1, 2]]); p = BLUNT.get(id, 2.1); rw = g0(f) * (1 - np.clip((f - m * .75) / (1 - m * .75), 0, 1) ** p) ** .70 * .96 + .5; rh = rw * 1.05
        t2 = unit(np.gradient(line, axis=0)); out = np.stack([-t2[:, 1], t2[:, 0]], 1); mid = line - out * rh[:, None]; low = mid[:, 1] - rh * np.abs(out[:, 1]); mid[:, 1] += np.maximum(1.2 - low, 0); keep = [0]
        for i in range(1, len(mid)):                                                                   # where the back bends sharply the middle would fold over
            if (mid[i] - mid[keep[-1]]) @ t2[i] > .12: keep.append(i)
        mid, rw, rh, f = mid[keep], rw[keep], rh[keep], f[keep]; n_ = np.r_[0, np.cumsum(np.hypot(*np.diff(mid, axis=0).T))]; v = np.arange(0, n_[-1], .5); mid = np.stack([np.interp(v, n_, mid[:, i]) for i in (0, 1)], 1); rw, rh, f = [np.interp(v, n_, e) for e in (rw, rh, f)]
        for _ in range(2): mid = np.stack([np.convolve(np.pad(mid[:, i], 14, mode="reflect", reflect_type="odd"), k, "valid") for i in (0, 1)], 1)
        path = np.stack([fx(np.clip(mid[:, 0], 0, L)) + 0 * f, mid[:, 1], fz(np.clip(mid[:, 0], 0, L))], 1); over = np.maximum(mid[:, 0] - L, 0) + np.minimum(mid[:, 0], 0); d_ = unit(np.array([q[2, 0] - q[1, 0], 0, q[2, 1] - q[1, 1]])); path += over[:, None] * d_
        for _ in range(16): path[1:-1] = .5 * path[1:-1] + .25 * (path[2:] + path[:-2])
        n_ = np.r_[0, np.cumsum(np.linalg.norm(np.diff(path, axis=0), axis=1))]; v = np.arange(0, n_[-1], .5); path = np.stack([np.interp(v, n_, path[:, i]) for i in range(3)], 1); rw, rh, f = [np.interp(v, n_, e) for e in (rw, rh, f)]
        both = np.r_[top[:, [0, 1, 2, 3, 4]], front[:, [0, 1, 2, 3, 4]]] if len(front) else top; d, j = cKDTree(line).query(both[:, :2]); ok = d < 2.5; hue = both[ok][:, 2:]; place = j[ok] / len(line); rest.append((side, path, rw, rh, f, place, hue))
    every = np.concatenate([p for *_, p, h in rest]); hues = np.concatenate([h for *_, h in rest]); at = np.linspace(0, 1, 21)
    def along(p, h, wide): e = np.exp(-.5 * ((at[:, None] - p) / wide) ** 2) + 1e-9; return (e @ h) / e.sum(1)[:, None], e.sum(1)
    mean, _ = along(every, hues, .07); L_ = []
    for side, path, rw, rh, f, place, hue in rest:
        own, much = along(place, hue, .06); much = np.clip(much / 3, 0, 1)[:, None] * .75; tone = (own * much + mean * (1 - much)) / 1.13
        t = unit(np.gradient(path, axis=0)); back = np.arange(7., .4, -.5); t0 = unit(t[:6].mean(0) * [1, .5, 1]); path = np.r_[path[0] - back[:, None] * t0, path]; rw, rh = np.r_[rw[0] * np.interp(back, [0, 7], [1, .72]), rw], np.r_[rh[0] * np.interp(back, [0, 7], [1, .72]), rh]; t = np.r_[np.repeat(t0[None], len(back), 0), t]; start = len(back)
        d, j = cKDTree(path).query(Q); a = (j - start) / (len(path) - start); old = (d < rw[j] + np.interp(a, [0, .35, .85, 1], [1.5, 3, 5, 10])) & (j > start + 3); old &= (lum[zone] < dark) | (a > .75); gone[zone[old]] = True; L_.append(len(path) * .5); lows.append(path[-1, 1])
        plugs.append(plug(path, rw, rh, t, start + 5, rng)); pieces.roots.append((*path[start], rw[start]))
        colour = lambda q_, tone=tone: np.stack([np.interp(q_, at, tone[:, c]) for c in range(3)], 1); pieces.claw(path, rw, rh, t, start, lambda th, q_: horn(colour, None, th, q_, rng, (.44, .69, .06)), rng)
    for side, x, y, rad in WIPE.get(id, ()): cx, cz = l if side > 0 else r; e = np.hypot(Q[:, 0] - ((x - (350 if side > 0 else 1050)) / K + cx * 1000), Q[:, 2] - ((y - 350) / K + cz * 1000)) < rad / K; gone[zone[e & (lum[zone] < DARK.get(id, .3))]] = True
    say("toes: %d claws put in, %.0f to %.0f mm long, down to %.1f mm, %d old splats left out" % (len(todo), min(L_), max(L_), min(lows) if lows else -1, gone.sum()))
    skin = zone[~gone[zone] & (lum[zone] > min(dark, .3) * .6) & (g["alpha"][zone] > .4)]; near = cKDTree(P[skin]); return gone, [(p, n, C[skin][near.query(p, k=24)[1]].mean(1) * .8) for p, n in plugs]

# The six feathers on the barn owl's hood, read off from the side (u = -z, y): upper edge, lower edge, where the old one is cut; then x along u and how it leans.
BLADES = {
 1: [([(57, 1769), (80, 1774), (102, 1779), (124.5, 1785.3), (147, 1791), (169, 1797), (182, 1800.5), (192.7, 1802.2)], [(57, 1757), (80, 1758), (102, 1761), (124.5, 1766.5), (148, 1775.5), (158, 1781.5), (169, 1787.5), (178, 1793), (192.7, 1801.6)], 84, [(57, 91.6), (80, 92.8), (100, 94), (120, 96), (140, 98.5), (165, 102.5), (193, 108)], .12),
     ([(100, 1753), (110, 1750.5), (120, 1749.5), (133, 1749.5), (151, 1752.8), (162.5, 1755), (178, 1756.8), (192.7, 1759.2)], [(100, 1740), (113, 1734), (122, 1731), (138, 1731.6), (151, 1735), (164.7, 1740.5), (173.7, 1746), (185, 1752.8), (192.7, 1758.4)], 114, [(100, 92.8), (112, 93.4), (125, 94.6), (140, 96), (150, 97.8), (160, 100.6), (170, 104), (180, 108.5), (193, 115)], .20),
     ([(108, 1727), (118, 1728), (124.5, 1725.5), (133, 1724), (147, 1727), (160, 1730.5), (173.7, 1732.9), (184.4, 1732.2)], [(108, 1720), (115.5, 1718), (124.5, 1715), (133, 1715), (147, 1720), (158, 1723), (169, 1726), (180, 1729.4), (184.4, 1731.4)], 106, [(108, 93.4), (122, 94.8), (133, 94.4), (145, 94.8), (155, 96.2), (170, 99.5), (184, 103)], .25)],
 -1: [([(68.5, 1770), (84, 1774.5), (106.6, 1781), (129, 1787.5), (151, 1793), (173.7, 1799), (184, 1801.3), (191.6, 1802.4)], [(68.5, 1758), (84, 1759), (100, 1762), (113, 1766), (129, 1771.5), (140, 1775), (151, 1777.4), (162.5, 1783), (173.7, 1788.6), (185, 1796.5), (191.6, 1801.6)], 84, [(57, 98.8), (72, 99.7), (82, 100.5), (92, 101.7), (112, 104.3), (122, 105.5), (145, 108.5), (170, 112.5), (192, 116)], .10),
     ([(102, 1752), (118, 1749.3), (133, 1749.2), (149, 1751.2), (162.5, 1754.6), (178, 1757), (192, 1759.2)], [(102, 1741), (115.5, 1736.5), (124, 1732), (138, 1731.6), (151, 1734), (162.5, 1739.4), (174, 1745), (185, 1753), (192, 1758.4)], 114, [(102, 101.8), (126, 101.5), (136, 102.5), (146, 104), (156, 106.3), (166, 109.8), (176, 113.2), (192, 120)], .20),
     ([(97.6, 1735.5), (106.6, 1732), (120, 1727.2), (133, 1727), (147, 1727.8), (160, 1730), (174, 1732.9), (185, 1732.2)], [(97.6, 1731), (106.6, 1726), (118, 1718), (127, 1715.3), (138, 1718), (151, 1721.5), (162.5, 1724.9), (180, 1729.2), (185, 1731.4)], 94, [(97, 102.5), (112, 102.6), (122, 101.3), (132, 101.3), (152, 101.9), (165, 103.2), (185, 107.5)], .22)]}
def feathers(id, g, S, pieces, say=print):
    P = g["pos"] * 1000; gone = np.zeros(len(P), bool)
    if id != "barn_owl": return gone
    u_, y_ = -P[:, 2], P[:, 1]
    for side in (1, -1):
        for up, lo, cut, xs, lean in BLADES[side]:
            up, lo, xs = np.array(up, float), np.array(lo, float), np.array(xs, float); end = up[-1, 0]; fu, fl, fx = Smooth(*up.T), Smooth(*lo.T), Smooth(*xs.T); first = max(cut - 9, up[0, 0]); u = np.r_[np.arange(first, end - 6, 1.0), np.linspace(end - 6, end, 9)]; yt, yb = fu(u), fl(u); ym = (yt + yb) / 2; h = np.maximum((yt - yb) / 2, .35) * np.sqrt(1 - .85 * (1 - np.clip((u - first) / 5.5, 0, 1)) ** 2)      # a round start
            x = fx(np.clip(u, xs[0, 0], xs[-1, 0])); top = np.stack([side * (x + lean * h), ym + h, -u], 1); low = np.stack([side * (x - lean * h), ym - h, -u], 1); thick = np.minimum(2.3, .35 + h * .52) * np.interp(u, [first, first + 8], [.8, 1])
            def face(far, deep):
                def look(p, d):
                    c, cov, _ = S.look(p / 1000, np.broadcast_to(d, p.shape), far, deep); return np.where((cov > .8)[:, None], c, np.nan)
                return look
            n = len(u); at = sorted(set([0, 2, 5] + [int(round(q * (n - 1))) for q in (.16, .33, .5, .66, .80, .91, .97)])); before_ = len(pieces.dc); pieces.blade(top, low, side, thick, face(.010, .012), face(.006, .012), at)
            c = pieces.dc[-1]; p, dn = pieces.dp[-1], pieces.dn[-1]; bad = ~np.isfinite(c[:, 0])                                             # where the original fades out, the colours next to it go on
            for q in (1, -1):
                m = np.sign(dn[:, 0]) == q * side
                if (m & ~bad).sum() < 20: m = np.ones(len(p), bool)
                ok = np.nonzero(m & ~bad)[0]; w = np.nonzero(m & bad)[0]
                if len(w): d, j = cKDTree(p[ok]).query(p[w], k=10); e = np.exp(-(d / (d[:, :1] + 1)) ** 2)[..., None]; c[w] = (c[ok][j] * e).sum(1) / e.sum(1)
            pieces.dc[-1] = np.nan_to_num(c)
            x_ = fx(np.clip(u_, xs[0, 0], xs[-1, 0])) + lean * (y_ - (fu(np.clip(u_, up[0, 0], end)) + fl(np.clip(u_, lo[0, 0], end))) / 2); gone |= (u_ > cut) & (u_ < end + 25) & (y_ < fu(np.clip(u_, up[0, 0], end)) + 4) & (y_ > fl(np.clip(u_, lo[0, 0], end)) - 4) & (np.abs(side * P[:, 0] - x_) < 6)
    say("feathers: 6 put in, %d old splats left out" % gone.sum()); return gone
