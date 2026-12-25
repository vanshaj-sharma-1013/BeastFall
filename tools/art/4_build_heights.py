# Builds the island: height, region mask, ground colour and scatter data from the traced map layers.
# Heights are designed in metres for the 6 km island (440 m = full height) and scale with world size.
import sys, time; sys.path.insert(0, sys.argv[1])
import numpy as np, json
from PIL import Image
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
here, out = sys.argv[2], sys.argv[3]; N = 2048; PX = 6000.0 / N; FULL = 440.0; SEA = 0.04 * FULL; T0 = time.time()
def say(*a): print("[%.0fs]" % (time.time() - T0), *a, flush=True)
g = lambda a, s: nd.gaussian_filter(a.astype(np.float32), s, mode="nearest")
def ss(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
L = np.load(here + "/layers.npz"); up = lambda a, o=1: nd.zoom(a.astype(np.float32), 2, order=o, mode="nearest", grid_mode=True)
Y, X = np.mgrid[0:N, 0:N].astype(np.float32); rs = np.random.default_rng(7331)
def basis(w):
    m = int(N / w) + 5; x = np.arange(N) / w + 1.0; i = np.floor(x).astype(int); f = (x - i).astype(np.float32); A = np.zeros((N, m), np.float32); r = np.arange(N)
    A[r, i - 1] = (1 - f) ** 3 / 6; A[r, i] = (3 * f ** 3 - 6 * f ** 2 + 4) / 6; A[r, i + 1] = (-3 * f ** 3 + 3 * f ** 2 + 3 * f + 1) / 6; A[r, i + 2] = f ** 3 / 6; return A
def noise(wave_m, octaves=4, gain=0.5, seed=0, ridged=False, erode=0.0, warp=None):
    """Smooth fractal noise, about -1..1; `erode` damps detail on steep parts."""
    r = np.random.default_rng(seed + 11); tot = np.zeros((N, N), np.float32); amp, norm = 1.0, 0.0; dx = np.zeros_like(tot); dy = np.zeros_like(tot)
    for o in range(octaves):
        w = max(wave_m / PX / 2 ** o * 0.62, 1.3); A = basis(w); n = A @ (r.random((A.shape[1],) * 2, np.float32) * 2 - 1) @ A.T * 1.9
        if ridged: n = 1 - np.abs(n) * 2.0; n = np.clip(n, 0, 1) ** 2 * 2 - 1
        if erode: gy_, gx_ = np.gradient(n); k = w * 0.55; dx += gx_ * k; dy += gy_ * k; n = n / (1 + erode * (dx * dx + dy * dy))
        tot += n * amp; norm += amp; amp *= gain
    tot /= norm
    return tot if warp is None else nd.map_coordinates(tot, [Y + warp[1], X + warp[0]], order=1, mode="reflect")
W1 = (noise(620, 3, seed=1) * 26, noise(620, 3, seed=2) * 26)
land0 = up(L["land"]); land = g(land0, 2.2) + noise(110, 3, seed=3) * 0.10 > 0.5; land = nd.binary_fill_holes(nd.binary_opening(land, iterations=2)); lab, n = nd.label(land); land = lab == np.bincount(lab.ravel())[1:].argmax() + 1
dl = g(nd.distance_transform_edt(land) * PX, 5) * land; ds = nd.distance_transform_edt(~land).astype(np.float32) * PX
reg1 = L["region"]; m = np.stack([g(up(reg1 == k), 3) for k in range(5)]); m += np.stack([noise(90, 3, seed=20 + k) * 0.10 for k in range(5)]) * (m > 0.02); reg = m.argmax(0)
soft = np.stack([g(reg == k, 16) for k in range(5)]); soft /= soft.sum(0); J, M, Sn, Lv, D = soft; say("regions")
# --- valleys, lakes, lava as distance fields
vm = np.zeros((N, N), bool)
for v in np.load(here + "/valleys.npy"): p = (v * 2).round().astype(int); vm[p[:, 1], p[:, 0]] = True
vd = g(nd.distance_transform_edt(~vm) * PX, 2) * (1 + 0.25 * noise(240, 2, seed=5)); lake = g(up(L["lake"]), 2.5) > 0.5; lk = nd.distance_transform_edt(~lake).astype(np.float32) * PX; lk = np.where(lk > 6, g(lk, 3), lk)
lavam = g(up(L["lava"]), 1.6) > 0.42; lavam[:, :] &= land; ld = nd.distance_transform_edt(~lavam).astype(np.float32) * PX
# --- region shapes (metres above sea)
hills = noise(620, 5, seed=30, erode=0.35, warp=W1); small = noise(170, 4, seed=31)
plate = ss(0.02, 0.10, noise(560, 3, seed=32, warp=W1) + 0.05 * noise(60, 3, seed=33)); plate2 = ss(0.16, 0.22, noise(430, 3, seed=34, warp=W1) + 0.05 * noise(50, 3, seed=35))
hj = 18 + hills * 24 + small * 3.5 + plate * 15 + plate * plate2 * 17
core = ss(0.30, 0.92, M); rid = noise(300, 5, 0.5, seed=40, ridged=True, warp=W1); wx, wy = noise(210, 3, seed=43) * 17, noise(210, 3, seed=44) * 17; pk = np.zeros((N, N), np.float32); rp = np.random.default_rng(5); sp = 98
for gy0 in range(380, 1210, sp):
    for gx0 in range(780, 1560, sp):
        cx, cy = gx0 + rp.uniform(-.34, .34) * sp + (gy0 // sp % 2) * sp * .5, gy0 + rp.uniform(-.34, .34) * sp
        if not (0 <= cx < N and 0 <= cy < N) or M[int(cy), int(cx)] < 0.62: continue
        R0 = int(150); ys0, xs0 = slice(max(0, int(cy) - R0), min(N, int(cy) + R0)), slice(max(0, int(cx) - R0), min(N, int(cx) + R0)); ddx, ddy = (X[ys0, xs0] + wx[ys0, xs0] - cx) * PX, (Y[ys0, xs0] + wy[ys0, xs0] - cy) * PX
        an = np.arctan2(ddy, ddx); ph = rp.uniform(0, 6.28); rr_ = np.hypot(ddx, ddy) * (1 + 0.13 * np.cos(3 * an + ph) + 0.07 * np.cos(7 * an + ph * 2)); top = rp.uniform(105, 215) * (0.72 + 0.55 * M[int(cy), int(cx)] * np.exp(-((cx - 1200) ** 2 + (cy - 800) ** 2) / 330 ** 2)); rad = rp.uniform(190, 265)
        pk[ys0, xs0] = np.maximum(pk[ys0, xs0], top * np.clip(1 - rr_ / rad, 0, 1) ** 1.18)
hm = 34 + core * (20 + pk * (0.80 + 0.34 * rid) + 11 * noise(300, 3, seed=45) + np.clip(pk / 80, 0, 1) * 12 * noise(75, 4, seed=42))
hs = 30 + noise(640, 5, seed=50, erode=0.5, warp=W1) * 24 + noise(140, 3, seed=51) * 3
for i, (cx, cy, a) in enumerate(L["peaks"]):
    r = np.hypot(X - cx * 2, Y - cy * 2) * PX * (1 + 0.35 * noise(130, 3, seed=60 + i)); hs += (62 + 26 * np.sin(i * 2.4)) * np.clip(1 - r / 105, 0, 1) ** 1.25
hv = 26 + noise(520, 5, seed=70, erode=0.5, warp=W1) * 15 + np.abs(noise(120, 4, seed=71)) * 9
def cone(cx, cy, rad, top, crater, depth):
    r = np.hypot(X - cx * 2, Y - cy * 2) * PX * (1 + 0.10 * noise(200, 3, seed=75) + 0.05 * noise(60, 3, seed=76)); body = top * np.clip(1 - (r - crater) / rad, 0, 1) ** 1.45; rim = top * (1 + 0.03 * noise(50, 2, seed=77)); return np.where(r < crater, rim - depth * ss(1.0, 0.45, r / crater), body), r
c1, r1 = cone(794.5, 247, 300, 215, 34, 26); c2, r2 = cone(797, 402, 165, 78, 30, 14); hv = np.maximum(hv, 0) + c1 + c2
def dunes(wave, amp, seed, ang):
    a = np.deg2rad(ang); t = (X * np.cos(a) + Y * np.sin(a)) * PX / wave + noise(700, 3, seed=seed) * 2.3 + noise(180, 2, seed=seed + 1) * 0.25; f = t - np.floor(t); tri = np.where(f < 0.72, f / 0.72, (1 - f) / 0.28); return ss(0, 1, tri) * amp * np.clip(0.55 + noise(380, 2, seed=seed + 2) * 1.2, 0.05, 1.3)
dn = up(L["dune"]); lab, n = nd.label(dn > 0.5); big = np.isin(lab, 1 + np.where(nd.sum(dn > 0.5, lab, range(1, n + 1)) > 900)[0]); mesa_d = nd.distance_transform_edt(g(big, 2) > 0.5).astype(np.float32) * PX
mesa = ss(0, 11, mesa_d + noise(45, 3, seed=80) * 7 * (mesa_d > 0)); step = 0.55 * ss(0, 7, mesa_d) + 0.45 * ss(15, 24, mesa_d + noise(70, 2, seed=81) * 5)
hd = 9 + noise(900, 3, seed=82) * 6 + dunes(150, 11, 83, 28) * ss(-0.35, 0.25, noise(800, 2, seed=95)) * (1 - 0.8 * g(big, 10)) + dunes(41, 0.8, 90, 50) + step * mesa * 34 + g((dn > 0.5) & ~big, 5) * 8
h = J * hj + M * hm + Sn * hs + Lv * hv + D * hd; say("shapes")
# --- carve
fl = 2.2 + 1.2 * noise(120, 2, seed=100); k = ss(34, 105, vd); h = h * k + np.minimum(h, fl) * (1 - k); ch = ss(7, 17, vd); h = np.minimum(h, -0.75 + (h + 0.75) * ch + 0.0) if False else h * ch + (-0.75) * (1 - ch)
lab, n = nd.label(lake); lvl = np.zeros(n + 1, np.float32); hb = g(h, 12)
for i in range(1, n + 1): lvl[i] = np.percentile(hb[lab == i], 30)
ni = nd.distance_transform_edt(~lake, return_distances=False, return_indices=True); L0 = lvl[lab[ni[0], ni[1]]]; k = ss(3, 78, lk); h = h * k + (L0 + 0.9 * ss(0, 6, lk)) * (1 - k)
riverl = (r1 > 70) & (r2 > 70); hb = g(h, 9); k = ss(2, 30, ld); h = np.where(riverl, h * k + (hb - 3.2 + 2.6 * ss(0, 5, ld)) * (1 - k), h)
for r, c, dep, top in ((r1, 34, 26, 215), (r2, 30, 14, 78)): pass
# --- coast: beach, then rise; sea floor falls away
rise = ss(18, 210, dl); rocky = g(reg == 3, 20) + 0.6 * g(reg == 1, 20); rise = np.maximum(rise, rocky * ss(6, 90, dl)); beach = 3.4 * ss(0, 70, dl) + 0.25; h = np.where(land, beach * (1 - rise) + np.maximum(h, np.where(vd < 60, h, 1.2)) * rise, 0)
h = np.where(land, h, -SEA * ss(0, 330, ds) * 0.97 - 0.15); h = np.where(land | (ds > 9), h, h); say("coast")
# --- hubs: open, fairly flat clearings for camps and base plots
cfg = json.load(open(here + "/hubs.json")); clear = np.zeros((N, N), np.float32)
def flatten(u, v, rad, fade, w=1.0):
    global h; r = np.hypot(X - u * N, Y - v * N) * PX; m0 = r < rad; lv = max(float(np.median(h[m0])), 2.6); k = ss(rad, rad + fade, r); h = h * k + (lv + (h - lv) * (1 - w)) * (1 - k); clear[:] = np.maximum(clear, 1 - ss(rad * 0.8, rad + fade * 0.5, r)); return lv
for nme, (u, v) in cfg["hubs"].items():
    lv = flatten(u, v, 34, 60, 0.94); say("hub", nme, "%.0f m above sea" % lv)
    for (du, dv) in cfg["plots"].get(nme, []): flatten(u + du, v + dv, 20, 34, 0.92)
# --- gentle erosion so no cell is a sheer spike, keeps cliffs of a few metres
for i in range(26):
    lapl = nd.uniform_filter(h, 3) - h; gy, gx = np.gradient(h, PX); st = np.hypot(gx, gy); h += lapl * np.clip(st - 1.25, 0, 1) * 0.9
# --- trails between hubs: cheapest walking route, then smoothed into the ground
q = 4; hq = h[::q, ::q]; n = hq.shape[0]; idx = np.arange(n * n).reshape(n, n); lq = nd.binary_erosion(land, iterations=14)[::q, ::q]; bad = (ld[::q, ::q] < 22) | (lk[::q, ::q] < 10) | ~lq; wet = vd[::q, ::q] < 20; rr, cc, ww = [], [], []
for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1), (1, 2), (2, 1), (1, -2), (2, -1)):
    a = idx[max(0, -dy):n - max(0, dy), max(0, -dx):n - max(0, dx)]; b = a + dy * n + dx; ln = np.hypot(dx, dy) * PX * q; sl = np.abs(hq.ravel()[a] - hq.ravel()[b]) / ln; c = ln * (1 + (sl / 0.11) ** 2) + bad.ravel()[b] * 4000 + wet.ravel()[b] * ln * 5; rr.append(a.ravel()); cc.append(b.ravel()); ww.append(c.ravel())
