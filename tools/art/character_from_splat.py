"""Splat PLY -> oriented splats (npz), reference pictures, and a solid high-detail body mesh (npz)."""
import sys, time; sys.path[:0] = [sys.argv[1], sys.argv[2], sys.argv[3]]
import numpy as np; from PIL import Image; from scipy import ndimage as nd; from scipy.spatial import cKDTree; from skimage.measure import marching_cubes
import splat  # tools/art/splat.py
src, out = sys.argv[4], sys.argv[5]; T = time.time(); g = splat.upright(splat.read(src))
np.savez_compressed(out + "_splats.npz", pos=g["pos"].astype(np.float32), rgb=g["rgb"].astype(np.float32), alpha=g["alpha"].astype(np.float32), cov=g["cov"].astype(np.float32))
Image.fromarray((np.concatenate([splat.render(g, a) for a in (0, 90, 180, 35)], 1) * 255).astype(np.uint8)).save(out + "_ref.png"); print("reference %.0fs" % (time.time() - T), flush=True)
q = g["pos"][g["alpha"] > 0.05]; H = splat.HEIGHT; N = 360; vs = H / N
def voxels(q, vs, pad):
    lo = q.min(0) - pad * vs; idx = ((q - lo) / vs).astype(int); shp = idx.max(0) + pad + 1; o = np.zeros(shp, bool); o[tuple(idx.T)] = True; return o, lo, idx
o, lo, idx = voxels(q, vs, 3); lab, n = nd.label(nd.binary_dilation(o, iterations=2)); l = lab[tuple(idx.T)]; q = q[l == np.bincount(l).argmax()]
o, lo, idx = voxels(q, vs, 14)
dk = cKDTree(q).query(q, k=14, workers=4)[0][:, -1] / vs; rad = np.clip(np.ceil(dk * 1.25 + 0.6), 3, 9).astype(int)
rv = np.zeros(o.shape, np.int8); np.maximum.at(rv, tuple(idx.T), rad.astype(np.int8)); shell = np.zeros(o.shape, bool)
for r in range(3, 10):
    s_ = rv == r
    if s_.any(): shell |= nd.distance_transform_edt(~s_) <= r
solid = nd.binary_fill_holes(shell); near = nd.distance_transform_edt(~o, return_distances=False, return_indices=True); loc = rv[near[0], near[1], near[2]]
c = (nd.distance_transform_edt(solid) > loc + 0.2) | o; c = nd.binary_fill_holes(nd.binary_closing(c, iterations=2)); lab, n = nd.label(c); c = lab == 1 + int(np.argmax(nd.sum(c, lab, range(1, n + 1))))
f = nd.gaussian_filter(c.astype(np.float32), 1.0); v, faces, _, _ = marching_cubes(f, 0.42); v = v * vs + lo + 0.5 * vs
np.savez_compressed(out + "_body.npz", v=v.astype(np.float32), f=faces.astype(np.int32)); print("body %d verts %d faces, size %s, %.0fs" % (len(v), len(faces), np.ptp(v, 0).round(2), time.time() - T))
