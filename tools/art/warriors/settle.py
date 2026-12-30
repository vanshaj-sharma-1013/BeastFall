"""Moves the skin of a dense body to where a splat viewer shows it. settle.py <libs> <out>  (from <out>_first.npz)
A look along every corner's normal finds the depth at which the picture becomes solid; a second look from behind tells how
thick the part is. Sheets and rims thinner than 3.6 mm get padded. Corners slide along the skin to stay evenly spread, so
rods and tips do not shrink the way plain smoothing makes them."""
import os, sys, time
if __name__ == "__main__": sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np, numba as nb, texel; from scipy.sparse import coo_matrix, diags, identity; from scipy.sparse.linalg import splu; from scipy.spatial import cKDTree

@nb.njit(parallel=True, fastmath=True, cache=True)
def calm(V, N, ptr, idx, sc, sh):
    """Bilateral smoothing: evens out bumps lower than about `sh`, keeps edges that are higher."""
    n = len(V); o = V.copy()
    for i in nb.prange(n):
        s = 0.0; w = 0.0
        for a in range(ptr[i], ptr[i + 1]):
            j = idx[a]
            for b in range(ptr[j], ptr[j + 1]):
                k = idx[b]; dx, dy, dz = V[k, 0] - V[i, 0], V[k, 1] - V[i, 1], V[k, 2] - V[i, 2]; h = dx * N[i, 0] + dy * N[i, 1] + dz * N[i, 2]; r2 = dx * dx + dy * dy + dz * dz
                if N[i, 0] * N[k, 0] + N[i, 1] * N[k, 1] + N[i, 2] * N[k, 2] < .2: continue
                q = np.exp(-r2 / (2 * sc * sc) - h * h / (2 * sh * sh)); s += q * h; w += q
        if w > 0:
            for c in range(3): o[i, c] = V[i, c] + N[i, c] * s / w
    return o

@nb.njit(parallel=True, fastmath=True, cache=True)
def pits(V, N, ptr, idx, bulk, spent, most, low):
    """Raises corners whose neighbours all lie higher to about the lowest of them, like water filling a hole. A crease drains and stays."""
    n = len(V); o = V.copy()
    for i in nb.prange(n):
        if bulk[i] <= 0 or spent[i] >= most: continue
        a1 = 1e9; a2 = 1e9; a3 = 1e9; m = 0.0; c = 0
        for a in range(ptr[i], ptr[i + 1]):
            j = idx[a]; h = (V[j, 0] - V[i, 0]) * N[i, 0] + (V[j, 1] - V[i, 1]) * N[i, 1] + (V[j, 2] - V[i, 2]) * N[i, 2]; m += h; c += 1
            if h < a1: a3 = a2; a2 = a1; a1 = h
            elif h < a2: a3 = a2; a2 = h
            elif h < a3: a3 = h
        h = (a1 + a2 + a3) / 3 if c > 3 else 0.0
        if h > low:
            h = min(h * .9 * bulk[i], most - spent[i]); spent[i] += h
            for k in range(3): o[i, k] += N[i, k] * h
    return o

def thickness(V, n):
    """How far it is from every corner straight through to the skin on the other side (at most 16 mm)."""
    tree = cKDTree(V); out = np.full(len(V), .016); left = np.arange(len(V))
    for h in (.0015, .004, .0065, .009, .0115, .014):
        r, j = tree.query(V[left] - n[left] * h, workers=-1, distance_upper_bound=.0034); ok = np.isfinite(r); jj = np.where(ok, j, 0); ok &= (n[jj] * n[left]).sum(1) < -.1
        out[left[ok]] = np.maximum(((V[left] - V[jj]) * n[left]).sum(1)[ok], 0); left = left[~ok]
    return out

def untangle(V, F, W, rounds=24):
    """Crumbs and beads at thin edges and on the ends of spikes: where the skin around a corner faces every way, it is evened out."""
    def mess_of(V, F, W, n0):
        f = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); ar = np.linalg.norm(f, axis=1); n = np.stack([sum(np.bincount(F[:, q], f[:, c], n0) for q in range(3)) for c in range(3)], 1); a = sum(np.bincount(F[:, q], ar, n0) for q in range(3))
        for _ in range(2): n = .4 * n + .6 * (W @ n); a = .4 * a + .6 * (W @ a)
        return np.clip((.62 - np.linalg.norm(n, axis=1) / (a + 1e-20)) / .22, 0, 1)
    hot = mess_of(V, F, W, len(V)) > 0
    for _ in range(6): hot = (W @ hot.astype(np.float32)) > 0
    ids = np.nonzero(hot)[0]; new = np.full(len(V), -1); new[ids] = np.arange(len(ids)); Fs = F[hot[F].all(1)]; Fs = new[Fs]; Ws = W[ids][:, ids].tocsr(); row = np.asarray(Ws.sum(1)).ravel(); Ws = (diags(1 / np.maximum(row, 1e-9)) @ Ws).tocsr(); inner = row > .999; P = V[ids]     # only the messy places and what lies around them
    for k in range(rounds):
        m = mess_of(P, Fs, Ws, len(P)) * inner
        if m.max() <= 0: break
        L = Ws @ P - P; P = P + .6 * L * m[:, None]; L = Ws @ P - P; P = P - .30 * L * m[:, None] * (k < rounds - 4)
    V = V.copy(); V[ids] = P; return V

