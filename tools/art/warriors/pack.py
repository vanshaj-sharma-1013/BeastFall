"""Packs the pieces of the skin tightly into the texture. pack.py <libs> <out> : reads <out>_raw.npz, writes <out>_low.npz"""
import sys, os, time; sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]; import numpy as np, numba as nb
out = sys.argv[2]; d = dict(np.load(out + "_raw.npz")); UV, isl = d["uv"].astype(np.float64), d["isl"]; T0 = time.time(); GRID = 1024; RIM = 0.9; TURNS = 16

@nb.njit(cache=True)
def mask_of(tri, rim, w, h):
    m = np.zeros((h, w), np.bool_)
    for t in range(len(tri)):
        ax, ay, bx, by, cx, cy = tri[t, 0, 0], tri[t, 0, 1], tri[t, 1, 0], tri[t, 1, 1], tri[t, 2, 0], tri[t, 2, 1]; px = (ax, bx, cx); py = (ay, by, cy); D = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        for y in range(max(int(min(py) - rim), 0), min(int(max(py) + rim) + 2, h)):
            for x in range(max(int(min(px) - rim), 0), min(int(max(px) + rim) + 2, w)):
                if m[y, x]: continue
                X, Y = x + .5, y + .5; e = 1e9
                if abs(D) > 1e-12:
                    u = ((by - cy) * (X - cx) + (cx - bx) * (Y - cy)) / D; v = ((cy - ay) * (X - cx) + (ax - cx) * (Y - cy)) / D
                    if u >= 0 and v >= 0 and u + v <= 1: m[y, x] = True; continue
                for k in range(3):
                    j = (k + 1) % 3; ex, ey = px[j] - px[k], py[j] - py[k]; s = ((X - px[k]) * ex + (Y - py[k]) * ey) / (ex * ex + ey * ey + 1e-12); s = min(max(s, 0.0), 1.0); q = np.hypot(X - px[k] - s * ex, Y - py[k] - s * ey); e = min(e, q)
                if e <= rim: m[y, x] = True
    return m

@nb.njit(cache=True)
def spans_of(m):
    o = []
    for y in range(m.shape[0]):
        x = 0
        while x < m.shape[1]:
            if m[y, x]:
                s = x
                while x < m.shape[1] and m[y, x]: x += 1
                o.append((y, s, x))
            else: x += 1
    return np.array(o, dtype=np.int32) if o else np.zeros((0, 3), np.int32)

@nb.njit(cache=True)
def first_fit(nxt, sp, w, h, G, stop):
    """Lowest, then leftmost free place; gives up above `stop`."""
    for y in range(0, min(G - h, stop) + 1):
        x = 0
        while x <= G - w:
            go = -1
            for s in range(len(sp)):
                a = nxt[y + sp[s, 0], x + sp[s, 1]]
                if a < x + sp[s, 2]: go = a - sp[s, 1] + 1; break
            if go < 0: return y, x
            x = max(go, x + 1)
    return -1, -1

@nb.njit(cache=True)
def occupy(occ, nxt, sp, y, x):
    G = occ.shape[0]; last = -1
    for s in range(len(sp)):
        r = y + sp[s, 0]
        for q in range(sp[s, 1], sp[s, 2]): occ[r, x + q] = True
        if r != last and last >= 0: _row(occ, nxt, last)
        last = r
    if last >= 0: _row(occ, nxt, last)
@nb.njit(cache=True)
def _row(occ, nxt, r):
    G = occ.shape[0]; n = G + 5000
    for x in range(G - 1, -1, -1):
        if occ[r, x]: n = x
        nxt[r, x] = n

@nb.njit(parallel=True, cache=True)
def best_turn(nxt, flat, start, size, G, w1):
    n = len(size); py = np.full(n, -1); px = np.full(n, -1); score = np.full(n, 1e18)
    for t in nb.prange(n):
        y, x = first_fit(nxt, flat[start[t]:start[t + 1]], size[t, 0], size[t, 1], G, G)
        if y >= 0: py[t], px[t] = y, x; score[t] = y + size[t, 1] * w1 + .001 * x
    b = np.argmin(score); return (b, py[b], px[b]) if score[b] < 1e17 else (-1, -1, -1)

ids = np.unique(isl); area = lambda p: np.abs((p[:, 1, 0] - p[:, 0, 0]) * (p[:, 2, 1] - p[:, 0, 1]) - (p[:, 2, 0] - p[:, 0, 0]) * (p[:, 1, 1] - p[:, 0, 1])).sum() / 2; P = [UV[isl == i] for i in ids]; A = np.array([area(p) for p in P]); order = np.argsort(-A)
def turned(p, k): a = 2 * np.pi * k / TURNS; q = p @ np.array([[np.cos(a), np.sin(a)], [-np.sin(a), np.cos(a)]]); return q - q.reshape(-1, 2).min(0)
def attempt(scale, w1, keep=False):
    occ = np.zeros((GRID, GRID), bool); nxt = np.full((GRID, GRID), GRID + 5000, np.int64); put = {}
    for i in order:
        S, Z, st = [], [], [0]
        for k in range(TURNS):
            q = turned(P[i], k) * scale + RIM; w, h = int(np.ceil(q[..., 0].max() + RIM)), int(np.ceil(q[..., 1].max() + RIM)); s = spans_of(mask_of(q, RIM, w, h)); S.append(s); Z.append((w, h)); st.append(st[-1] + len(s))
        b, y, x = best_turn(nxt, np.concatenate(S), np.array(st), np.array(Z), GRID, w1)
        if b < 0: return None
        occupy(occ, nxt, S[b], y, x); put[i] = (b, x, y)
    return put, occ.mean()
full = GRID / np.sqrt(A.sum()); best = None; lo, hi = full * .70, full * .93
for r in range(5):
    mid = (lo + hi) / 2; got = None
    for w1 in (1.0, .4):
        got = attempt(mid, w1)
        if got: break
    if got: best = (mid, got[0]); lo = mid
    else: hi = mid
if best is None:
    s = full * .70
    while best is None: s *= .94; got = attempt(s, 1.0); best = (s, got[0]) if got else None
scale, put = best; new = UV.copy()
for i, (k, x, y) in put.items(): new[isl == ids[i]] = (turned(P[i], k) * scale + RIM + [x, y]) / GRID
V, F = d["v"].astype(np.float64), d["f"]; mid = V[F].mean(1); ar = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1) / 2 * 1e6; ua = np.abs((new[:, 1, 0] - new[:, 0, 0]) * (new[:, 2, 1] - new[:, 0, 1]) - (new[:, 2, 0] - new[:, 0, 0]) * (new[:, 1, 1] - new[:, 0, 1])) / 2 * 2048 ** 2; head = d["head"]
import room; new = room.make_room(new, d["v"], d["f"], say=lambda s: print("PACK", s))
np.savez(out + "_low.npz", v=d["v"], f=F, uv=new.astype(np.float32), n=d["n"], isl=isl, piece=d["piece"], soft=d["soft"])
print("PACK %d pieces, texture used %.0f%%, texels per mm: body %.2f head %.2f, %.0fs" % (len(ids), 100 * ua.sum() / 2048 ** 2, np.sqrt(ua[~head].sum() / ar[~head].sum()), np.sqrt(ua[head].sum() / ar[head].sum()), time.time() - T0))
