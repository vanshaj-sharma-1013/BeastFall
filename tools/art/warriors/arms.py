"""The undersides of arms and hands. The original pictures were lit from above with the arms held out, so what faces the ground
came out almost black. This gives it the brightness and hue that the sides of the same arm have at the same place; a palm
takes those of the back of the same hand, so that it goes with the fingers."""
import numpy as np, texel; from scipy import ndimage as nd; from scipy.spatial import cKDTree
from face import *
LUM = np.array([.3, .59, .11])
# What the hands are made of: fur, bare skin, leather or a lizard's beads. It gives the palms their fine grain.
STUFF = dict(raccoon="leather", barn_owl="skin", painted_dog="fur", lynx="leather", gila_monster="beads", coyote="fur", wolverine="fur", bengal_tiger="fur", mountain_ram="fur", peregrine_falcon="leather")

VIVID, DARK = dict(wolverine=.32), dict(lynx=.15)      # a metal plate lies on the back of these hands: only colours this strong are fur, only spots this dark are leather

def noise(p, size, seed):
    """Even, soft noise in space, about -1 to 1; size in mm along x, y, z."""
    R = np.random.default_rng(seed).normal(0, 1, (48, 48, 48)).astype(np.float32); R = nd.gaussian_filter(R, .7, mode="wrap"); R /= R.std() * 2; t = np.array([[.97, .10 + .02 * seed, -.12], [-.13, .80, .58], [.16, -.58, .80]]); t /= np.linalg.norm(t, axis=1)[:, None]; return np.clip(nd.map_coordinates(R, ((p @ t.T / np.asarray(size, float)) % 48).T, order=3, mode="grid-wrap"), -1.3, 1.3)      # turned a little, so that no grid shows
def grain(p, stuff):
    """How much lighter or darker the skin is at the places p (mm)."""
    if stuff == "fur": return 1 + .10 * noise(p, (7, 1.5, 1.5), 1) + .06 * noise(p, (14, 3.5, 3.5), 2)
    if stuff == "leather": return 1 + .07 * noise(p, 1.3, 3) + .06 * noise(p, (5, 9, 5), 4)
    if stuff == "skin": return 1 + .035 * noise(p, 1.4, 5) + .05 * noise(p, 6, 6)
    lo = p.min(0) - 6; n = np.ceil((p.max(0) + 6 - lo) / 4.4).astype(int); q = np.stack(np.meshgrid(*[np.arange(k) for k in n], indexing="ij"), -1).reshape(-1, 3) * 4.4 + lo; rng = np.random.default_rng(7); q = q + rng.uniform(-1.5, 1.5, q.shape); d, j = cKDTree(q).query(p, k=2, workers=-1)
    return (.74 + .38 * (1 - np.clip(d[:, 0] / 3.0, 0, 1) ** 2)) * ss(-.15, .8, d[:, 1] - d[:, 0]) ** .35 * (1 + .10 * rng.normal(0, 1, len(q)).clip(-1.5, 1.5)[j[:, 0]])