def drape(V, W, on, hold=.006):
    """Skin made of many faint splats starts out lumpy, because a look goes deeper into it here and less deep there. A smooth
    sheet is laid over such a place: it joins the firm skin around it without a kink and follows the lumps only on the whole."""
    ids = np.nonzero(on)[0]
    if not len(ids): return V
    L = (W - identity(len(V), format="csr")).tocsr(); rows = np.nonzero((W @ on.astype(np.float32) > 0) | on)[0]; Lr = L[rows]; A = Lr[:, ids].tocsc(); rest = V.copy(); rest[ids] = 0; b = -(Lr @ rest); M = (A.T @ A + hold * identity(len(ids))).tocsc(); lu = splu(M, permc_spec="MMD_AT_PLUS_A", diag_pivot_thresh=0.0, options=dict(SymmetricMode=True)); out = V.copy()
    for c in range(3): out[ids, c] = lu.solve(np.asarray(A.T @ b[:, c]).ravel() + hold * V[ids, c])
    return out

def settle(V, F, W, normals, splats, rounds=4, face=None, faint=None):
    S = texel.Splats(splats); pad = thick = None; T = time.time(); soft = None
    if faint is not None and faint.any():
        soft = faint.astype(float)
        for _ in range(26): soft = .4 * soft + .6 * (W @ soft)
        loose = soft > .16; V = drape(V, W, loose); soft = np.clip(soft / .16, 0, 1)
    ptr, idx = W.indptr.astype(np.int64), W.indices.astype(np.int64)
    for k in range(rounds):
        n = normals(V); _, cov, front = S.look(V, n, .008, .010); seen = (cov > .5) & (front > -.0099)
        if k % 2 == 0:
            thick = thickness(V, n); thick = .5 * thick + .5 * (W @ thick); need = np.clip((.0036 - thick + 2 * (0 if pad is None else pad)) / 2, .0003, .0018); pad = need if pad is None else .5 * pad + .5 * need
            for _ in range(3): pad = .5 * pad + .5 * (W @ pad)
        d = np.where(seen, front + pad, 0).clip(-.0035, .0035); w = seen + 1e-3
        if soft is not None: d = d * (1 - soft)
        for _ in range(2 if k < rounds - 1 else 1): d = (.5 * w * d + .5 * (W @ (w * d))) / (.5 * w + .5 * (W @ w))
        V = V + n * d[:, None]; lost = np.nonzero(~seen & (cov < .25))[0]
        if len(lost) and soft is not None: lost = lost[soft[lost] < .5]
        if len(lost): V[lost] = (W @ V)[lost]                                                          # corners that hang in the air shrink back
        for _ in range(2): n = normals(V); L = W @ V - V; V = V + .5 * (L - (L * n).sum(1)[:, None] * n)
    solid = thick.copy()
    for _ in range(4): solid = .5 * solid + .5 * (W @ solid)
    if soft is not None: V = drape(V, W, loose, .012)
    bulk = np.clip((solid - .009) / .005, 0, 1)                                                        # 0 on cloth, rims, claws and spikes, 1 on the body
    if soft is not None: bulk = bulk * (1 - soft)
    face_ = np.zeros(len(V)) if face is None else np.clip((face[3] - np.linalg.norm((V - face[:3]) / [1, 1.15, 1], axis=1)) / .015, 0, 1)
    spent = np.zeros(len(V))                                                                           # pits, where dark hair let the look through
    for k in range(45):
        if k % 3 == 0: U = .5 * V + .5 * (W @ V); n = normals(U)
        V = pits(V, n, ptr, idx, bulk * (.55 + .25 * face_), spent, .0042, .00013)
        if k % 6 == 5: L = W @ V - V; f = (spent > 0) * np.clip(spent / .001, 0, 1); f = .5 * f + .5 * (W @ f); V = V + .5 * L * f[:, None]
    for turns, wide, most, where in ((1, 6, .002, .6 * bulk * (1 - face_)), (1, 5, .0018, bulk * face_)):                   # what is still lower than the skin around it: gently on the body, thoroughly on the face
        if where.max() <= 0: continue
        for _ in range(turns):
            U = V
            for _ in range(wide): U = .5 * U + .5 * (W @ U)
            n = normals(U); s = ((U - V) * n).sum(1).clip(0, most) * .85 * where; s = .5 * s + .5 * (W @ s); V = V + n * s[:, None]
    for _ in range(3): n = normals(V); C = calm(V, n, ptr, idx, .004, .0009); V = V + (C - V) * (.25 + .75 * bulk)[:, None]
    V = untangle(V, F, W)
    for _ in range(2): n = normals(V); L = W @ V - V; V = V + .5 * (L - (L * n).sum(1)[:, None] * n)
    return V, normals(V), "bulk %.0f%%, pits filled %.1f%%, settled %.0fs, last move %.2f mm, seen %.0f%%" % (100 * (bulk > .5).mean(), 100 * (spent > .0005).mean(), time.time() - T, 1000 * np.abs(d).mean(), 100 * seen.mean())

if __name__ == "__main__":
    out = sys.argv[2]; q = np.load(out + "_first.npz"); V, F = q["v"].astype(np.float64), q["f"].astype(np.int64)
    def normals(V):
        n = np.zeros_like(V); f = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
        for k in range(3):
            for c in range(3): n[:, c] += np.bincount(F[:, k], f[:, c], len(V))
        return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-20)
    E = np.r_[F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]; W = coo_matrix((np.ones(2 * len(E)), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 0]])), shape=(len(V), len(V))).tocsr(); W.data[:] = 1; W = (diags(1 / np.asarray(W.sum(1)).ravel()) @ W).tocsr()
    import cuts; V, n, info = settle(V, F, W, normals, out + "_splats.npz", face=cuts.face(os.path.basename(out)), faint=q["faint"] if "faint" in q.files else None); np.savez(out + "_body.npz", v=V.astype(np.float32), f=F.astype(np.int32), n=n.astype(np.float32), thin=q["thin"], hand_x=q["hand_x"]); print(os.path.basename(out), info, "corners", len(V))
