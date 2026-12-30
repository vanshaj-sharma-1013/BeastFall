"""Repairs made in the original splats before a body is built from them."""
import numpy as np; from scipy import ndimage as nd; from scipy.spatial import cKDTree

def fill(v, known, rounds=600):
    """Lets the known values flow smoothly into the unknown cells."""
    ix = nd.distance_transform_edt(~known, return_distances=False, return_indices=True); f = v[ix[0], ix[1]].astype(float); k = known if v.ndim == 2 else known[..., None]
    for s in (16, 8, 4, 2, 1):
        for _ in range(rounds // 5): f = np.where(k, v, nd.gaussian_filter(f, (s, s) + (0,) * (v.ndim - 2), mode="nearest"))
    return f

def lynx_tail(g, say=print):
    """Takes the tail off and closes the skirt where it came out."""
    P = g["pos"] * 1000; C = g["rgb"]; x, y, z = P.T; ratio = C[:, 1] / np.maximum(C[:, 0], .02); a = np.array([-32., 1043, -96]); d = np.array([-.42, -.38, -.82]); d /= np.linalg.norm(d)
    q = P - a; t = q @ d; r = np.linalg.norm(q - t[:, None] * d, axis=1)
    far = (z < -124) & (y > 760) & (y < 1135) & ~((ratio < .33) & (np.abs(x - 47) < 95) & (z > -150)); base = (z < -58) & (r < 66) & (t > -45) & (ratio > .345) & (C[:, 0] > .09); drop = far | base
    keep = ~drop; k = keep & (z < -40) & (g["alpha"] > .3); st = 2.0; x0, y0 = -120., 955.; W, H = 90, 90; i = np.floor((x - x0) / st).astype(int); j = np.floor((y - y0) / st).astype(int); k &= (i >= 0) & (i < W) & (j >= 0) & (j < H)
    Z = np.full((H, W), 1e9); np.minimum.at(Z, (j[k], i[k]), z[k]); known = Z < 1e8; med = nd.generic_filter(np.where(known, Z, np.nan), lambda v: np.nanpercentile(v, 35) if np.isfinite(v).any() else np.nan, 5); known &= np.abs(Z - med) < 9
    gx, gy = np.meshgrid(x0 + (np.arange(W) + .5) * st, y0 + (np.arange(H) + .5) * st); e = np.hypot((gx + 33) / 58, (gy - 1040) / 62); known &= e > .86; hole = (e < 1.0)
    top = k & (z < np.where((i >= 0) & (i < W) & (j >= 0) & (j < H), Z[np.clip(j, 0, H - 1), np.clip(i, 0, W - 1)], 0) + 5); n = np.zeros((H, W)); col = np.zeros((H, W, 3)); np.add.at(n, (j[top], i[top]), 1); np.add.at(col, (j[top], i[top]), C[top]); col /= np.maximum(n, 1)[..., None]
    red = known & (n > 0) & (col[..., 1] < .36 * col[..., 0] + .01); Zf = nd.gaussian_filter(fill(np.where(known, Z, 0), known), 1.5); cf = nd.gaussian_filter(fill(col, red), (2.5, 2.5, 0))
    # Folds run from the belt down and outwards, like those beside the patch.
    th = np.degrees(np.arctan2(-(gx - 6), -(gy - 1165))); rng = np.random.default_rng(5); g1 = np.linspace(-40, 100, 561); f = nd.gaussian_filter1d(rng.standard_normal(561), 9); f += .55 * nd.gaussian_filter1d(rng.standard_normal(561), 4) * 1.4; f = (f - f.mean()) / f.std(); wave = np.interp(th, g1, f); rim = np.clip((1.0 - e) / .30, 0, 1)
    fine = nd.gaussian_filter(rng.standard_normal((H, W)), .8); fine /= fine.std(); lum = np.exp(.26 * wave * rim + .05 * fine * rim); cf = cf * np.maximum(1, .085 / np.maximum(cf.max(-1, keepdims=True), .03)); cf = cf * (1 + .35 * rim[..., None]) * lum[..., None]; Zf = Zf - 1.1 * wave * rim - .5
    dzx, dzy = np.gradient(nd.gaussian_filter(Zf, 1), st, axis=(1, 0)); pick = hole; N = np.stack([dzx[pick], dzy[pick], -np.ones(pick.sum())], 1); N /= np.linalg.norm(N, axis=1, keepdims=True); m = pick.sum()
    pos = np.stack([gx[pick], gy[pick], Zf[pick]], 1) + rng.uniform(-.5, .5, (m, 3)) * [1, 1, 0]; cov = (np.eye(3)[None] - N[:, :, None] * N[:, None, :]) * 1.5 ** 2 + N[:, :, None] * N[:, None, :] * .45 ** 2
    inner = keep & (e_at(x, y) < .93) & (z > np.interp(0, [0, 1], [0, 0]) - 125) & (z < Zf[np.clip(j, 0, H - 1), np.clip(i, 0, W - 1)] + 1.5) & (i >= 0) & (i < W) & (j >= 0) & (j < H) & (z < -40)      # leftovers sticking out of the patch
    drop |= inner; keep = ~drop; out = {q: v[keep] for q, v in g.items() if getattr(v, "shape", ())[:1] == keep.shape}
    new = dict(pos=pos / 1000, rgb=cf[pick].clip(0, 1), alpha=np.full(m, .95), cov=cov / 1e6); say("lynx: tail and stub %d splats left out, %d splats of cloth put in" % (drop.sum(), m))
    return {q: np.concatenate([out[q], new[q].astype(out[q].dtype)]) for q in ("pos", "rgb", "alpha", "cov")}
def e_at(x, y): return np.hypot((x + 33) / 58, (y - 1040) / 62)

def recolour(g, at, rx, ry, side, say=print):
    """Gives a spot (x, y in mm, seen from the front +1 or the back -1) the colours of the skin around it."""
    P = g["pos"] * 1000; C = g["rgb"].copy(); e = np.hypot((P[:, 0] - at[0]) / rx, (P[:, 1] - at[1]) / ry); z = P[:, 2] * side; near = e < 2.6; lim = np.percentile(z[near & (g["alpha"] > .4)], 60) - 14; spot = np.nonzero((e < 1.25) & (z > lim))[0]; ring = np.nonzero((e > 1.35) & near & (z > lim) & (g["alpha"] > .4))[0]
    t = cKDTree(P[ring] * [1, .35, .3]); d, j = t.query(P[spot] * [1, .35, .3], k=24); w = np.exp(-(d / (d.mean() + 1e-9)) ** 2)[..., None]; new = (C[ring][j] * w).sum(1) / w.sum(1); m = np.clip((1.25 - e[spot]) / .25, 0, 1)[:, None]; C[spot] = C[spot] * (1 - m) + new * m; g = dict(g); g["rgb"] = C.astype(g["rgb"].dtype); say("recoloured %d splats" % len(spot)); return g

def lynx_hands(g, pieces, say=print):
    """The original has some nine thin fingers on each hand. She gets four slender ones (pieces of their own); the thumbs stay."""
    from pieces import spots
    P = g["pos"] * 1000; C = g["rgb"]; gone = np.zeros(len(P), bool); new = dict(pos=[], rgb=[], cov=[]); rng = np.random.default_rng(11)
    def disc(p, n, c, w=1.35, h=.4): new["pos"].append(p); new["rgb"].append(c.clip(0, 1)); new["cov"].append((np.eye(3)[None] - n[:, :, None] * n[:, None, :]) * w ** 2 + n[:, :, None] * n[:, None, :] * h ** 2)
    for side in (1, -1):
        x = P[:, 0] if side > 0 else 94 - P[:, 0]; y, z = P[:, 1], P[:, 2]; hand = (y > 1385) & (y < 1465); skin = (C[:, 1] > .34 * C[:, 0]) & (C[:, 0] > .20); gone |= hand & (z < -6) & ((x > 727) | ((x > 700) & skin) | ((x > 697) & (z < -88) & (C[:, 0] > .15))) & (x > 690); T = []
        for z0, y0, long, r0, fan in ((-26, 1422, 50, 6.7, 4), (-48, 1422.6, 56, 6.8, 0), (-69.5, 1421.8, 51, 6.5, -4), (-88.5, 1420.8, 40, 5.7, -9)):
            u = np.arange(-14, long + .01, .5); m_ = len(u); s = np.clip(u / long, 0, 1); bend = np.radians(-2 - 20 * s ** 1.3); a = np.radians(fan); step = u[1] - u[0]; path = np.stack([np.cumsum(np.cos(bend) * np.cos(a)) * step, np.cumsum(np.sin(bend)) * step, np.cumsum(np.cos(bend) * np.sin(a)) * step], 1); path += np.array([722, y0, z0]) - path[np.abs(u).argmin()]
            r = r0 * np.interp(s, [0, .22, .45, .62, .80, .92, 1.0], [1.0, .93, .97, .86, .80, .62, .02]); r = r * np.interp(u, [-14, -9, -3, 5, 6.2, 7.2], [.45, .80, 1.12, 1.13, 1.09, 1.0]); r = nd.gaussian_filter1d(r, 1.0)
            if side < 0: path[:, 0] = 94 - path[:, 0]
            t = np.gradient(path, axis=0); t /= np.linalg.norm(t, axis=1, keepdims=True); p, n_, th, uu = spots(path, r, r * .96, t, rng, .95, 1.0); uq = np.interp(uu, np.arange(m_), u); su = uq / long; sh = np.cos(th)
            w = np.clip(sh * .5 + .5, 0, 1)[:, None]; col = np.array([.60, .30, .13]) * (1 - w) + np.array([.88, .55, .31]) * w; col = col * (1 - .20 * np.exp(-((su - .47) / .022) ** 2) * (sh > -.2) - .13 * np.exp(-((su - .74) / .02) ** 2) * (sh > -.2))[:, None]
            nail = np.clip((su - .80) / .05, 0, 1) * np.clip((sh - .30) / .3, 0, 1); col = col * (1 - .75 * nail)[:, None] + np.array([.50, .25, .15]) * (.75 * nail)[:, None]; col = col * (1 - .45 * np.exp(-np.clip(uq - 6.3, 0, 99) / 3))[:, None] * (1 + rng.normal(0, .025, (len(p), 1))); col = col * (1 - .35 * np.clip((su - .90) / .1, 0, 1))[:, None]
            glove = np.array([.105, .078, .072]) * (.65 + .75 * w) * (1 + .5 * np.exp(-((uq - 5.4) / .7) ** 2))[:, None] * (1 + rng.normal(0, .05, (len(p), 1))); col = np.where((uq < 6.3)[:, None], glove, col)      # the short finger of the glove
            at_ = lambda q: int(np.abs(u - q).argmin()); pieces.finger(path, r, r * .96, t, at_(0), at_(long * .86), p, n_, col.clip(0, 1), 8, [at_(q) for q in (-1, 5.0, 6.5, 7.5, .22 * long, .45 * long, .62 * long, .80 * long, .92 * long, .975 * long)]); pieces.roots.append((*path[at_(0)], r0))
        gy, gz = np.meshgrid(np.arange(1412.5, 1432, 1.5), np.arange(-99, -14, 1.5)); e = np.hypot((gy - 1422) / 6.5, np.maximum(np.abs(gz + 57) - 33, 0) / 8.0); k = e < 1; m = k.sum(); T.append((np.stack([719 - 4 * e[k] ** 2, gy[k], gz[k]], 1), np.broadcast_to([1., 0, 0], (m, 3)).copy(), np.tile([.075, .055, .050], (m, 1)) * rng.uniform(.8, 1.2, (m, 1))))
        for p, n, c in T:
            p, n = p.copy(), n.copy()
            if side < 0: p[:, 0] = 94 - p[:, 0]; n[:, 0] *= -1
            disc(p, n, c)
    pos, rgb, cov = [np.concatenate(new[k]) for k in ("pos", "rgb", "cov")]; keep = ~gone; add = dict(pos=pos / 1000, rgb=rgb, alpha=np.full(len(pos), .97), cov=cov / 1e6); say("lynx: %d splats of the old fingers left out, %d put in" % (gone.sum(), len(pos)))
    return {q: np.concatenate([g[q][keep], add[q].astype(g[q].dtype)]) for q in ("pos", "rgb", "alpha", "cov")}

def before(id, g, say=print):
    """The repaired splats a body is made of, the same with the claws and feathers that are pieces of their own, and those pieces."""
    import fingers, pieces; new = pieces.Pieces()
    if id == "lynx": g = lynx_hands(recolour(lynx_tail(g, say), (55, 1212), 7, 21, -1, say), new, say)
    g = {q: g[q] for q in ("pos", "rgb", "alpha", "cov")}
    if id in fingers.HANDS: g = fingers.mend(id, g, new, say)
    e = new.splats(g); return g, {q: np.concatenate([g[q], e[q].astype(g[q].dtype)]) for q in g}, new
