"""Colours every texel the way a splat viewer sees that spot: splats near the texel are blended
front to back along the surface normal, starting from just outside the body."""
import sys, time; sys.path.insert(0, sys.argv[1])
import numpy as np; from PIL import Image; from scipy import ndimage as nd; from scipy.spatial import cKDTree
base = sys.argv[2]; T = time.time(); K = 40
S = np.load(base + "_splats.npz"); P, RGB, A, COV = S["pos"].astype(np.float64), S["rgb"], S["alpha"], S["cov"].astype(np.float64)
keep = A > 0.02; P, RGB, A, COV = P[keep], RGB[keep], A[keep], COV[keep]
pos = np.load(base + "_tex_pos.npy"); nrm = np.load(base + "_tex_nrm.npy"); size = pos.shape[0]
mask = np.linalg.norm(nrm, axis=-1) > 0.5; X = pos[mask].astype(np.float64); Nn = nrm[mask].astype(np.float64); Nn /= np.linalg.norm(Nn, axis=1, keepdims=True)
tree = cKDTree(P); out = np.zeros((len(X), 3)); cover = np.zeros(len(X))
for lo in range(0, len(X), 120000):
    x, n = X[lo:lo + 120000], Nn[lo:lo + 120000]; _, j = tree.query(x + n * 0.004, k=K, workers=6)
    d = P[j] - x[:, None]; t = np.einsum("ikc,ic->ik", d, n)
    a = np.where(np.abs(n[:, 0]) < 0.9, 1.0, 0.0); helper = np.stack([a, 1 - a, np.zeros_like(a)], 1); u = np.cross(n, helper); u /= np.linalg.norm(u, axis=1, keepdims=True); w = np.cross(n, u)
    du, dw = np.einsum("ikc,ic->ik", d, u), np.einsum("ikc,ic->ik", d, w); C = COV[j]
    cuu = np.einsum("ic,ikcd,id->ik", u, C, u); cww = np.einsum("ic,ikcd,id->ik", w, C, w); cuw = np.einsum("ic,ikcd,id->ik", u, C, w)
    cuu += 1e-6; cww += 1e-6; det = cuu * cww - cuw * cuw
    m = (cww * du * du - 2 * cuw * du * dw + cuu * dw * dw) / det
    al = np.minimum(A[j] * np.exp(-0.5 * m), 0.99) * (t > -0.03)
    order = np.argsort(-t, axis=1); al = np.take_along_axis(al, order, 1); col = RGB[np.take_along_axis(j, order, 1)]
    Tr = np.cumprod(np.concatenate([np.ones((len(x), 1)), 1 - al[:, :-1]], 1), 1); wgt = al * Tr
    cov_ = wgt.sum(1); out[lo:lo + 120000] = (wgt[..., None] * col).sum(1) / np.maximum(cov_, 1e-6)[:, None]; cover[lo:lo + 120000] = cov_
    weak = cov_ < 0.05
    if weak.any(): out[lo:lo + 120000][weak] = RGB[j[weak, 0]]
img = np.zeros((size, size, 3)); img[mask] = out; inside = mask.copy()
ix = nd.distance_transform_edt(~inside, return_distances=False, return_indices=True); img = img[ix[0], ix[1]]
Image.fromarray((np.clip(img, 0, 1) * 255 + 0.5).astype(np.uint8)).save(base + "_albedo.png", optimize=True)
print("texture %dx%d, %d texels, coverage median %.2f, %.0f%% weak, %.0fs" % (size, size, len(X), np.median(cover), 100 * (cover < 0.05).mean(), time.time() - T))