G = coo_matrix((np.concatenate(ww), (np.concatenate(rr), np.concatenate(cc))), (n * n, n * n)).tocsr(); path = np.zeros((N, N), bool)
for a, b in cfg["trails"]:
    pa, pb = [int(cfg["hubs"][k][1] * n) * n + int(cfg["hubs"][k][0] * n) for k in (a, b)]; dist, pred = dijkstra(G, directed=False, indices=pa, return_predecessors=True); p = [pb]
    while p[-1] != pa and p[-1] >= 0: p.append(pred[p[-1]])
    p = np.array(p); pts = np.stack([p % n, p // n], 1).astype(np.float32) * q; pts = nd.gaussian_filter1d(pts, 3.0, axis=0, mode="nearest"); sl = 0
    for t in np.linspace(0, len(pts) - 1, len(pts) * 14): i = int(t); f = t - i; w = pts[i] * (1 - f) + pts[min(i + 1, len(pts) - 1)] * f; path[int(w[1]) % N, int(w[0]) % N] = True
    say("trail", a, "-", b, "%.1f km" % (len(p) * q * PX * 1.2 / 1000))
pd_, pi = nd.distance_transform_edt(~path, return_indices=True); pdm = pd_.astype(np.float32) * PX; hsmo = g(h, 4); along = hsmo[pi[0], pi[1]]; along = g(along, 3); k = ss(2.5, 17, pdm); keep = (vd > 24) & land; h = np.where(keep, h * k + along * (1 - k), h)
h = np.where(land & (vd > 19), np.maximum(h, 0.45), h); say("trails")
H = np.clip((h + SEA) / FULL, 0, 1); np.savez_compressed(here + "/height.npz", h=h.astype(np.float32), land=land, reg=reg.astype(np.uint8), vd=vd, lk=lk, ld=ld, pdm=pdm, clear=clear, dl=dl, ds=ds, r1=r1, r2=r2, mesa=(mesa * (mesa_d > 0)).astype(np.float32), soft=soft.astype(np.float16), lake=lake, lava=lavam, plate=plate)
v16 = np.round(H * 65535).astype(np.uint16); rg = np.zeros((N, N, 3), np.uint8); rg[..., 0] = v16 & 255; rg[..., 1] = v16 >> 8; Image.fromarray(rg).save(out + "/heightmap_30km.png", optimize=True)
mc = np.array([[0, 255, 0], [128, 128, 128], [255, 255, 255], [255, 0, 0], [255, 255, 0]], np.uint8); Image.fromarray(mc[reg[::2, ::2]]).save(out + "/biome_mask_30km.png", optimize=True)
gy, gx = np.gradient(h, PX); st = np.degrees(np.arctan(np.hypot(gx, gy))); names = "jungle mountains snow lava_ash desert".split()
for i, nme in enumerate(names): k = (reg == i) & land; say(f"{nme:9s} height {h[k].min():.0f}..{h[k].max():.0f} m, mean {h[k].mean():.0f}; steeper than 45 deg {100*(st[k]>45).mean():.1f}%, under 15 deg {100*(st[k]<15).mean():.0f}%")
lx, ly, lz = -0.55, -0.62, 0.56; nz = 1 / np.sqrt(1 + gx ** 2 + gy ** 2); sh = np.clip((-gx * lx * -1 * -1 - gy * ly * -1 * -1) * nz + lz * nz, 0, 1); sh = np.clip((-(gx * lx + gy * ly) + lz) * nz, 0, 1)
bc = np.array([[70, 140, 50], [130, 128, 126], [238, 243, 250], [70, 62, 62], [226, 182, 96]], np.float32); c = np.einsum("kij,kc->ijc", soft.astype(np.float32), bc); c[(lk < 1)] = (150, 205, 235); c[(ld < 1)] = (255, 100, 20); c[(vd < 11)] = (50, 120, 170); c[pdm < 3.5] = (140, 105, 70); c[~land] = (30, 80, 130); c = c * (0.35 + 0.95 * sh)[..., None]
Image.fromarray(np.clip(c, 0, 255).astype(np.uint8)).resize((1400, 1400), Image.LANCZOS).save(here + "/relief.png"); say("done")
