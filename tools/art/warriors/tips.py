"""Finds the pointed ends of a dense body: claws, spikes, ear tips, beak, cloth corners.
tips.py <libs> <in.npz> <out.npy>  ->  rows of x y z and the direction the point looks, in metres.
A corner is a tip when the skin around it lies all on one side: its middle is far from the corner (edge of a sheet .42 R,
end of a rod about .5 R, corner of a sheet .6 R)."""
import sys; sys.path.insert(0, sys.argv[1]); import numpy as np; from scipy.spatial import cKDTree
def lean(V, N, F, R):
    """Vector from the area-weighted middle of the skin within R to each corner."""
    ar = np.linalg.norm(np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]), axis=1) / 6; w = sum(np.bincount(F[:, k], ar, len(V)) for k in range(3)); h = R / 4
    key = np.floor(V / h).astype(np.int64); _, inv = np.unique(key, axis=0, return_inverse=True); inv = inv.ravel(); W = np.bincount(inv, w); m = np.stack([np.bincount(inv, w * V[:, k]) / W for k in range(3)], 1); q = cKDTree(m)
    out = np.zeros((len(V), 3))
    for s in range(0, len(V), 40000):
        P = V[s:s + 40000]; L = q.query_ball_point(P, R, workers=-1, return_sorted=False); n = np.fromiter(map(len, L), int, len(P)); flat = np.concatenate([np.asarray(l, dtype=np.int64) for l in L]); own = np.repeat(np.arange(len(P)), n); T = np.bincount(own, W[flat], len(P)); out[s:s + 40000] = P - np.stack([np.bincount(own, W[flat] * m[flat, k], len(P)) for k in range(3)], 1) / T[:, None]
    return out
def find(V, N, F, R=.010, need=.0044, apart=.010):
    e = lean(V, N, F, R); r = np.linalg.norm(e, axis=1); good = np.nonzero((r > need) & ((e * N).sum(1) > .35 * r))[0]; o = good[np.argsort(-r[good])]; keep = []; t = cKDTree(V)
    for i in o:
        if not keep or np.linalg.norm(V[keep] - V[i], axis=1).min() > apart: keep.append(i)
    out = []
    for i in keep: d = e[i] / r[i]; j = np.array(t.query_ball_point(V[i], .005)); k = j[np.argmax((V[j] - V[i]) @ d)]; out.append([*V[k], *d, r[i]])
    return np.array(out).reshape(-1, 7), r
if __name__ == "__main__":
    d = np.load(sys.argv[2]); T, r = find(d["v"].astype(float), d["n"].astype(float), d["f"]); np.save(sys.argv[3], T); print(sys.argv[2].split("_shape")[0], "tips", len(T), "largest", np.sort(r)[-4:].round(4), "share over 4.2/4.6/5.0 mm", [int((T[:, 6] > q).sum()) for q in (.0044, .0046, .005, .0055)])
