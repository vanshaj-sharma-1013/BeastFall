"""Cuts a triangle mesh into few, compact pieces that unwrap with little stretching."""
import heapq, numpy as np

def neighbours(F):
    """The triangle across each of the three edges (0-1, 1-2, 2-0), or -1."""
    E = np.sort(np.r_[F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]], 1).astype(np.int64); k = E[:, 0] * (F.max() + 1) + E[:, 1]; T = len(F); o = np.argsort(k, kind="stable"); ks = k[o]; nb = np.full(3 * T, -1); same = np.nonzero(ks[1:] == ks[:-1])[0]
    nb[o[same]] = o[same + 1] % T; nb[o[same + 1]] = o[same] % T; return nb.reshape(3, T).T

def cut(V, F, cone=62.0, smallest=60, first=()):
    """Chart number of every triangle. `first` are places (x, y, z) where the first charts start."""
    T = len(F); nb = neighbours(F); n = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]]); area = np.linalg.norm(n, axis=1) / 2 + 1e-12; mid = V[F].mean(1); s = n / 2
    ok = nb >= 0; L = np.linalg.norm(V[F] - V[F[:, [1, 2, 0]]], axis=2)
    for _ in range(6): s = s * .5 + .5 * (s[np.where(ok, nb, 0)] * ok[..., None]).sum(1) / np.maximum(ok.sum(1), 1)[:, None]
    s /= np.linalg.norm(s, axis=1, keepdims=True) + 1e-20; raw = n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-20)
    lab = np.full(T, -1); flat = np.where(ok, (s[np.where(ok, nb, 0)] * s[:, None]).sum(2), 0).min(1); limit = np.cos(np.radians(cone)); c = 0
    def grow(seed):
        N = s[seed] * area[seed]; q = [(0.0, seed)]; got = 0
        while q:
            _, t = heapq.heappop(q)
            if lab[t] >= 0: continue
            u = N / np.linalg.norm(N)
            if t != seed and (s[t] @ u < limit or raw[t] @ u < -.2): continue
            lab[t] = c; got += 1; N = N + s[t] * area[t]
            for o in nb[t]:
                if o >= 0 and lab[o] < 0: heapq.heappush(q, (1 - s[o] @ (N / np.linalg.norm(N)) + .8 * np.linalg.norm(mid[o] - mid[seed]), o))
        return got
    for p in first:
        t = int(np.argmin(np.linalg.norm(mid - np.array(p), axis=1)))
        if lab[t] < 0: grow(t); c += 1
    for t in np.argsort(-flat - .0 * area):
        if lab[t] < 0: grow(int(t)); c += 1
    # Crumbs join the neighbour they share the longest border with.
    while True:
        size = np.bincount(lab, minlength=c); order = [k for k in np.argsort(size) if 0 < size[k] < smallest]; joined = 0
        members = {}; [members.setdefault(l, []).append(t) for t, l in enumerate(lab.tolist())]
        for k in order:
            border = {}
            for t in members.get(k, []):
                for e in range(3):
                    o = nb[t, e]
                    if o >= 0 and lab[o] != k: border[lab[o]] = border.get(lab[o], 0) + L[t, e]
            if not border: continue
            to = max(border, key=border.get); lab[members[k]] = to; members[to] = members.get(to, []) + members[k]; members[k] = []; joined += 1
        if not joined: break
    # A chart must be one disc: rings and tubes are cut apart in the middle of their longest side.
    def discs():
        global_c = lab.max() + 1; again = False
        for k in np.unique(lab):
            t = np.nonzero(lab == k)[0]; v = np.unique(F[t]); inner = sum(1 for a in t for o in nb[a] if o >= 0 and lab[o] == k) // 2; edges = 3 * len(t) - inner
            if len(v) - edges + len(t) < 1 and len(t) > 8:
                p = mid[t] - mid[t].mean(0); w, a = np.linalg.eigh(p.T @ p); side = p @ a[:, -1] > 0
                if side.any() and not side.all(): lab[t[side]] = global_c; global_c += 1; again = True
        return again
    for _ in range(6):
        if not discs(): break
        # splitting may leave separate parts under one number
        lab = parts(lab, nb)
    lab = parts(lab, nb); return np.unique(lab, return_inverse=True)[1]

def parts(lab, nb):
    out = np.full(len(lab), -1); c = 0
    for t in range(len(lab)):
        if out[t] >= 0: continue
        st = [t]; out[t] = c
        while st:
            a = st.pop()
            for o in nb[a]:
                if o >= 0 and out[o] < 0 and lab[o] == lab[t]: out[o] = c; st.append(o)
        c += 1
    return out
