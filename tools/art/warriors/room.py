"""Makes room where the outline of a flattened part comes too close to another part: an edge there would show a stranger's colour.
As a program: room.py <libs> <x_low.npz> ... corrects finished files."""
import sys, os
if __name__ == "__main__": sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np, texel

def outline(UV, F, H):
    q = np.round(UV * H * 64).astype(np.int64).reshape(-1, 2); k = np.c_[F.reshape(-1), q]; _, c = np.unique(k, axis=0, return_inverse=True); c = c.reshape(-1, 3)      # corner -> its point in the texture
    a = np.stack([c, np.roll(c, -1, 1)], -1).reshape(-1, 2); s = np.sort(a, 1); _, i, n = np.unique(s, axis=0, return_index=True, return_counts=True); i = i[n == 1]; return c, i // 3, i % 3
def strangers(UV, V, F, c, t, k, H, offs, far=6.0):
    """Places along the outline with somebody else's texel close by: which edge, where along it, how deep."""
    pos, _, tid, _ = texel.raster(UV, V, V, F, H, .01); k2 = (k + 1) % 3; A, B, C = [UV[t, q] * H for q in (k, k2, (k + 2) % 3)]; d = B - A; ln = np.linalg.norm(d, axis=1) + 1e-9; o = np.stack([d[:, 1], -d[:, 0]], 1) / ln[:, None]; o *= np.where(((C - A) * o).sum(1) > 0, -1, 1)[:, None]
    n = np.maximum(np.ceil(ln).astype(int), 1); i = np.repeat(np.arange(len(t)), n); s = (np.concatenate([np.arange(m) for m in n]) + .5) / n[i]; w = V[F[t[i], k[i]]] * (1 - s)[:, None] + V[F[t[i], k2[i]]] * s[:, None]; lack = np.zeros(len(i))
    for off in offs: p = A[i] + d[i] * s[:, None] + o[i] * off; x, y = np.floor(p[:, 0]).astype(int).clip(0, H - 1), np.floor(H - p[:, 1]).astype(int).clip(0, H - 1); u = tid[y, x]; hit = (u >= 0) & (np.linalg.norm(pos[y, x] - w, axis=1) > far); lack[hit] = np.maximum(lack[hit], offs[-1] + .4 - off)
    return i, s, lack, o
def make_room(UV, V, F, H=2048, offs=(.5, 1.2, 2.0), rounds=24, say=print):
    UV = UV.astype(np.float64).copy(); V = V.astype(np.float64) * 1000; c, t, k = outline(UV, F, H); n = c.max() + 1; P = np.zeros((n, 2)); P[c.reshape(-1)] = UV.reshape(-1, 2) * H; P0 = P.copy(); k2 = (k + 1) % 3; first = None
    turn = lambda P: (lambda a, b, d: (b[:, 0] - a[:, 0]) * (d[:, 1] - a[:, 1]) - (d[:, 0] - a[:, 0]) * (b[:, 1] - a[:, 1]))(P[c[:, 0]], P[c[:, 1]], P[c[:, 2]]); A0 = turn(P); least = (1e9, 0)
    for r in range(rounds):
        i, s, lack, o = strangers(P[c] / H, V, F, c, t, k, H, offs); bad = lack > 0
        if first is None: first = len(np.unique(i[bad]))
        if len(i[bad]) < least[0]: least = (len(i[bad]), r)
        if not bad.any() or r - least[1] > 4: break
        M, W = np.zeros((n, 2)), np.zeros(n)
        for e, share in ((c[t[i], k[i]], 1 - s), (c[t[i], k2[i]], s)): w = np.where(bad, share * lack, 0); np.add.at(M, e, -o[i] * w[:, None]); np.add.at(W, e, w)
        m = W > 0; step = np.zeros((n, 2)); step[m] = M[m] / (np.linalg.norm(M[m], axis=1)[:, None] + 1e-9) * np.minimum(W[m] * .5, .45)[:, None]; Q = P + step; far = np.linalg.norm(Q - P0, axis=1); Q = P0 + (Q - P0) * np.minimum(1, 5.0 / np.maximum(far, 1e-9))[:, None]
        for _ in range(4):                                         # no triangle may fold over or lose its texture
            A = turn(Q); w = (A * np.sign(A0) < .25 * np.abs(A0)) & (np.abs(A0) > .2)
            if not w.any(): break
            Q[np.unique(c[w])] = P[np.unique(c[w])]
        P = Q
    i, s, lack, o = strangers(P[c] / H, V, F, c, t, k, H, offs); say("room made: %d edges stood too close, %d are left, moved by up to %.1f texels" % (first, len(np.unique(i[lack > 0])), np.linalg.norm(P - P0, axis=1).max())); return P[c] / H
if __name__ == "__main__":
    for f in sys.argv[2:]:
        d = dict(np.load(f)); d["uv"] = make_room(d["uv"], d["v"], d["f"], say=lambda s: print(f, s)).astype(np.float32); np.savez(f, **d)
