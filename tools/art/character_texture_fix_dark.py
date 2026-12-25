"""Removes dark specks from <out>_albedo.png: draws the splat from 16 sides and, where a texel came out clearly
darker than the splat looks at that spot, uses the drawn colour instead. Everything else stays untouched."""
import os, sys, time; sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np; from PIL import Image; from concurrent.futures import ThreadPoolExecutor
import splat
base = sys.argv[2]; T = time.time(); PX = 400; W, H = 760, 800; MID = np.array([0, 0.93, 0])
S = np.load(base + "_splats.npz"); g = dict(pos=S["pos"].astype(np.float64), rgb=S["rgb"], alpha=S["alpha"], cov=S["cov"].astype(np.float64))
pos = np.load(base + "_tex_pos.npy"); nrm = np.load(base + "_tex_nrm.npy"); mask = np.linalg.norm(nrm, axis=-1) > 0.5
X = pos[mask].astype(np.float64); N = nrm[mask].astype(np.float64); N /= np.linalg.norm(N, axis=1, keepdims=True)
img = np.asarray(Image.open(base + "_albedo.png").convert("RGB")) / 255.0; tex = img[mask]
def side(view):
    a, r = np.radians(view); c, s, ca, sa = np.cos(r), np.sin(r), np.cos(a), np.sin(a)
    M = np.array([[1, 0, 0], [0, c, -s], [0, s, c]]) @ np.array([[ca, 0, -sa], [0, 1, 0], [sa, 0, ca]])
    pic = splat.render(dict(g, pos=(g["pos"] - MID) @ M.T + MID, cov=M @ g["cov"] @ M.T), 0, px_per_m=PX, size=(W, H))
    p = (X - MID) @ M.T; face = N @ M[2]; x = np.floor(p[:, 0] * PX + W / 2).astype(int); y = np.floor(-p[:, 1] * PX + H / 2).astype(int)
    ok = (x >= 0) & (x < W) & (y >= 0) & (y < H); k = np.where(ok, y * W + x, 0); front = np.full(W * H, -9.0); np.maximum.at(front, k[ok], p[ok, 2])
    w = np.where(ok & (face > 0.35) & (p[:, 2] > front[k] - 0.008), face ** 3, 0.0)  # only what this side can see, square on
    return pic.reshape(-1, 3)[k] * w[:, None], w
total, weight = np.zeros_like(X), np.zeros(len(X))
with ThreadPoolExecutor(2) as pool:
    for c, w in pool.map(side, [(y, t) for t in (0, 35) for y in range(0, 360, 45)]): total += c; weight += w
drawn = total / np.maximum(weight, 1e-6)[:, None]; gap = drawn.mean(1) - tex.mean(1)
mix = np.clip((gap - 0.08) / 0.08, 0, 1) * (weight > 0.1); out = tex + (drawn - tex) * mix[:, None]
full = img.copy(); full[mask] = out
from scipy import ndimage as nd
ix = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True); full = full[ix[0], ix[1]]
Image.fromarray((np.clip(full, 0, 1) * 255 + 0.5).astype(np.uint8)).save(base + "_albedo.png", optimize=True)
print("corrected %.1f%% of texels, %.0fs" % (100 * (mix > 0).mean(), time.time() - T))
