"""Colours every texel the way a splat viewer shows that spot. Looks at it from five sides, so that single dark or bright
splats and gaps between layers cannot leave specks; what no side can see is filled in from around it.
bake.py <libs> <out> [size]  ->  <out>_base.npz (colour, where it is, which way it faces)"""
import os, sys, time; sys.path[:0] = [sys.argv[1], os.path.dirname(os.path.abspath(__file__))]
import numpy as np, cv2, texel; from scipy.spatial import cKDTree; from scipy import ndimage as nd; from PIL import Image
out = sys.argv[2]; size = int(sys.argv[3]) if len(sys.argv) > 3 else 2048; T = time.time(); say = lambda s: print("%3.0fs %s" % (time.time() - T, s), flush=True)
L = np.load(out + "_low.npz"); pos, nrm, tid, far = texel.raster(L["uv"].astype(np.float64), L["v"].astype(np.float64), L["n"].astype(np.float64), L["f"], size); mask = tid >= 0; X, Nn = pos[mask], nrm[mask]; say("texels %d (%.0f%%)" % (len(X), 100 * mask.mean()))
S = texel.Splats(out + ("_bare.npz" if os.path.exists(out + "_bare.npz") else "_splats.npz")); say("splats sorted")      # without the claws, fingers and feathers: those bring their own colours
a = np.where(np.abs(Nn[:, :1]) < .9, np.array([[1., 0, 0]]), np.array([[0, 1., 0]])); u = np.cross(Nn, a); u /= np.linalg.norm(u, axis=1, keepdims=True); w = np.cross(Nn, u); lum = np.array([.3, .59, .11]); C, D, K = [], [], []
fz = np.load(out + "_first.npz"); fog = np.zeros(len(X), bool)                                  # where the skin is made of many faint splats, their colour lies deeper
if "faint" in fz.files and fz["faint"].any(): fog = cKDTree(fz["v"][fz["faint"]]).query(X, distance_upper_bound=.012, workers=-1)[0] < .012
# A look starts 14 mm in front of the skin. Where something else lies closer than that (a plate over fur, an arm at the side, the
# next finger) it starts halfway to it, or it would see that instead.
dz = np.load(out + ("_shape.npz" if os.path.exists(out + "_shape.npz") else "_body.npz")); pz = np.load(out + "_pieces.npz") if os.path.exists(out + "_pieces.npz") else None; BV, BN = dz["v"], dz["n"]
other = cKDTree(BV); room = np.full(len(X), .028); todo = np.arange(len(X))
for h in (.0025, .005, .0075, .010, .0125, .015, .018, .021, .024):
    r, j = other.query(X[todo] + Nn[todo] * h, distance_upper_bound=.0030, workers=-1); ok = np.isfinite(r); jj = np.where(ok, j, 0); ok &= (BN[jj] * Nn[todo]).sum(1) < -.15; gap = ((BV[jj] - X[todo]) * Nn[todo]).sum(1); ok &= gap > .0008; room[todo[ok]] = np.minimum(room[todo[ok]], gap[ok]); todo = todo[~ok]
reach = np.digitize(room / 2, (.0022, .0036, .0055, .0085, .0125)); fronts = (.0012, .0026, .0042, .0065, .0095, .014); say("something close in front of %.1f%% of the skin" % (100 * (reach < 5).mean()))
def look(X, d, back):
    col, cover, depth = np.zeros((len(X), 3), np.float32), np.zeros(len(X), np.float32), np.zeros(len(X), np.float32)
    for k, f in enumerate(fronts):
        i = np.nonzero(reach == k)[0]
        if len(i): col[i], cover[i], depth[i] = S.look(X[i], d[i], f, back)
    return col, cover, depth
