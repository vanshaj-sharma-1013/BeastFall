# Point cloud -> solid, smooth, right-way-up mesh. Writes <name>.npz with vertices (metres, Y up, facing +Z), faces, cavity.
import sys; sys.path[:0] = [sys.argv[1], sys.argv[2]]
import json, struct, numpy as np
from scipy import ndimage as nd
from skimage.measure import marching_cubes
name, src, out = sys.argv[3:6]; HEIGHT = 1.85; N = 340
b = open(src, "rb").read(); jl = struct.unpack("<I", b[12:16])[0]; g = json.loads(b[20:20 + jl]); bin0 = 20 + jl + 8
a = g["accessors"][g["meshes"][0]["primitives"][0]["attributes"]["POSITION"]]; v = g["bufferViews"][a["bufferView"]]
p = np.frombuffer(b, np.float32, a["count"] * 3, bin0 + v.get("byteOffset", 0) + a.get("byteOffset", 0)).reshape(-1, 3).copy()
span = np.ptp(p, 0); print(name, "span", span.round(3))
# upside down, arms along Z -> arms along X, head up. (x,y,z) -> (z,-y,x) keeps handedness: det of the matrix is +1
q = np.stack([p[:, 2], -p[:, 1], p[:, 0]], 1); M = np.array([[0,0,1],[0,-1,0],[1,0,0]]); print("det", round(float(np.linalg.det(M))))
def voxels(q, vs, pad=6):
    lo = q.min(0) - pad * vs; idx = ((q - lo) / vs).astype(int); shp = idx.max(0) + pad + 1; o = np.zeros(shp, bool); o[tuple(idx.T)] = True; return o, lo, idx
vs = np.ptp(q[:, 1]) / 200; o, lo, idx = voxels(q, vs); lab, n = nd.label(nd.binary_dilation(o, iterations=2)); l = lab[tuple(idx.T)]
big = np.bincount(l).argmax(); print("floating specks removed:", int((l != big).sum()), "of", len(q)); q = q[l == big]
# front = where the toes point
feet = q[q[:, 1] < q[:, 1].min() + 0.05 * np.ptp(q[:, 1])]; shin = q[(q[:, 1] > q[:, 1].min() + 0.12 * np.ptp(q[:, 1])) & (q[:, 1] < q[:, 1].min() + 0.2 * np.ptp(q[:, 1]))]
if feet[:, 2].mean() < shin[:, 2].mean(): q[:, 0] *= -1; q[:, 2] *= -1; print("turned to face +Z")
q *= HEIGHT / np.ptp(q[:, 1]); q[:, 1] -= q[:, 1].min(); body = np.abs(q[:, 1] - 1.0) < 0.15; q[:, 0] -= np.median(q[body, 0]); q[:, 2] -= np.median(q[body, 2])
vs = HEIGHT / N; o, lo, idx = voxels(q, vs, 14)
from scipy.spatial import cKDTree
dk = cKDTree(q).query(q, k=14, workers=2)[0][:, -1] / vs; rad = np.clip(np.ceil(dk * 1.25 + 0.6), 3, 9).astype(int)
rv = np.zeros(o.shape, np.int8); np.maximum.at(rv, tuple(idx.T), rad.astype(np.int8)); shell = np.zeros(o.shape, bool)
for r in range(3, 10):
    s_ = rv == r
    if s_.any(): shell |= nd.distance_transform_edt(~s_) <= r
solid = nd.binary_fill_holes(shell); near = nd.distance_transform_edt(~o, return_distances=False, return_indices=True); loc = rv[near[0], near[1], near[2]]
c = (nd.distance_transform_edt(solid) > loc + 0.2) | o; c = nd.binary_fill_holes(nd.binary_closing(c, iterations=2)); lab, n = nd.label(c); c = lab == 1 + int(np.argmax(nd.sum(c, lab, range(1, n + 1))))
print("sparse radius used", np.bincount(rad)[3:].tolist())
f = nd.gaussian_filter(c.astype(np.float32), 1.15); vert, face, nrm, _ = marching_cubes(f, 0.42)
cav = nd.gaussian_filter(c.astype(np.float32), 7); vi = np.clip(vert.round().astype(int), 0, np.array(c.shape) - 1); cv = cav[tuple(vi.T)]
vert = vert * vs + lo + 0.5 * vs; vol = c.sum() * vs ** 3
print("solid", c.shape, "volume %.1f litres" % (vol * 1000), "verts", len(vert), "faces", len(face), "size", np.ptp(vert, 0).round(2))
np.savez_compressed(out, v=vert.astype(np.float32), f=face.astype(np.int32), c=cv.astype(np.float32))
