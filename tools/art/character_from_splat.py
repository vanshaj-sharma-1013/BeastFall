"""Splat PLY -> oriented splats (npz), reference pictures, and a solid high-detail body mesh (npz)."""
import sys, time; sys.path[:0] = [sys.argv[1], sys.argv[2], sys.argv[3]]
import numpy as np; from PIL import Image; from scipy import ndimage as nd; from scipy.sparse import coo_matrix; from scipy.sparse.csgraph import connected_components
from skimage.measure import marching_cubes; from skimage.segmentation import watershed
import splat  # tools/art/splat.py
src, out = sys.argv[4], sys.argv[5]; T = time.time(); say = lambda s: print("%3.0fs %s" % (time.time() - T, s), flush=True); g = splat.upright(splat.read(src))
np.savez_compressed(out + "_splats.npz", pos=g["pos"].astype(np.float32), rgb=g["rgb"].astype(np.float32), alpha=g["alpha"].astype(np.float32), cov=g["cov"].astype(np.float32))
Image.fromarray((np.concatenate([splat.render(g, a) for a in (0, 90, 180, 35)], 1) * 255).astype(np.uint8)).save(out + "_ref.png"); say("reference")
keep = g["alpha"] > 0.05; P, A, C = g["pos"][keep], g["alpha"][keep], g["cov"][keep]; vs = splat.HEIGHT / 420; litres = lambda v: v.sum() * vs ** 3 * 1000
lo = P.min(0) - 14 * vs; shape = tuple(((P.max(0) - lo) / vs).astype(int) + 15); cell = lambda q: tuple(np.clip(((q - lo) / vs).astype(int), 0, np.array(shape) - 1).T)

# The skin: every splat as the disc a splat viewer draws, not only its centre, so that thin cloth has no pinholes.
skin = np.zeros(shape, bool); skin[cell(P)] = True; w, v = np.linalg.eigh(C); s = np.sqrt(np.maximum(w, 0)); firm = A > 0.35
m = np.sqrt(2 * np.log(np.maximum(A, 0.3501) / 0.35)).clip(0, 1.5); r1, r2 = np.minimum(m * s[:, 2], 0.03), np.minimum(m * s[:, 1], 0.03); n1, n2 = np.ceil(r1 / (0.7 * vs)).astype(int), np.ceil(r2 / (0.7 * vs)).astype(int)
for a in np.unique(n1[firm]):
    for b in np.unique(n2[firm & (n1 == a)]):
        j = np.nonzero(firm & (n1 == a) & (n2 == b))[0]
        for x in (np.linspace(-1, 1, 2 * a + 1) if a else [0.0]):
            for y in (np.linspace(-1, 1, 2 * b + 1) if b else [0.0]):
                if x * x + y * y <= 1.001: skin[cell(P[j] + (x * r1[j])[:, None] * v[j, :, 2] + (y * r2[j])[:, None] * v[j, :, 1])] = True
lab, n = nd.label(nd.binary_dilation(skin, iterations=2)); skin &= lab == np.bincount(lab[skin]).argmax()

# Inside or outside? Skin that is hidden under clothes has gaps, so filling holes would leak and leave the body hollow.
# Outside is where a ball of 3.2 cm rolls in from far away; inside is where all 26 directions end on skin. Both flood
# the rest and meet in the narrowest place, which is the gap.
D = nd.distance_transform_edt(~skin).astype(np.float32); lab, n = nd.label(D > 0.032 / vs); outside = lab == lab[0, 0, 0]; thick = D <= 1.5; ends = np.zeros(shape, np.uint8)
def ends_on_skin(d):
    ax = next(i for i in range(3) if d[i]); hit = np.moveaxis(thick, ax, 0).copy(); e = [d[i] for i in range(3) if i != ax]; before = None
    for i in (range(len(hit)) if d[ax] > 0 else range(len(hit) - 1, -1, -1)):
        if before is not None:
            to, fr = ([slice(max(0, k * q), before.shape[t] + min(0, k * q)) for t, k in enumerate(e)] for q in (1, -1)); hit[i][tuple(to)] |= before[tuple(fr)]
        before = hit[i]
    return np.moveaxis(hit, 0, ax)
for d in np.ndindex(3, 3, 3):
    if d != (1, 1, 1): ends += ends_on_skin(np.array(d) - 1)
open_ = ~skin & ~(outside & (D > 0.032 / vs + 2)); marks = np.where(outside, 1, np.where((ends == 26) & (D > 0.022 / vs), 2, 0)).astype(np.int32) * open_
body = skin | (open_ & (watershed(-D, marks, mask=open_) != 1)); say("solid, %.0f litres" % litres(body))

# Layers of cloth that nearly touch become one: nobody can look in between, and apart they would cut through each other.
gap = 0.009 / vs; slot = ~body & (nd.distance_transform_edt(nd.distance_transform_edt(~body) <= gap) > gap) & (ends >= 17); body |= slot
# Cloth of one or two voxels gets one more on each side, so that decimating the mesh cannot tear it.
thin = body & ~nd.binary_dilation(nd.distance_transform_edt(body) > 1, nd.generate_binary_structure(3, 3)); body |= nd.binary_dilation(thin)
body = nd.binary_fill_holes(nd.binary_closing(body, iterations=2)); lab, n = nd.label(body); body = lab == np.bincount(lab[body]).argmax()
V, F, _, _ = marching_cubes(nd.gaussian_filter(body.astype(np.float32), 1.0), 0.42)
n, lab = connected_components(coo_matrix((np.ones(2 * len(F)), (np.r_[F[:, 0], F[:, 1]], np.r_[F[:, 1], F[:, 2]])), shape=(len(V), len(V))), directed=False)
main = lab == np.bincount(lab).argmax(); F = (np.cumsum(main) - 1)[F[main[F[:, 0]]]]; V = V[main] * vs + lo + 0.5 * vs  # no loose crumbs
np.savez_compressed(out + "_body.npz", v=V.astype(np.float32), f=F.astype(np.int32)); say("body %d verts %d faces, size %s, joined layers %.1f litres" % (len(V), len(F), np.ptp(V, 0).round(2), litres(slot)))
