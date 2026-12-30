"""Splat PLY -> oriented splats (<out>_splats.npz) and a solid, smooth, high-detail body mesh (<out>_body.npz).
body.py <libs> <model.ply> <out> [voxels over the height]"""
import os, sys, time; HERE = os.path.dirname(os.path.abspath(__file__)); sys.path[:0] = [sys.argv[1], HERE, os.path.dirname(HERE)]
import numpy as np, splat, vox; from scipy.spatial import cKDTree; from scipy.sparse import coo_matrix, diags; from scipy.sparse.csgraph import connected_components
from skimage.measure import marching_cubes
src, out = sys.argv[2:4]; N = int(sys.argv[4]) if len(sys.argv) > 4 else 600; T = time.time(); say = lambda s: print("%3.0fs %s" % (time.time() - T, s), flush=True)
g = splat.upright(splat.read(src))
import cuts; drop = cuts.drop(os.path.basename(out), g["pos"] * 1000); g = {k: (v[~drop] if getattr(v, "shape", ())[:1] == drop.shape else v) for k, v in g.items()}; say("left out %d stray splats" % drop.sum())
import mend; g, full, new = mend.before(os.path.basename(out), g, say); new.save(out + "_pieces.npz")                  # claws and feathers are pieces of their own
np.savez(out + "_splats.npz", **{k: full[k].astype(np.float32) for k in ("pos", "rgb", "alpha", "cov")}); whole = full["pos"][full["alpha"] > .25]; del full; say("splats")
true = g["pos"][g["alpha"] > .25]; np.savez(out + "_bare.npz", **{k: g[k].astype(np.float32) for k in ("pos", "rgb", "alpha", "cov")})      # what the body itself is made of
keep = g["alpha"] > 0.25; P, A, C = g["pos"][keep], g["alpha"][keep], g["cov"][keep]; vs = splat.HEIGHT / N; litres = lambda v: v.sum() * vs ** 3 * 1000
lo = P.min(0) - 14 * vs; shape = tuple(((P.max(0) - lo) / vs).astype(int) + 15); cell = lambda q: tuple(np.clip(((q - lo) / vs).astype(int), 0, np.array(shape) - 1).T); corner = np.zeros(shape, bool); corner[0, 0, 0] = True

# The skin: every splat as the disc a splat viewer draws, not only its centre, so that thin cloth has no pinholes.
skin = np.zeros(shape, bool); skin[cell(P)] = True; w, v = np.linalg.eigh(C); s = np.sqrt(np.maximum(w, 0)); firm = A > 0.35
m = np.sqrt(2 * np.log(np.maximum(A, 0.3501) / 0.35)).clip(0, 1.5); r1, r2 = np.minimum(m * s[:, 2], 0.03), np.minimum(m * s[:, 1], 0.03); n1, n2 = np.ceil(r1 / (0.7 * vs)).astype(int), np.ceil(r2 / (0.7 * vs)).astype(int)
vox.stamp_discs(skin, P[firm], (r1[:, None] * v[:, :, 2])[firm], (r2[:, None] * v[:, :, 1])[firm], n1[firm], n2[firm], lo, vs)
# Plates and boots made of many faint splats have no firm one, yet a viewer shows them as solid. What it shows from 26 sides
# becomes skin too, where nothing firm is near.
import texel; S = texel.Splats(out + "_bare.npz"); far = vox.edt2(skin) > 4.1; votes = np.zeros(shape, np.uint8); mid = (P.min(0) + P.max(0)) / 2
for dx, dy, dz in [(x, y, z) for x in (-1, 0, 1) for y in (-1, 0, 1) for z in (-1, 0, 1) if (x, y, z) != (0, 0, 0)]:
    D_ = np.array([dx, dy, dz], float) / np.sqrt(dx * dx + dy * dy + dz * dz); r_ = np.cross([0, 1, 0] if abs(dy) < 1 or dx or dz else [0, 0, 1], D_); r_ /= np.linalg.norm(r_); u_ = np.cross(D_, r_); a_, b_ = (P - mid) @ r_, (P - mid) @ u_; ga, gb = np.arange(a_.min(), a_.max(), .8 * vs), np.arange(b_.min(), b_.max(), .8 * vs)
    X_ = mid + ga[None, :, None] * r_ + gb[:, None, None] * u_; _, cov_, dep_ = S.look(X_.reshape(-1, 3), np.broadcast_to(D_, (X_.shape[0] * X_.shape[1], 3)), 1.15, 1.15); cov_, dep_ = cov_.reshape(X_.shape[:2]), dep_.reshape(X_.shape[:2])
    calm_ = np.maximum.reduce([np.abs(dep_ - np.roll(dep_, s_, ax_)) for s_ in (1, -1) for ax_ in (0, 1)]) < 2.2 * vs; hit = (cov_ > .9) & calm_ & (dep_ > -1.1); at_ = cell(X_[hit] + dep_[hit][:, None] * D_); ok_ = far[at_]; one = np.zeros(shape, bool); one[tuple(q[ok_] for q in at_)] = True; votes += one
