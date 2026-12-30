"""Texture helpers (numba): where every texel sits on the body, and the colour a splat viewer shows there."""
import numpy as np, numba as nb

@nb.njit(cache=True)
def raster(UV, V, N, F, size, rim=1.6):
    """Position, normal and triangle of every texel; texels up to `rim` outside of a triangle's edge take the nearest point of it."""
    pos = np.zeros((size, size, 3), np.float32); nrm = np.zeros((size, size, 3), np.float32); tid = np.full((size, size), -1, np.int32); best = np.full((size, size), np.float32(1e9))
    for t in range(len(F)):
        ax, ay = UV[t, 0, 0] * size - .5, (1 - UV[t, 0, 1]) * size - .5; bx, by = UV[t, 1, 0] * size - .5, (1 - UV[t, 1, 1]) * size - .5; cx, cy = UV[t, 2, 0] * size - .5, (1 - UV[t, 2, 1]) * size - .5
        x0 = max(int(np.floor(min(ax, bx, cx) - rim)), 0); x1 = min(int(np.ceil(max(ax, bx, cx) + rim)), size - 1); y0 = max(int(np.floor(min(ay, by, cy) - rim)), 0); y1 = min(int(np.ceil(max(ay, by, cy) + rim)), size - 1)
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-12: continue
        px = (ax, bx, cx); py = (ay, by, cy)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d; v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d; w = 1 - u - v; e = 0.0
                if u < 0 or v < 0 or w < 0:
                    e = 1e9
                    for k in range(3):
                        k2 = (k + 1) % 3; ex, ey = px[k2] - px[k], py[k2] - py[k]; s = ((x - px[k]) * ex + (y - py[k]) * ey) / (ex * ex + ey * ey + 1e-12); s = min(max(s, 0.0), 1.0); q = np.hypot(x - px[k] - s * ex, y - py[k] - s * ey)
                        if q < e: e = q; bar = (k, k2, s)
                    if e > rim or e >= best[y, x]: continue
                    k, k2, s = bar; b = np.zeros(3); b[k] = 1 - s; b[k2] = s; u, v, w = b[0], b[1], b[2]
                elif best[y, x] <= 0: continue
                best[y, x] = e; tid[y, x] = t; m = 0.0
                for c in range(3):
                    pos[y, x, c] = u * V[F[t, 0], c] + v * V[F[t, 1], c] + w * V[F[t, 2], c]; q = u * N[F[t, 0], c] + v * N[F[t, 1], c] + w * N[F[t, 2], c]; nrm[y, x, c] = q; m += q * q
                m = 1 / np.sqrt(m + 1e-20)
                for c in range(3): nrm[y, x, c] *= m
    return pos, nrm, tid, best

@nb.njit(cache=True)
def _cells(P, R, lo, h, sh, count, start, item, fill):
    for j in range(len(P)):
        i0, i1 = max(int((P[j, 0] - R[j, 0] - lo[0]) / h), 0), min(int((P[j, 0] + R[j, 0] - lo[0]) / h), sh[0] - 1); j0, j1 = max(int((P[j, 1] - R[j, 1] - lo[1]) / h), 0), min(int((P[j, 1] + R[j, 1] - lo[1]) / h), sh[1] - 1); k0, k1 = max(int((P[j, 2] - R[j, 2] - lo[2]) / h), 0), min(int((P[j, 2] + R[j, 2] - lo[2]) / h), sh[2] - 1)
        for a in range(i0, i1 + 1):
            for b in range(j0, j1 + 1):
                for c in range(k0, k1 + 1):
                    q = (a * sh[1] + b) * sh[2] + c
                    if fill: item[start[q] + count[q]] = j
                    count[q] += 1

