"""Gaussian-splat PLY helpers: read, stand upright (1.85 m, facing +Z, feet at 0), and draw from any side."""
import numpy as np
C0 = 0.28209479177387814
HEIGHT = 1.85

def read(path):
    with open(path, "rb") as f:
        head = b""
        while not head.endswith(b"end_header\n"):
            head += f.readline()
        names = [l.split()[-1].decode() for l in head.splitlines() if l.startswith(b"property")]
        count = int([l for l in head.splitlines() if l.startswith(b"element vertex")][0].split()[-1])
        data = np.frombuffer(f.read(count * 4 * len(names)), np.float32).reshape(count, len(names))
    col = {n: data[:, i] for i, n in enumerate(names)}
    pos = np.stack([col["x"], col["y"], col["z"]], 1).astype(np.float64)
    rgb = np.clip(0.5 + C0 * np.stack([col["f_dc_0"], col["f_dc_1"], col["f_dc_2"]], 1), 0, 1)
    alpha = 1 / (1 + np.exp(-col["opacity"].astype(np.float64)))
    scale = np.exp(np.stack([col["scale_0"], col["scale_1"], col["scale_2"]], 1).astype(np.float64))
    q = np.stack([col["rot_0"], col["rot_1"], col["rot_2"], col["rot_3"]], 1).astype(np.float64); q /= np.linalg.norm(q, axis=1, keepdims=True) + 1e-12
    w, x, y, z = q.T
    R = np.stack([np.stack([1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)], -1),
                  np.stack([2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)], -1),
                  np.stack([2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)], -1)], 1)
    cov = R @ (scale[:, :, None] ** 2 * np.transpose(R, (0, 2, 1)))
    return dict(pos=pos, rgb=rgb, alpha=alpha, cov=cov, scale=scale)

def _blobs(pts, cell=0.012):
    """Separate clusters (feet or head) in a horizontal slice, ignoring specks."""
    from scipy import ndimage as nd
    ij = np.floor((pts[:, [0, 2]] - pts[:, [0, 2]].min(0)) / cell).astype(int); grid = np.zeros(ij.max(0) + 1, bool); grid[tuple(ij.T)] = True
    lab, n = nd.label(nd.binary_closing(nd.binary_dilation(grid), iterations=1)); sizes = nd.sum(grid, lab, range(1, n + 1))
    return int((sizes > 0.15 * sizes.max()).sum()) if n else 0

def _up_axis(p):
    """The longest side, unless it runs through the arms: height has two feet at one end and one head at the other."""
    ext = np.ptp(p, 0); order = np.argsort(-ext)
    for up in order[ext[order] > 0.8 * ext.max()]:
        h = p[:, up]; lo, hi = h.min(), h.max(); q = np.delete(p, up, 1)[:, [0, 0, 1]]
        if {_blobs(q[h < lo + 0.08 * (hi - lo)]), _blobs(q[h > hi - 0.08 * (hi - lo)])} == {1, 2}: return int(up)
    return int(order[0])

def upright(g):
    """Height along Y with the head up, arms along X, toes towards +Z; 1.85 m tall, feet at 0."""
    p = g["pos"]; up = _up_axis(p); rest = [i for i in range(3) if i != up]
    M = np.zeros((3, 3)); M[0, rest[0]] = 1; M[1, up] = 1; M[2, rest[1]] = 1
    if np.linalg.det(M) < 0: M[2] *= -1
    q = p @ M.T; h = q[:, 1]; lo, hi = h.min(), h.max()
    if _blobs(q[h < lo + 0.08 * (hi - lo)]) < _blobs(q[h > hi - 0.08 * (hi - lo)]): M = np.diag([1, -1, -1]) @ M  # two feet belong at the bottom
    # The arms are the long axis of the shoulder band. A tail never reaches that high.
    q = p @ M.T; h = q[:, 1]; lo, hi = h.min(), h.max(); band = q[(h > lo + 0.70 * (hi - lo)) & (h < lo + 0.86 * (hi - lo))][:, [0, 2]]
    band = band - band.mean(0); w, v = np.linalg.eigh(band.T @ band); ax = v[:, -1]; ang = np.arctan2(ax[1], ax[0]); c, s = np.cos(ang), np.sin(ang)
    M = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]]) @ M
    q = p @ M.T; h = q[:, 1]; lo, hi = h.min(), h.max()
    feet = q[h < lo + 0.05 * (hi - lo)]; shin = q[(h > lo + 0.12 * (hi - lo)) & (h < lo + 0.2 * (hi - lo))]
    if feet[:, 2].mean() < shin[:, 2].mean(): M = np.diag([-1, 1, -1]) @ M  # toes point forward
    M[np.abs(M) < 1e-12] = 0
    k = HEIGHT / (hi - lo); q = p @ M.T * k; q[:, 1] -= q[:, 1].min(); body = np.abs(q[:, 1] - 1.0) < 0.15
    q[:, 0] -= np.median(q[body, 0]); q[:, 2] -= np.median(q[body, 2])
    out = dict(g); out["pos"] = q; out["cov"] = M @ g["cov"] @ M.T * k * k; out["scale"] = g["scale"] * k; out["M"] = M; out["k"] = k
    return out