faint = votes >= 2; skin |= faint; say("skin made of faint splats: %.0f cm2" % (faint.sum() * vs * vs * 1e4 / 2)); del votes, far
seed = np.zeros(shape, bool); chest = np.argmin(np.linalg.norm(P - [0, 1.25, P[(np.abs(P[:, 1] - 1.25) < .05) & (np.abs(P[:, 0]) < .05), 2].max()], axis=1)); seed[cell(P[chest][None])] = True
skin &= vox.flood(vox.dilate(vox.dilate(skin, False), False), seed)

# Inside or outside? Skin that is hidden under clothes has gaps, so filling holes would leak and leave the body hollow.
# Outside is where a ball of 3.2 cm rolls in from far away; inside is where all 26 directions end on skin. Both flood
# the rest and meet in the narrowest place, which is the gap.
D = np.sqrt(vox.edt2(skin)); outside = vox.flood(D > 0.032 / vs, corner); ends = vox.ends_on(D <= 1.5)
open_ = ~skin & ~(outside & (D > 0.032 / vs + 2)); marks = np.where(outside, 1, np.where((ends == 26) & (D > 0.022 / vs), 2, 0)).astype(np.int8); marks[skin] = 0
body = skin | (open_ & (vox.meet(D, marks, open_) != 1)); say("solid, %.0f litres" % litres(body))

# Layers of cloth that nearly touch become one: nobody can look in between, and apart they would cut through each other. The fingers are not part of this body, so palms are closed the same way.
arm = true[(np.abs(true[:, 0]) > 0.40) & (true[:, 1] > 1.15) & (np.abs(true[:, 2]) < 0.25)]; ya, za = [(np.percentile(arm[:, i], 3) + np.percentile(arm[:, i], 97)) / 2 for i in (1, 2)]
half = np.abs(whole[(np.abs(whole[:, 1] - ya) < 0.14) & (np.abs(whole[:, 2] - za) < 0.2), 0]).max(); hand_x = 0.185 + (half - 0.185) * 0.80; gx_ = lo[0] + (np.arange(shape[0]) + .5) * vs
def closed(b, r): return ~vox.near(np.zeros_like(b), r * r, vox.edt2(~vox.near(b, r * r, vox.edt2(b))))
gap = 0.009 / vs; slot = ~body & closed(body, gap) & (ends >= 17); toes = np.zeros(shape, bool); foot = true[true[:, 1] < .060]; gz_, gy_ = [lo[k] + (np.arange(shape[k]) + .5) * vs for k in (2, 1)]
for s_ in (1, -1):
    f_ = foot[s_ * foot[:, 0] > .02]; toes[np.ix_(s_ * gx_ > .02, gy_ < .090, gz_ > np.percentile(f_[:, 2], 99.5) - .105)] = True      # the front of both feet
slot[toes] = False; apart = cuts.apart(os.path.basename(out), [lo[k] * 1000 + (np.arange(shape[k]) + .5) * vs * 1000 for k in range(3)], shape); slot[apart] = False; body |= slot
# Cloth of one or two voxels gets one more on each side, so that decimating the mesh cannot tear it.
thin = body & ~vox.dilate(np.sqrt(vox.edt2(~body)) > 1, True); fat = vox.dilate(thin, True); body |= fat
b2 = closed(body, 2.0); b2[apart] = body[apart]; b2[toes] = body[toes]; body = ~vox.flood(~b2, corner)
V, F, _, _ = marching_cubes(vox.blur(body.astype(np.float32), .40, .24, .06), 0.42); F = F[:, ::-1]
def main_part(V, F):
    n, lab = connected_components(coo_matrix((np.ones(2 * len(F)), (np.r_[F[:, 0], F[:, 1]], np.r_[F[:, 1], F[:, 2]])), shape=(len(V), len(V))), directed=False)
    big = lab == np.bincount(lab).argmax(); return V[big], (np.cumsum(big) - 1)[F[big[F[:, 0]]]]  # no loose crumbs