class Splats:
    """The splats sorted into cells, ready to be looked at along any ray."""
    def __init__(s, path, h=.006):
        z = np.load(path); k = z["alpha"] > .02; s.P = z["pos"][k].astype(np.float32); s.C = z["rgb"][k].astype(np.float32); s.A = z["alpha"][k].astype(np.float32); cov = z["cov"][k].astype(np.float64)
        inv = np.linalg.inv(cov + np.eye(3) * 2.5e-7); s.I = np.stack([inv[:, 0, 0], inv[:, 1, 1], inv[:, 2, 2], inv[:, 0, 1], inv[:, 0, 2], inv[:, 1, 2]], 1).astype(np.float32); R = 2.6 * np.sqrt(np.stack([cov[:, i, i] for i in range(3)], 1)).astype(np.float32)
        s.h = h; s.lo = (s.P - R).min(0) - h; s.sh = tuple(int(v) for v in np.ceil(((s.P + R).max(0) - s.lo) / h) + 1); n = s.sh[0] * s.sh[1] * s.sh[2]; c = np.zeros(n, np.int32); _cells(s.P, R, s.lo, h, s.sh, c, c, c, False)
        s.start = np.zeros(n + 1, np.int64); s.start[1:] = np.cumsum(c); s.item = np.zeros(s.start[-1], np.int32); c[:] = 0; _cells(s.P, R, s.lo, h, s.sh, c, s.start, s.item, True)
    def look(s, X, D, front, back):
        """Colour, coverage and depth (metres in front of X) seen at the points X from the direction D."""
        return _look(X.astype(np.float32), D.astype(np.float32), s.P, s.C, s.A, s.I, s.start, s.item, s.lo.astype(np.float32), np.float32(s.h), np.array(s.sh), np.float32(front), np.float32(back))[:3]
    def front(s, X, D, front, back):
        """Coverage, depth, and how far the splat at that depth reaches towards the viewer: nothing for flat ones, a few mm for the fat ones of claws and spikes."""
        return _look(X.astype(np.float32), D.astype(np.float32), s.P, s.C, s.A, s.I, s.start, s.item, s.lo.astype(np.float32), np.float32(s.h), np.array(s.sh), np.float32(front), np.float32(back))[1:]

