"""Paints on the baked texture through canvases, at twice the texture's size."""
import numpy as np, texel; from scipy import ndimage as nd; from PIL import Image
from face import ss

class Paint:
    def __init__(s, out):
        s.out = out; L = np.load(out + "_low.npz"); B = np.load(out + "_base.npz"); s.base = B["img"].astype(np.float32); s.mask = B["mask"]; s.size = s.base.shape[0]; s.L = L; s.bpos, s.bnrm = B["pos"], B["nrm"]
        pos, nrm, tid, far = texel.raster(L["uv"].astype(np.float64), L["v"].astype(np.float64), L["n"].astype(np.float64), L["f"], s.size * 2, 3.2); s.pos, s.nrm, s.has = pos, nrm, tid >= 0; q = np.r_[L["piece"] if "piece" in L.files else np.zeros(len(L["f"]), int), 0] > 0; s.own = q[B["tid"]] & s.mask; q = np.r_[(L["piece"] > 0) & ~L["soft"] if "soft" in L.files else np.zeros(len(L["f"]), bool), False]; s.firm = q[B["tid"]] & s.mask; s.done = np.zeros((s.size, s.size), bool); s.sel = None
    def pick(s, where):
        """Chooses the texels to work on: a function of their places in mm."""
        s.put(); p = s.bpos * 1000; m = s.mask & ~s.firm & where(p[..., 0], p[..., 1], p[..., 2]); s.block = m; big = np.repeat(np.repeat(m, 2, 0), 2, 1) & s.has; s.at = np.nonzero(big); s.p = s.pos[s.at].astype(float) * 1000; s.n = s.nrm[s.at].astype(float); s.col = s.base[s.at[0] // 2, s.at[1] // 2].astype(float); s.sel = True; return s
    def put(s):
        """Back into the texture, four fine texels to one."""
        if not s.sel: return
        H = s.size; k = (s.at[0] // 2) * H + s.at[1] // 2; n = np.bincount(k, minlength=H * H); ok = n > 0; flat = s.base.reshape(-1, 3)
        for c in range(3): v = np.bincount(k, s.col[:, c], H * H); flat[ok, c] = (v[ok] / n[ok]).astype(np.float32)
        s.sel = None
    def through(s, cv, img, mask, facing=(.03, .22), deep=3.0):
        """Everything the canvas sees takes the canvas' colours, as far as the mask says."""
        a, b, c = cv.local(s.p); f = s.n @ cv.n; m = (np.abs(a) < cv.half[0]) & (np.abs(b) < cv.half[1]) & (f > facing[0]); i = np.nonzero(m)[0]; cell = .5
        A, B, C = cv.local(s.L["v"].astype(float) * 1000); F = s.L["f"].astype(np.int64); near = ((np.abs(A) < cv.half[0] + 20) & (np.abs(B) < cv.half[1] + 20))[F].any(1); z = texel.seen_depth(A, B, C, F[near], float(cv.half[0]), float(cv.half[1]), cell); x, y = np.round((a[i] + cv.half[0]) / cell - .5).astype(int), np.round((b[i] + cv.half[1]) / cell - .5).astype(int); x, y = np.clip(x, 0, z.shape[1] - 1), np.clip(y, 0, z.shape[0] - 1); vis = c[i] > z[y, x] - deep; i = i[vis]
        w = cv.sample(mask.astype(float), a[i], b[i]) * ss(facing[0], facing[1], f[i]); s.col[i] = s.col[i] * (1 - w[:, None]) + cv.sample(img, a[i], b[i]) * w[:, None]; return i, w
    def save(s, path=None):
        s.put(); ix = nd.distance_transform_edt(~s.mask, return_distances=False, return_indices=True); Image.fromarray((np.clip(s.base[ix[0], ix[1]], 0, 1) * 255 + .5).astype(np.uint8)).save(path or s.out + "_albedo.png")