V, F = main_part(V, F); at_ = tuple(np.clip(np.round(V).astype(int), 0, np.array(shape) - 1).T); on_thin = vox.dilate(fat, True)[at_]; on_faint = vox.dilate(vox.dilate(faint, True), True)[at_]; V = V * vs + lo + 0.5 * vs; say("mesh")
def normals(V):
    n = np.zeros_like(V); f = np.cross(V[F[:, 1]] - V[F[:, 0]], V[F[:, 2]] - V[F[:, 0]])
    for k in range(3):
        for c in range(3): n[:, c] += np.bincount(F[:, k], f[:, c], len(V))
    return n / (np.linalg.norm(n, axis=1, keepdims=True) + 1e-20)
if (normals(V) * (V - V.mean(0))).sum(1).mean() < 0: F = F[:, ::-1]
E = np.r_[F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]; W = coo_matrix((np.ones(2 * len(E)), (np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 0]])), shape=(len(V), len(V))).tocsr(); W.data[:] = 1; W = diags(1 / np.asarray(W.sum(1)).ravel()) @ W
def smooth(V, rounds):
    for _ in range(rounds):
        for k in (.5, -.53): V = V + k * (W @ V - V)
    return V
V = smooth(V, 6)
# Voxels are steps of 3 mm. The splats know the surface better, so it settles just outside of them: 1 mm on the body, and
# up to 2.5 mm on cloth, ear rims and claws, which stay thick enough for a light mesh that way.
solid = A > .3; tree = cKDTree(P[solid]); al = A[solid]; Q = P[solid]; soft = on_thin.astype(float)
for _ in range(12): soft = .4 * soft + .6 * (W @ soft)
off = .001 + .0015 * np.clip(soft * 1.3, 0, 1)
for k in range(3):
    n = normals(V); _, j = tree.query(V, k=24, workers=-1); q = Q[j] - V[:, None]; t = np.einsum("ikc,ic->ik", q, n); r = (q ** 2).sum(2) - t ** 2
    w = al[j] * np.exp(-r / (2 * .003 ** 2)) * (np.abs(t) < .007) * np.exp(t / .0025); tot = w.sum(1); d = np.where(tot > .2, (w * t).sum(1) / np.maximum(tot, 1e-9) + off, 0).clip(-.003, .003)
    for _ in range(3): d = .5 * d + .5 * (W @ d)
    V = smooth(V + n * d[:, None], 3)
np.savez(out + "_first.npz", v=V.astype(np.float32), f=F.astype(np.int32), thin=on_thin, hand_x=hand_x, joined=litres(slot), faint=on_faint)
import settle; V, n, info = settle.settle(V, F, W, normals, out + "_bare.npz", face=cuts.face(os.path.basename(out)), faint=on_faint); say(info)
ptr_, idx_ = W.indptr.astype(np.int64), W.indices.astype(np.int64); mx_ = (V[:, 0].min() + V[:, 0].max()) / 2; mx_ *= abs(mx_) > .03; palm = np.clip((np.abs(V[:, 0] - mx_) - hand_x + abs(mx_) + .03) / .03, 0, 1)      # the hands are calmed a little more
for k in range(3): c_ = settle.calm(V, n, ptr_, idx_, .0035, .0009); V = V + (c_ - V) * palm[:, None]; n = normals(V)
# Around the places where fingers and claws were taken out the skin is evened out; the new ones sit there.
even = new.roots + cuts.EVEN.get(os.path.basename(out), [])
if even:
    R_ = np.array(even, float) / 1000; far_ = np.min([np.linalg.norm(V - q[:3], axis=1) - q[3] for q in R_], 0); w_ = np.clip((.009 - far_) / .006, 0, 1); w_ = w_ * w_ * (3 - 2 * w_)
    for k in range(18):
        for q in ((.5, -.53) if k < 16 else (.5,)): V = V + (q * w_)[:, None] * (W @ V - V)      # rounds that do not shrink it, and two that do
    n = normals(V)
np.savez(out + "_body.npz", v=V.astype(np.float32), f=F.astype(np.int32), n=n.astype(np.float32), thin=on_thin, hand_x=hand_x)
say("body %d verts %d faces, size %s, joined layers %.1f litres, hands from %.2f m, thin %.0f%%" % (len(V), len(F), np.ptp(V, 0).round(2), litres(slot), hand_x, 100 * on_thin.mean()))