def lift_arms(P, start=235, full=330, level=.86, most=60.0):
    x_ = P.L["v"][:, 0].astype(float) * 1000; mx = (x_.min() + x_.max()) / 2; mx *= abs(mx) > 30; P.put(); m = P.mask & ~P.own; H = P.size; img = P.base.astype(np.float64); L = (img @ LUM).astype(np.float32); soft = np.asarray(texel.blur_inside(L[..., None].astype(np.float32), m, 7.0))[..., 0]; yy, xx = np.nonzero(m)
    p = P.bpos[m].astype(float) * 1000; n = P.bnrm[m].astype(float); c = img[m]; lum = L[m].astype(float); s = np.maximum(soft[m].astype(float), .002); ax = np.abs(p[:, 0] - mx); high = p[:, 1] > 1230; grid = np.arange(start - 60, ax.max() + 10, 8.0); w = ss(start, full, ax) * ss(.12, -.30, n[:, 1]) * high; goal = np.zeros(len(p)); hue = np.ones((len(p), 3))
    hx = float(np.load(P.out + "_body.npz")["hand_x"]) * 1000 - abs(mx); id = P.out.replace("\\", "/").split("/")[-1]
    for side in (1, -1):
        me = (np.sign(p[:, 0] - mx) == side) & high; ref = me & (np.abs(n[:, 1]) < .30); T = np.full((len(grid), 3), np.nan)
        for k, g in enumerate(grid):
            q = ref & (np.abs(ax - g) < 22)
            if q.sum() > 60: v = c[q]; b = v @ LUM; T[k] = np.median(v[(b >= np.percentile(b, 35))], 0)       # the better lit part of the sides
        ok = ~np.isnan(T[:, 0]); T = np.stack([np.interp(grid, grid[ok], T[ok, i]) for i in range(3)], 1); T = nd.gaussian_filter1d(T, 1.2, axis=0); t = np.stack([np.interp(ax[me], grid, T[:, i]) for i in range(3)], 1); goal[me] = t @ LUM; hue[me] = t / np.maximum(t @ LUM, 1e-3)[:, None]
        top = np.nonzero(me & (n[:, 1] > .35) & (ax > hx - 60) & ((c.max(1) - c.min(1)) > VIVID.get(id, 0) * c.max(1)) & (lum < DARK.get(id, 9)))[0]; low = np.nonzero(me & (n[:, 1] < .15) & (ax > hx - 45))[0]; v = c[top]; b = v @ LUM; good = b > np.percentile(b, 12); top, v = top[good][::3], v[good][::3]
        d, j = cKDTree(p[top][:, [0, 2]]).query(p[low][:, [0, 2]], k=60, workers=-1); b = (v @ LUM)[j]; e = (np.exp(-(d / (6.0 + d[:, :1])) ** 2) * np.minimum(b / np.median(b, 1, keepdims=True), np.median(b, 1, keepdims=True) / b) ** 2)[..., None]; t = (v[j] * e).sum(1) / e.sum(1) * (.92 / level); k = (ss(hx - 40, hx - 10, ax[low]) * ss(26, 12, d[:, 0]))[:, None]; mixed = t * k + (hue[low] * goal[low][:, None]) * (1 - k); goal[low] = mixed @ LUM; hue[low] = mixed / np.maximum(mixed @ LUM, 1e-3)[:, None]
    down = np.clip(-n[:, 1], 0, 1); want = goal * level * (1 - .16 * ss(.5, 1, down)); hand = ss(hx - 32, hx - 8, ax); g = np.clip(want / s, 1 - .55 * hand, most); G_ = np.zeros((H, H, 1), np.float32); G_[m] = np.log(g)[:, None]; g = np.exp(np.asarray(texel.blur_inside(G_, m, 5.0))[..., 0][m].astype(float) * w)
    k = 1 - 1 / np.maximum(g, 1); r = lum / s; palm = hand * w; dim = hand * ss(2.5, 8, g); r = 1 + (r - 1) * (1 - .50 * k - .38 * dim); new = s * g * np.clip(r, .45, 1.8); own = c / np.maximum(lum, .01)[:, None]; k_ = (.75 * k * (1 - palm) + palm * .92)[:, None]; mixhue = own * (1 - k_) + hue * k_; mixhue /= np.maximum(mixhue @ LUM, 1e-3)[:, None]
    q = palm > .02; new[q] *= 1 + (grain(p[q], STUFF[id]) - 1) * palm[q]; out = c + (new[:, None] * mixhue - c) * np.maximum(np.minimum(k * 6, 1), palm)[:, None]
    P.base[m] = out.clip(0, 1).astype(np.float32); return g

def join_fingers(P, far=15.0, back=11.0):
    """Where a finger comes out of the hand both take on the same tone, and each goes over into its own within a few mm."""
    P.put(); F_, B_ = P.own & ~P.firm, P.mask & ~P.own
    if not F_.any(): return
    f = P.bpos[F_] * 1000; X = P.bpos * 1000; B_ &= (np.abs(X[..., 0]) > np.abs(f[:, 0]).min() - 25) & (X[..., 1] > f[:, 1].min() - 25); near, _ = cKDTree(f[::4]).query(X[B_], distance_upper_bound=26, workers=-1); B_[B_] = np.isfinite(near); parts = []
    for m in (F_, B_): parts.append([P.bpos[m].astype(float) * 1000, P.bnrm[m].astype(float), P.base[m].astype(float)])
    for a, b in ((0, 1), (1, 0)):                                  # what lies inside of the other part is never seen
        d, j = cKDTree(parts[b][0]).query(parts[a][0], workers=-1); e = ((parts[a][0] - parts[b][0][j]) * parts[b][1][j]).sum(1); parts[a].append(~((e < -.35) & (d < 14)))
    see = [[v[p[3]] for v in p[:3]] for p in parts]; tree = [cKDTree(p[0]) for p in see]; few = [[v[::3] for v in p] for p in see]; wide = [cKDTree(p[0]) for p in few]; out = []
    def tone(k, x, n):                                             # mean colour of part k around x, on the side that looks along n
        d, j = wide[k].query(x, k=20, workers=-1); w = np.exp(-(d / 4.5) ** 2) * np.clip((few[k][1][j] * n[:, None]).sum(2) + .25, .02, 1) ** 2 + 1e-9; return np.exp((np.log(few[k][2][j] + .01) * w[..., None]).sum(1) / w.sum(1)[:, None])
    for a, b, reach in ((0, 1, far), (1, 0, back)):
        x, n, c, ok = parts[a]; d, j = tree[b].query(x, workers=-1); q = np.nonzero(ok & (d < reach))[0]; i = j[q]; at = see[b][0][i]; mine, other = tone(a, at, n[q]), tone(b, at, n[q]); w = ss(reach, .5, d[q])[:, None] * .5; new = c.copy(); new[q] = (c[q] + .01) * np.clip(other / mine, .25, 4) ** w - .01; out.append(new)
    for m, new in zip((F_, B_), out): P.base[m] = new.clip(0, 1).astype(np.float32)

