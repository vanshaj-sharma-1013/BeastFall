"""Fast helpers on voxel grids (numba, several threads at once)."""
import numpy as np, numba as nb
INF = np.float32(1e12)

@nb.njit(parallel=True, fastmath=True, cache=True)
def edt2(src):
    """Squared distance, in voxels, from every voxel to the nearest True one."""
    nx, ny, nz = src.shape; d = np.empty(src.shape, np.float32)
    for i in nb.prange(nx):
        for j in range(ny):
            last = -10 ** 6
            for k in range(nz):
                if src[i, j, k]: last = k
                d[i, j, k] = np.float32(k - last)
            last = 10 ** 6
            for k in range(nz - 1, -1, -1):
                if src[i, j, k]: last = k
                e = min(d[i, j, k], np.float32(last - k)); d[i, j, k] = e * e if e < 10 ** 5 else INF
    for axis in range(2):
        n, m = (ny, nx) if axis == 0 else (nx, ny)
        for o in nb.prange(m):
            f = np.empty(n, np.float32); v = np.empty(n, np.int64); z = np.empty(n + 1, np.float64)
            for k in range(nz):
                any_ = False
                for q in range(n):
                    f[q] = d[o, q, k] if axis == 0 else d[q, o, k]
                    if f[q] < INF: any_ = True
                if not any_: continue
                r = -1
                for q in range(n):
                    if f[q] >= INF: continue
                    if r < 0: r = 0; v[0] = q; z[0] = -1e18; z[1] = 1e18; continue
                    while True:
                        p = v[r]; s = ((f[q] + q * q) - (f[p] + p * p)) / (2.0 * (q - p))
                        if s <= z[r] and r > 0: r -= 1
                        else: break
                    if s <= z[r]: v[r] = q; z[r + 1] = 1e18
                    else: r += 1; v[r] = q; z[r] = s; z[r + 1] = 1e18
                r = 0
                for q in range(n):
                    while z[r + 1] < q: r += 1
                    w = np.float32((q - v[r]) ** 2 + f[v[r]])
                    if axis == 0: d[o, q, k] = w
                    else: d[q, o, k] = w
    return d

@nb.njit(parallel=True, cache=True)
def ends_on(solid):
    """How many of the 26 directions end on something solid."""
    nx, ny, nz = solid.shape; out = np.zeros(solid.shape, np.uint8)
    for dx in range(-1, 2):
        for dy in range(-1, 2):
            for dz in range(-1, 2):
                if dx == 0 and dy == 0 and dz == 0: continue
                hit = solid.copy()
                if dx != 0:
                    for step in range(1, nx):
                        i = step if dx > 0 else nx - 1 - step; p = i - dx
                        for j in nb.prange(ny):
                            pj = j - dy
                            if pj < 0 or pj >= ny: continue
                            for k in range(nz):
                                pk = k - dz
                                if 0 <= pk < nz and hit[p, pj, pk]: hit[i, j, k] = True
                elif dy != 0:
                    for i in nb.prange(nx):
                        for step in range(1, ny):
                            j = step if dy > 0 else ny - 1 - step; pj = j - dy
                            for k in range(nz):
                                pk = k - dz
                                if 0 <= pk < nz and hit[i, pj, pk]: hit[i, j, k] = True
                else:
                    for i in nb.prange(nx):
                        for j in range(ny):
                            for step in range(1, nz):
                                k = step if dz > 0 else nz - 1 - step
                                if hit[i, j, k - dz]: hit[i, j, k] = True
                for i in nb.prange(nx):
                    for j in range(ny):
                        for k in range(nz): out[i, j, k] += hit[i, j, k]
    return out

@nb.njit(parallel=True, cache=True)
def _sweep(room, lab):
    nx, ny, nz = room.shape; got = np.zeros(max(nx, ny), np.int64)
    for i in nb.prange(nx):
        for r in range(2):
            for jj in range(ny):
                j = jj if r == 0 else ny - 1 - jj; pj = j - 1 if r == 0 else j + 1
                for k in range(nz):
                    if room[i, j, k] and not lab[i, j, k] and ((0 <= pj < ny and lab[i, pj, k]) or (k > 0 and lab[i, j, k - 1])): lab[i, j, k] = True; got[i] += 1
                for k in range(nz - 2, -1, -1):
                    if room[i, j, k] and not lab[i, j, k] and lab[i, j, k + 1]: lab[i, j, k] = True; got[i] += 1
    for j in nb.prange(ny):
        for r in range(2):
            for ii in range(nx):
                i = ii if r == 0 else nx - 1 - ii; pi = i - 1 if r == 0 else i + 1
                if not 0 <= pi < nx: continue
                for k in range(nz):
                    if room[i, j, k] and not lab[i, j, k] and lab[pi, j, k]: lab[i, j, k] = True; got[j] += 1
    return got.sum()

def flood(room, seeds):
    """Everything in `room` that can be reached from the seeds."""
    lab = seeds & room
    while _sweep(room, lab): pass
    return lab