def render(g, yaw_deg, px_per_m=270, size=(420, 540), background=(0.07, 0.07, 0.08), center_y=0.93):
    """Orthographic splat rendering, front-to-back alpha blending, like a splat viewer."""
    W, H = size; a = np.radians(yaw_deg); c, s = np.cos(a), np.sin(a)
    V = np.array([[c, 0, -s], [0, 1, 0], [s, 0, c]])  # camera turned by yaw around Y, looking down -Z
    p = g["pos"] @ V.T; cov = V @ g["cov"] @ V.T
    x = p[:, 0] * px_per_m + W / 2; y = (center_y - p[:, 1]) * px_per_m + H / 2; depth = p[:, 2]
    a2, b2, d2 = cov[:, 0, 0] * px_per_m ** 2 + 0.3, -cov[:, 0, 1] * px_per_m ** 2, cov[:, 1, 1] * px_per_m ** 2 + 0.3
    det = a2 * d2 - b2 * b2; ia, ib, idd = d2 / det, -b2 / det, a2 / det
    r = np.clip(np.ceil(3 * np.sqrt(np.maximum(a2, d2))), 1, 14).astype(int)
    keep = (g["alpha"] > 0.02) & (x > -r) & (x < W + r) & (y > -r) & (y < H + r)
    pix, wgt, dep, col = [], [], [], []
    for R in np.unique(r[keep]):
        idx = np.where(keep & (r == R))[0]
        for lo in range(0, len(idx), 40000):
            j = idx[lo:lo + 40000]; ox, oy = np.meshgrid(np.arange(-R, R + 1), np.arange(-R, R + 1)); ox, oy = ox.ravel(), oy.ravel()
            px = np.floor(x[j])[:, None] + ox[None]; py = np.floor(y[j])[:, None] + oy[None]; dx = px + 0.5 - x[j][:, None]; dy = py + 0.5 - y[j][:, None]
            al = g["alpha"][j][:, None] * np.exp(-0.5 * (ia[j][:, None] * dx * dx + 2 * ib[j][:, None] * dx * dy + idd[j][:, None] * dy * dy))
            m = (al > 1 / 255) & (px >= 0) & (px < W) & (py >= 0) & (py < H)
            pix.append((py * W + px)[m].astype(np.int64)); wgt.append(np.minimum(al[m], 0.99)); dep.append(np.broadcast_to(depth[j][:, None], m.shape)[m]); col.append(np.broadcast_to(j[:, None], m.shape)[m])
    pix, al, dep, gid = map(np.concatenate, (pix, wgt, dep, col))
    order = np.lexsort((-dep, pix)); pix, al, gid = pix[order], al[order], gid[order]
    lt = np.log1p(-al); cs = np.cumsum(lt); start = np.r_[0, np.where(np.diff(pix) != 0)[0] + 1]; seg = np.repeat(start, np.diff(np.r_[start, len(pix)]))
    before = cs - lt - np.where(seg > 0, cs[np.maximum(seg - 1, 0)], 0.0); w = al * np.exp(before)
    img = np.zeros((H * W, 3)); 
    for ch in range(3): img[:, ch] = np.bincount(pix, w * g["rgb"][gid, ch], H * W)
    cover = np.bincount(pix, w, H * W); img += (1 - cover)[:, None] * np.array(background)
    return np.clip(img.reshape(H, W, 3), 0, 1)