# Pads of the bare paw hands, (x, z, half width, half length, direction: 0 to the front, 90 outwards), left hand, mm.
PALMS = {}
PALMS["coyote"] = dict(at=(690, -140), skin=(.185, .138, .125), main=[(711, -122, 12, 13, 90), (716, -142, 13, 13, 90), (706, -162, 12, 13, 85), (687, -142, 12, 29, 0)], pads=[(748, -114, 5.5, 10, 92), (747, -133, 6, 9, 90), (741, -153, 6.5, 10, 82), (725, -173, 6, 9, 78), (676, -74, 6, 10, 48)])
PALMS["painted_dog"] = dict(at=(680, -110), skin=(.100, .086, .088), main=[(702, -97, 11, 12, 90), (700, -118, 13, 12, 90), (692, -138, 12, 12, 90), (673, -115, 12, 29, 0)], pads=[(737, -82, 4.6, 10, 92), (734, -120, 7.5, 12, 92), (705, -150, 5.5, 8, 88), (682, -50, 4.6, 10, 62)])
PALMS["wolverine"] = dict(at=(700, 80), skin=(.120, .094, .088), main=[(722, 110, 15, 15, 80), (735, 84, 16, 16, 90), (727, 56, 16, 16, 78), (695, 80, 15, 37, 6)], pads=[(752, 128, 7, 11, 82), (775, 97, 8, 12, 92), (777, 62, 8, 12, 72), (653, 157, 7.5, 13, 14)])
PALMS["bengal_tiger"] = dict(at=(610, 215), skin=(.44, .275, .255), main=[(632, 240, 13, 13, 65), (640, 216, 14, 14, 70), (629, 191, 14, 14, 72), (607, 212, 13, 32, -24)], pads=[(655, 268, 6.5, 10, 58), (661, 247, 6.5, 10, 66), (674, 222, 7.5, 11, 74), (670, 178, 5.5, 12, 82), (572, 267, 6.5, 12, 18)])

def paint_palms(P, id):
    if id not in PALMS: return
    from soles import oval, cells, lit
    D = PALMS[id]; P.pick(lambda x, y, z: (np.abs(x) > 520) & (y > 1230)); V, F = P.L["v"].astype(float) * 1000, P.L["f"].astype(np.int64); cx, cz = D["at"]; half = (125, 130); hand = (np.abs(V[:, 0]) > 505) & (V[:, 1] > 1230); y0 = V[hand, 1].min(); T = F[hand[F].all(1)]; prints = []
    def look(cv): A, B, C = cv.local(V); return texel.seen_depth(A, B, C, T, float(half[0]), float(half[1]), .5)
    for side in (1, -1): prints.append(look(Canvas((side * cx, y0, cz), (0, -1, 0), half, 5, side, (0, 0, 1))) > -400)
    A, B = [np.pad(q.astype(float), 80) for q in prints]; r = np.fft.irfft2(np.fft.rfft2(B) * np.conj(np.fft.rfft2(A)), A.shape); j, i = np.unravel_index(r.argmax(), r.shape); j, i = [(k + n // 2) % n - n // 2 for k, n in zip((j, i), r.shape)]
    for side, (mx, mz) in ((1, (0, 0)), (-1, (i * .5, j * .5))):
        cv = Canvas((side * (cx + mx), y0, cz + mz), (0, -1, 0), half, 5, side, (0, 0, 1)); a, z = cv.a + cx, cv.b + cz; M = nd.gaussian_filter(np.max([oval(a, z, p) for p in D["main"]], 0), 2.6 * cv.K) + 1.9; skin = np.array(D["skin"]); grain, _ = cells(cv, 3.0, 6)
        for d in [M] + [oval(a, z, p) for p in D["pads"]]:
            P.through(cv, np.ones(a.shape + (3,)) * skin * .30, .62 * np.exp(-np.clip(-d, 0, 99) / 2.0) * (d < 1) * (d > -9), facing=(.12, .45), deep=8.0)
            h = 4.2 * (1 - np.exp(-np.clip(d, 0, 99) / 3.6)); col = skin[None, None] * ((.84 + .07 * h) * lit(nd.gaussian_filter(h, 2), cv.K, .7) * (.88 + .14 * grain))[..., None] + .07 * (ss(1.2, 3.6, h) * ss(4.4, 3.2, h))[..., None]; P.through(cv, col.clip(0, 1), ss(-.5, .5, d), facing=(.12, .45), deep=8.0)
    print(id, "right hand is %.1f %.1f mm off the mirrored left one" % (i * .5, j * .5))