@nb.njit(parallel=True, fastmath=True, cache=True)
def _look(X, D, P, C, A, I, start, item, lo, h, sh, front, back):
    n = len(X); out = np.zeros((n, 3), np.float32); cover = np.zeros(n, np.float32); depth = np.zeros(n, np.float32); reach = np.zeros(n, np.float32); B = 2048
    for blk in nb.prange((n + B - 1) // B):
        mark = np.full(len(P), -1, np.int32); ids = np.empty(4096, np.int32); T = np.empty(4096, np.float32); L = np.empty(4096, np.float32); Q = np.empty(4096, np.float32)
        for i in range(blk * B, min(n, blk * B + B)):
            m = 0; steps = int((front + back) / (h * .5)) + 1; last = -1; dx, dy, dz = D[i, 0], D[i, 1], D[i, 2]
            for s in range(steps + 1):
                t = front - s * (front + back) / steps; a = int((X[i, 0] + t * dx - lo[0]) / h); b = int((X[i, 1] + t * dy - lo[1]) / h); c = int((X[i, 2] + t * dz - lo[2]) / h)
                if a < 0 or b < 0 or c < 0 or a >= sh[0] or b >= sh[1] or c >= sh[2]: continue
                q = (a * sh[1] + b) * sh[2] + c
                if q == last: continue
                last = q
                for e in range(start[q], start[q + 1]):
                    j = item[e]
                    if mark[j] == i or m >= 4096: continue
                    mark[j] = i; rx, ry, rz = P[j, 0] - X[i, 0], P[j, 1] - X[i, 1], P[j, 2] - X[i, 2]; tt = rx * dx + ry * dy + rz * dz
                    if tt > front or tt < -back: continue
                    ux = I[j, 0] * rx + I[j, 3] * ry + I[j, 4] * rz; uy = I[j, 3] * rx + I[j, 1] * ry + I[j, 5] * rz; uz = I[j, 4] * rx + I[j, 5] * ry + I[j, 2] * rz
                    vx = I[j, 0] * dx + I[j, 3] * dy + I[j, 4] * dz; vy = I[j, 3] * dx + I[j, 1] * dy + I[j, 5] * dz; vz = I[j, 4] * dx + I[j, 5] * dy + I[j, 2] * dz
                    bb = ux * dx + uy * dy + uz * dz; g = ux * rx + uy * ry + uz * rz - bb * bb / (vx * dx + vy * dy + vz * dz)
                    if g > 9: continue
                    al = A[j] * np.exp(-.5 * g)
                    if al < .004: continue
                    ids[m] = j; T[m] = tt; L[m] = min(al, np.float32(.99)); Q[m] = 1 / np.sqrt(vx * dx + vy * dy + vz * dz); m += 1
            o = np.argsort(-T[:m]); tr = np.float32(1); r = np.float32(0); gg = np.float32(0); bl = np.float32(0); dp = np.float32(0); found = False
            for e in o:
                j = ids[e]; w = L[e] * tr; r += w * C[j, 0]; gg += w * C[j, 1]; bl += w * C[j, 2]; tr *= 1 - L[e]
                if not found and tr < .5: found = True; dp = T[e]; reach[i] = Q[e]
                if tr < .01: break
            cv = 1 - tr; cover[i] = cv; depth[i] = dp if found else np.float32(-1)
            if cv > 1e-4: out[i, 0] = r / cv; out[i, 1] = gg / cv; out[i, 2] = bl / cv
    return out, cover, depth, reach

@nb.njit(parallel=True, fastmath=True, cache=True)
def blur_inside(img, mask, sig):
    """Gaussian blur that never mixes in what lies outside of the mask."""
    H, W, K = img.shape; r = int(np.ceil(2.5 * sig)); w = np.exp(-.5 * (np.arange(-r, r + 1) / sig) ** 2).astype(np.float32); t = np.zeros((H, W, K), np.float32); s = np.zeros((H, W), np.float32); o = np.zeros((H, W, K), np.float32)
    for y in nb.prange(H):
        for x in range(W):
            for d in range(-r, r + 1):
                q = x + d
                if 0 <= q < W and mask[y, q]:
                    s[y, x] += w[d + r]
                    for k in range(K): t[y, x, k] += w[d + r] * img[y, q, k]
    for y in nb.prange(H):
        for x in range(W):
            if not mask[y, x]: continue
            z = np.float32(1e-9)
            for d in range(-r, r + 1):
                q = y + d
                if 0 <= q < H and s[q, x] > 0:
                    z += w[d + r] * s[q, x]
                    for k in range(K): o[y, x, k] += w[d + r] * t[q, x, k]
            for k in range(K): o[y, x, k] /= z
    return o

@nb.njit(cache=True)
def seen_depth(a, b, c, F, ha, hb, cell):
    """Height of the front-most surface over a plane, from triangles given in the plane's own coordinates."""
    W, H = int(2 * ha / cell) + 1, int(2 * hb / cell) + 1; z = np.full((H, W), np.float32(-1e9))
    for t in range(len(F)):
        i, j, k = F[t]; ax, ay, bx, by, cx, cy = (a[i] + ha) / cell - .5, (b[i] + hb) / cell - .5, (a[j] + ha) / cell - .5, (b[j] + hb) / cell - .5, (a[k] + ha) / cell - .5, (b[k] + hb) / cell - .5
        d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if abs(d) < 1e-9: continue
        x0, x1 = max(int(np.ceil(min(ax, bx, cx) - .5)), 0), min(int(max(ax, bx, cx) + .5), W - 1); y0, y1 = max(int(np.ceil(min(ay, by, cy) - .5)), 0), min(int(max(ay, by, cy) + .5), H - 1)
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d; v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d
                if u < -.02 or v < -.02 or u + v > 1.02: continue
                h = u * c[i] + v * c[j] + (1 - u - v) * c[k]
                if h > z[y, x]: z[y, x] = h
    return z