@nb.njit(cache=True)
def meet(D, marks, room, levels=4.0):
    """Watershed: the marked areas grow into `room`, widest places first, and meet in the narrowest."""
    nx, ny, nz = D.shape; top = 511; head = np.full(top + 1, -1, np.int64); lab = marks.copy(); f = lab.ravel(); r = room.ravel(); d = D.ravel(); nxt = np.zeros(f.size, np.int32)
    step = np.array([nz * ny, -nz * ny, nz, -nz, 1, -1])
    lev = lambda i: min(top, int(d[i] * levels))
    for i in range(1, nx - 1):
        for j in range(1, ny - 1):
            for k in range(1, nz - 1):
                q = (i * ny + j) * nz + k
                if f[q] == 0: continue
                edge = False
                for s in step:
                    if f[q + s] == 0 and r[q + s]: edge = True
                if edge: L = lev(q); nxt[q] = head[L]; head[L] = q
    L = top
    while L >= 0:
        q = head[L]
        if q < 0: L -= 1; continue
        head[L] = nxt[q]; k = q % nz; j = (q // nz) % ny; i = q // (nz * ny)
        if i == 0 or j == 0 or k == 0 or i == nx - 1 or j == ny - 1 or k == nz - 1: continue
        for s in step:
            u = q + s
            if f[u] == 0 and r[u]: f[u] = f[q]; M = min(L, lev(u)); nxt[u] = head[M]; head[M] = u
    return lab

@nb.njit(parallel=True, cache=True)
def near(a, r2, d):
    """d <= r2 as a mask, or'ed with a."""
    nx, ny, nz = a.shape; o = np.empty(a.shape, np.bool_)
    for i in nb.prange(nx):
        for j in range(ny):
            for k in range(nz): o[i, j, k] = a[i, j, k] or d[i, j, k] <= r2
    return o

@nb.njit(parallel=True, cache=True)
def dilate(a, full):
    """One step larger, over 6 (or all 26) neighbours."""
    nx, ny, nz = a.shape; o = a.copy()
    for i in nb.prange(1, nx - 1):
        for j in range(1, ny - 1):
            for k in range(1, nz - 1):
                if o[i, j, k]: continue
                if a[i - 1, j, k] or a[i + 1, j, k] or a[i, j - 1, k] or a[i, j + 1, k] or a[i, j, k - 1] or a[i, j, k + 1]: o[i, j, k] = True
                elif full:
                    hit = False
                    for x in range(-1, 2):
                        for y in range(-1, 2):
                            for z in range(-1, 2):
                                if a[i + x, j + y, k + z]: hit = True
                    o[i, j, k] = hit
    return o

@nb.njit(parallel=True, fastmath=True, cache=True)
def blur(a, w0, w1, w2):
    """Gaussian blur with a 5-tap kernel along each axis."""
    nx, ny, nz = a.shape; t = np.zeros(a.shape, np.float32); o = np.zeros(a.shape, np.float32)
    for i in nb.prange(nx):
        for j in range(ny):
            for k in range(2, nz - 2): t[i, j, k] = w0 * a[i, j, k] + w1 * (np.float32(a[i, j, k - 1]) + a[i, j, k + 1]) + w2 * (np.float32(a[i, j, k - 2]) + a[i, j, k + 2])
    for i in nb.prange(nx):
        for j in range(2, ny - 2):
            for k in range(nz): o[i, j, k] = w0 * t[i, j, k] + w1 * (t[i, j - 1, k] + t[i, j + 1, k]) + w2 * (t[i, j - 2, k] + t[i, j + 2, k])
    for i in nb.prange(2, nx - 2):
        for j in range(ny):
            for k in range(nz): t[i, j, k] = w0 * o[i, j, k] + w1 * (o[i - 1, j, k] + o[i + 1, j, k]) + w2 * (o[i - 2, j, k] + o[i + 2, j, k])
    return t

@nb.njit(cache=True)
def stamp_discs(skin, P, U1, U2, n1, n2, lo, vs):
    """Marks the voxels each splat covers: a disc with half axes U1 and U2 around P."""
    sh = skin.shape
    for j in range(len(P)):
        a, b = n1[j], n2[j]
        for x in range(-a, a + 1):
            fx = x / a if a else 0.0
            for y in range(-b, b + 1):
                fy = y / b if b else 0.0
                if fx * fx + fy * fy > 1.001: continue
                i0 = int((P[j, 0] + fx * U1[j, 0] + fy * U2[j, 0] - lo[0]) / vs); i1 = int((P[j, 1] + fx * U1[j, 1] + fy * U2[j, 1] - lo[1]) / vs); i2 = int((P[j, 2] + fx * U1[j, 2] + fy * U2[j, 2] - lo[2]) / vs)
                if 0 <= i0 < sh[0] and 0 <= i1 < sh[1] and 0 <= i2 < sh[2]: skin[i0, i1, i2] = True