for s, c in ((0, 1), (.5, 0), (-.5, 0), (0, 2), (0, -2)):
    d = Nn if c == 1 else Nn * .85 + (u * s if c == 0 else w * .25 * c); d = d / np.linalg.norm(d, axis=1, keepdims=True); col, cover, depth = look(X, d, .012)
    if fog.any(): c2, v2, _ = S.look(X[fog], d[fog], .010, .045); ok = v2 > .85; i = np.nonzero(fog)[0][ok]; col[i] = c2[ok]; cover[i] = 1; depth[i] = 0
    C.append(col); K.append((cover > .6) & (np.abs(depth) < .009)); D.append(depth)
C = np.stack(C, 1); K = np.stack(K, 1); say("looked from 5 sides")
Y = C @ lum; Ym = np.where(K, Y, np.nan); good = K.any(1); med = np.zeros(len(X)); med[good] = np.nanmedian(Ym[good], 1)
near = np.where(K, np.abs(Y - med[:, None]), 9); w_ = np.exp(-(near / .05) ** 2) * K; w_[:, 0] *= 3; col = (C * w_[..., None]).sum(1) / np.maximum(w_.sum(1), 1e-9)[:, None]
weak = ~good | (K.sum(1) < 2); tree = cKDTree(X[~weak]); dd, j = tree.query(X[weak], k=12, workers=-1); src_n, src_c = Nn[~weak], col[~weak]
ww = np.exp(-(dd / .006) ** 2)[..., None] * np.clip(np.einsum("ikc,ic->ik", src_n[j], Nn[weak]), .02, 1)[..., None] + 1e-12; col[weak] = (src_c[j] * ww).sum(1) / ww.sum(1)
own = np.zeros(len(X), bool)
if pz is not None and len(pz["dp"]):
    own = np.r_[L["piece"], 0][tid[mask]] > 0; i = np.nonzero(own)[0]; q = cKDTree(pz["dp"]); dd, j = q.query(X[i], k=16, workers=-1); ww = np.exp(-(dd / .0011) ** 2)[..., None] * np.clip(np.einsum("ikc,ic->ik", pz["dn"][j], Nn[i]), .02, 1)[..., None] ** 2 + 1e-9; col[i] = (pz["dc"][j] * ww).sum(1) / ww.sum(1); weak[i] = False
img = np.zeros((size, size, 3), np.float32); img[mask] = col; say("filled in %.1f%%" % (100 * weak.mean()))
# Specks: tiny spots much brighter or darker than everything around them.
soft = texel.blur_inside(img, mask, 4.0); d = (img - soft) @ lum.astype(np.float32); spread = np.sqrt(texel.blur_inside((d * d)[..., None], mask, 8.0)[..., 0]); ownimg = np.zeros((size, size), bool); ownimg[mask] = own; odd = mask & ~ownimg & (np.abs(d) > np.maximum(3.2 * spread, .10)); lab, n = nd.label(odd); big = np.bincount(lab.ravel()) > 40; big[0] = False; odd &= ~big[lab]
odd = nd.binary_dilation(odd) & mask; img[odd] = soft[odd]
ix = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True); mid5 = cv2.medianBlur(img[ix[0], ix[1]].astype(np.float32), 5); tiny = mask & ~ownimg & (np.abs((img - mid5) @ lum.astype(np.float32)) > .11); lab, n = nd.label(tiny, np.ones((3, 3))); few = np.bincount(lab.ravel()) <= 10; few[0] = False; tiny = few[lab]; img[tiny] = mid5[tiny]; odd |= tiny      # and single texels beside an edge, where the first test does not see them
wk = np.zeros((size, size), bool); wk[mask] = weak
np.savez(out + "_base.npz", img=img.astype(np.float32), pos=pos, nrm=nrm, mask=mask, tid=tid, weak=wk); say("specks %.2f%%" % (100 * odd.sum() / mask.sum()))
ix = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True); Image.fromarray((np.clip(img[ix[0], ix[1]], 0, 1) * 255 + .5).astype(np.uint8)).save(out + "_albedo.png")
