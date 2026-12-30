# Fits the island pictures to the real 30 km island. The drawing was painted for 6 km, so at 30 km its camps,
# trails and rivers' depth were five times too big and nothing smaller than 60 m was left. This keeps every
# big shape where it is, adds hills, gullies and dunes in between, takes the painted camps and trails out,
# and picks the places of the gates and the way of the trails, which the game draws at their real size.
#   7_fit_30km.py <libs or .> <folder with the five old pictures (git show 27ab2f5:world/...)> <project> <work>
import sys, time, json, os; sys.path.insert(0, sys.argv[1])
import numpy as np
from PIL import Image
from scipy import ndimage as nd
from scipy.sparse import coo_matrix
from scipy.sparse.csgraph import dijkstra
from concurrent.futures import ThreadPoolExecutor

old, project, work = sys.argv[2:5]
N = 2048; SIZE = 30000.0; PX = SIZE / N; FULL = 2200.0; SEA = 0.04 * FULL; T0 = time.time()
REGIONS = ["jungle", "mountains", "snow", "lava_ash", "desert"]
COLORS = {"jungle": (0, 255, 0), "mountains": (128, 128, 128), "snow": (255, 255, 255), "lava_ash": (255, 0, 0), "desert": (255, 255, 0)}
def say(*a): print("[%.0fs]" % (time.time() - T0), *a, flush=True)
def g(a, s): return nd.gaussian_filter(a.astype(np.float32), s, mode="nearest")
pool = ThreadPoolExecutor(6)
def many(*jobs): return [f.result() for f in [pool.submit(*j) for j in jobs]]
def ss(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def up(a): return nd.zoom(a.astype(np.float32), 2, order=1, mode="nearest", grid_mode=True)
def down(a): return a.reshape(N // 2, 2, N // 2, 2, *a.shape[2:]).mean((1, 3))
def far_from(mask): return nd.distance_transform_edt(~mask).astype(np.float32) * PX
src = open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "4_build_heights.py")).read()
Y, X = np.mgrid[0:N, 0:N].astype(np.float32)
ns = dict(np=np, N=N, PX=PX, nd=nd, X=X, Y=Y); exec(src[src.index("def basis("):src.index("W1 = (noise(")], ns); noise = ns["noise"]
world = json.load(open(project + "/data/world_rules.json", encoding="utf8"))
kingdom = json.load(open(project + "/data/kingdom_rules.json", encoding="utf8"))
rules = json.load(open(project + "/data/gate_rules.json", encoding="utf8"))
roster = json.load(open(project + "/data/roster_manifest.json", encoding="utf8"))["warriors"]

# --- the old pictures
rg = np.asarray(Image.open(old + "/heightmap_30km.png").convert("RGB")).astype(np.float32)
h = (rg[..., 0] + rg[..., 1] * 256) / 65535 * FULL - SEA # metres above the sea
mask = np.asarray(Image.open(old + "/biome_mask_30km.png").convert("RGB")).astype(int)
region = np.argmin(np.stack([np.abs(mask - np.array(COLORS[r])).sum(-1) for r in REGIONS]), 0).repeat(2, 0).repeat(2, 1)
color = np.asarray(Image.open(old + "/ground_color_30km.png")).astype(np.float32) / 255
weights = np.asarray(Image.open(old + "/ground_weights_30km.png")).astype(np.float32) / 255
plants = np.asarray(Image.open(old + "/plants_30km.png")).astype(np.float32) / 255
land = h > 0; soft = np.stack([g(region == k, 9) for k in range(5)]); soft /= soft.sum(0); J, M, Sn, Lv, D = soft
total = weights.sum(-1); lava = up(((total < 0.1) & (down(land.astype(np.float32)) > 0.5)).astype(np.float32)) > 0.5
ice = up(((weights[..., 2] > 0.6 * np.maximum(total, 1e-3)) & (total < 0.62) & (total >= 0.1)).astype(np.float32)) > 0.5
ice = nd.binary_opening(ice, iterations=1); sea = nd.binary_opening(~land, iterations=12); sea = nd.binary_dilation(sea, iterations=14) & ~land
dw, dsea, dice, dl = many(*[(far_from, m) for m in (~land, sea, ice, lava)]); say("read; land %.0f km2, ice %.1f, lava %.1f" % (land.sum() * PX * PX / 1e6, ice.sum() * PX * PX / 1e6, lava.sum() * PX * PX / 1e6))

# --- take the painted camps, trails and clearings out: fill them from what is around
centers = {r: np.array(world["regions"][r]["center"]) for r in REGIONS}
def round_(u, v): return np.hypot(X + .5 - u * N, Y + .5 - v * N) * PX
hub_d = np.min([round_(*c) for c in centers.values()], 0)
plot_uv = {p["id"]: centers[p["region"]] + np.array(p["offset"]) for p in kingdom["plots"]}
plot_d = np.min([round_(*c) for c in plot_uv.values()], 0)
bare = 1 - plants.sum(-1) / np.maximum(nd.grey_closing(plants.sum(-1), size=(5, 5)), 1e-3) # Trails are thin lines where nothing grows.
line = up((bare > 0.35).astype(np.float32)) > 0.4; line &= land & (dw > 60) & ~lava & ~ice & (dice > 30) & (h < 520)
steep = np.degrees(np.arctan(np.hypot(*np.gradient(g(h, 1), PX))))
line &= (steep < 28)
holes = nd.binary_dilation(line, iterations=2) | (hub_d < 260) | (plot_d < 170)
def fill(a, hole, s):
    w = (~hole).astype(np.float32); out = a.copy(); todo = hole.copy()
    for k in (s, s * 3, s * 9):
        if not todo.any(): break
        n, *v = many((g, w, k), *[(g, a[..., i] * w, k) for i in range(a.shape[2])]); v = np.stack(v, -1) / np.maximum(n, 1e-4)[..., None]
        use = todo & (n > 0.02); out[use] = v[use]; todo &= ~use
    return out
rgb = fill(color[..., :3], holes, 2.0); grain = noise(70, 2, seed=300); rgb[holes] *= (1 + 0.05 * grain[holes])[..., None]
small = down(holes.astype(np.float32)) > 0.2; weights = fill(weights, small, 1.2); plants = fill(plants, small, 1.2); say("camps and trails filled in")

# --- relief between the big shapes, in metres. Water, ice, lava, camps and plots stay as they are.
W1 = (noise(1500, 3, seed=1) * 26, noise(1500, 3, seed=2) * 26)
calm = ss(25, 260, dw) * ss(10, 170, dice) * ss(20, 160, dl) * (1 - 0.75 * (1 - ss(70, 330, np.minimum(hub_d, plot_d + 40))))
hills, small_hills, ridges, crags = many((lambda: noise(520, 4, seed=30, erode=0.35, warp=W1),), (noise, 190, 3, 0.5, 31), (lambda: noise(560, 4, 0.55, seed=40, ridged=True, warp=W1),), (noise, 170, 3, 0.55, 42, True))
wall = ss(12, 30, steep) # Gullies belong on the mountain sides; the passes between them stay easy to walk.
def dunes(wave, amp, seed, ang):
    a = np.deg2rad(ang); t = (X * np.cos(a) + Y * np.sin(a)) * PX / wave + noise(1600, 3, seed=seed) * 3.0 + noise(420, 2, seed=seed + 1) * 0.5; f = t - np.floor(t)
    return ss(0, 1, np.where(f < 0.70, f / 0.70, (1 - f) / 0.30)) * amp * np.clip(0.5 + noise(900, 2, seed=seed + 2) * 1.3, 0.05, 1.3)
mesa = ss(14, 26, steep) * D
add = J * (hills * 17 + small_hills * 5) + M * (ridges * (9 + 46 * wall) + crags * (3 + 15 * wall)) + Sn * (hills * 15 + small_hills * 4 + ridges * 34 * wall) + Lv * (np.abs(hills) * 17 + np.abs(small_hills) * 9 - 6) + (dunes(210, 10, 83, 28) + dunes(92, 2.6, 90, 44) - 5) * (1 - g(mesa, 4)) * ss(0.5, 0.95, D)
new = h + add * calm; shallow = -h; new = np.where(land, np.maximum(new, np.minimum(h, 0.45)), h * 0.2) # Rivers keep their old depth, so they can still be waded.
out_at_sea = far_from(~sea); new = np.where(sea, -0.15 - 17.2 * ss(0, 650, out_at_sea), new) # The sea gets deep within 650 m.
new = np.where(land & (dw > 40), np.maximum(new, 0.6), new)
for i in range(16): # Nothing juts out like a needle.
    lap = nd.uniform_filter(new, 3) - new; st = np.hypot(*np.gradient(new, PX)); new += np.where(land, lap * np.clip(st - 1.35, 0, 1) * 0.8, 0)
say("relief")

# --- gates: spread over the land of their character, common ones near the camp, legendary ones far out
q = 4; n = N // q; HQ = nd.uniform_filter(new, q)[q // 2::q, q // 2::q]; idx = np.arange(n * n).reshape(n, n); step = PX * q
near = lambda a: a[q // 2::q, q // 2::q]
bad = near(nd.binary_dilation(~land & (h < -4.2), iterations=5)) | (near(dl) < 70); wet = near(dw) < 12; frozen = near(dice) < 8
rows, cols, cost = [], [], []
for dy, dx in ((0, 1), (1, 0), (1, 1), (1, -1), (1, 2), (2, 1), (1, -2), (2, -1)):
    a = idx[max(0, -dy):n - max(0, dy), max(0, -dx):n - max(0, dx)]; b = a + dy * n + dx; ln = np.hypot(dx, dy) * step
    sl = np.abs(HQ.ravel()[a] - HQ.ravel()[b]) / ln; c = ln * (1 + (sl / 0.16) ** 2 + 60 * (sl > 0.6)) + (bad.ravel()[a] | bad.ravel()[b]) * 90000 + (wet.ravel()[a] | wet.ravel()[b]) * ln * 4 + (frozen.ravel()[a] | frozen.ravel()[b]) * ln * 2
    rows.append(a.ravel()); cols.append(b.ravel()); cost.append(c.ravel())
rows, cols, cost = np.concatenate(rows), np.concatenate(cols), np.concatenate(cost)
def graph(used): c = np.where(used[rows] & used[cols], cost * 0.25, cost); return coo_matrix((c, (rows, cols)), (n * n, n * n)).tocsr()
def node(uv): return int(uv[1] * n) * n + int(uv[0] * n)
walk = graph(np.zeros(n * n, bool)); gy, gx = np.gradient(HQ, step); flat = nd.maximum_filter(np.degrees(np.arctan(np.hypot(gx, gy))), 3)
luck = np.random.default_rng(int(rules["place_seed"])); uv_at = lambda k: np.array([(k % n + .5) / n, (k // n + .5) / n]); sites = [c for c in centers.values()] + list(plot_uv.values()); gates = []
peak = near(g(new, 12)); order = sorted(roster, key=lambda w: ["legendary", "epic", "rare", "common"].index(w["rarity"]))
from_site = lambda s: np.hypot(X[::q, ::q] / N - s[0], Y[::q, ::q] / N - s[1]) * SIZE
other = np.min([from_site(s) for s in sites], 0)
for r_i, r in enumerate(REGIONS):
    d = dijkstra(walk, directed=False, indices=node(centers[r])).reshape(n, n); inside = nd.distance_transform_edt(near(region) == r_i) * step
    ok = (d < 60000) & (inside > 330) & (flat < 13) & (near(dw) > 120) & (near(dsea) > 500) & (near(dl) > 140) & (near(dice) > 60)
    away = np.hypot(X[::q, ::q] / N - centers[r][0], Y[::q, ::q] / N - centers[r][1]) * SIZE
    for w in [w for w in order if w["primary_biome"] == r]:
        lo, hi = rules["far_from_camp_m"][w["rarity"]]; count = int(rules["gates_per_rarity"][w["rarity"]])
        for i in range(count):
            ring = lo + (hi - lo) * (i + 0.5) / count
            score = -np.abs(away - ring) / 900 + np.clip(other, 0, 2600) / 700 + luck.random((n, n)) * 0.5
            if w["rarity"] == "legendary": score += peak / 260 if w["category"] in ("fang", "pack") else (np.exp(-near(dl if w["category"] == "venom" else dice) / 400) * 3)
            score[~ok | (other < rules["apart_m"])] = -1e9; k = int(score.argmax()); assert score.ravel()[k] > -1e8, (r, w["id"], i)
            uv = uv_at(k); other = np.minimum(other, from_site(uv)); gates.append({"id": "%s_%d" % (w["id"], i + 1), "warrior": w["id"], "region": r, "at": [round(float(uv[0]), 5), round(float(uv[1]), 5)]})
    say(r, "gates", sum(x["region"] == r for x in gates))

# --- trails: each place joins the nearest trail by the easiest way
used = np.zeros(n * n, bool); lines = []; ends = {("camp", r): node(c) for r, c in centers.items()}
def join(a, b):
    dist, pred = dijkstra(graph(used), directed=False, indices=a, return_predecessors=True); p = [b]
    while p[-1] != a: p.append(int(pred[p[-1]]))
    return p[::-1]
def lay(p): # Keeps only the part that is not a trail yet, plus one point to meet the old one.
    part = [p[0]]
    for k in p[1:]:
        fresh = not used[k]
        if fresh or not used[part[-1]]: part.append(k)
        else:
            if len(part) > 1: lines.append(part)
            part = [k]
    if len(part) > 1: lines.append(part)
    used[p] = True
for a, b in (("jungle", "mountains"), ("mountains", "snow"), ("mountains", "lava_ash"), ("mountains", "desert"), ("jungle", "desert"), ("jungle", "snow"), ("lava_ash", "desert"), ("snow", "lava_ash")): lay(join(ends["camp", a], ends["camp", b]))
say("roads between camps")
left = [node(uv) for uv in plot_uv.values()] + [node(x["at"]) for x in gates]
while left:
    dist, pred, _ = dijkstra(graph(used), directed=False, indices=np.where(used)[0], return_predecessors=True, min_only=True); left.sort(key=lambda k: dist[k]); taken = []
    for k in left: # Several at once, as long as they do not run into each other.
        p = [k]
        while not used[p[-1]] and pred[p[-1]] >= 0: p.append(int(pred[p[-1]]))
        if taken and (len(taken) >= 12 or dist[k] > dist[left[0]] * 1.6 + 400): break
        lay(p); taken.append(k)
    left = [k for k in left if k not in taken]
say(len(lines), "trails")
where = {node(c): c for c in list(centers.values()) + list(plot_uv.values())}; where.update({node(x["at"]): np.array(x["at"]) for x in gates})
trails = []; longest = 0.0
for p in lines:
    pts = np.array([where.get(k, uv_at(k)) for k in p]); first, last = pts[0].copy(), pts[-1].copy()
    if len(pts) > 3: pts = nd.gaussian_filter1d(pts, 1.3, axis=0, mode="nearest"); pts[0], pts[-1] = first, last
    trails.append([[round(float(u), 6), round(float(v), 6)] for u, v in pts]); longest += np.hypot(*np.diff(pts, axis=0).T).sum() * SIZE
say("%.0f km of trails" % (longest / 1000))
path = np.zeros((N, N), bool)
for t in trails:
    t = np.array(t) * N; k = np.linspace(0, len(t) - 1, len(t) * 10); xs, ys = np.interp(k, np.arange(len(t)), t[:, 0]), np.interp(k, np.arange(len(t)), t[:, 1]); path[np.clip(ys, 0, N - 1).astype(int), np.clip(xs, 0, N - 1).astype(int)] = True
pd_, pi = nd.distance_transform_edt(~path, return_indices=True); pd_ = pd_.astype(np.float32) * PX; smooth = g(new, 3); along = g(smooth[pi[0], pi[1]], 2); k = ss(8, 62, pd_)
new = np.where(land & (dw > 25) & ~ice, new * k + np.maximum(along, 0.5) * (1 - k), new)
gate_d = np.min([round_(*x["at"]) for x in gates], 0)
for uv, r_, fade in [(c, 45, 70) for c in centers.values()] + [(c, 34, 60) for c in plot_uv.values()] + [(np.array(x["at"]), 26, 60) for x in gates]:
    cx, cy = int(uv[0] * N), int(uv[1] * N); box = (slice(cy - 12, cy + 13), slice(cx - 12, cx + 13)); r = np.hypot(X[box] + .5 - uv[0] * N, Y[box] + .5 - uv[1] * N) * PX
    part = new[box]; lv = float(np.median(part[r < max(r_, 24)])); k = ss(r_, r_ + fade, r); new[box] = part * k + max(lv, 1.5) * (1 - k)
say("ground levelled under camps, plots, gates and trails")

# --- how bumpy the ground is, in metres (the blue channel, 255 = 8 m). The game adds the bumps itself.
rough = J * 1.7 + M * (1.9 + 3.2 * wall) + Sn * (1.3 + 1.8 * wall) + Lv * 2.7 + D * 1.0
rough *= ss(4, 90, dw) * ss(0, 60, dice) * ss(6, 60, dl) * (0.3 + 0.7 * ss(10, 60, pd_)) * ss(20, 110, hub_d) * ss(16, 90, plot_d) * ss(12, 80, gate_d); rough = np.where(land, rough, 0)

# --- colours follow the new relief: hollows darker, crests lighter, and no two meadows alike
ao = np.ones((N, N), np.float32); before, after = np.where(land, h, 0), np.where(land, new, 0)
for s, k in ((2.2, .020), (7, .010)): ao *= np.clip(1 - k * ((g(after, s) - after) - (g(before, s) - before)), .74, 1.14)
tone = 1 + 0.07 * noise(420, 3, seed=202) + 0.05 * noise(110, 2, seed=203); warm = noise(700, 3, seed=204)[..., None] * np.array((.045, .01, -.04)) * (J + D)[..., None]
rgb = np.where(land[..., None], rgb * ao[..., None] * tone[..., None] * (1 + warm), rgb)
def mix(a, b, t): return np.asarray(a, np.float32) + (np.asarray(b, np.float32) - np.asarray(a, np.float32)) * t[..., None]
deep = -new; blue = mix(mix((.36, .74, .70), (.10, .47, .60), ss(.3, 4.5, deep)), (.035, .17, .34), ss(4, 15, deep)); shore = ss(0, 40, out_at_sea) * sea; rgb = np.where(sea[..., None], mix(rgb, blue, shore), rgb)
alpha = np.where(sea, 1 - ss(0, 1.3, deep), color[..., 3]); alpha = np.where(land & ~nd.binary_dilation(lava, iterations=3), 0, alpha)

# --- meadows in the mountain valleys, and a jungle that deserves the name
slope = np.degrees(np.arctan(np.hypot(*np.gradient(g(new, 1), PX)))); alp = (1 - ss(13, 24, slope)) * (1 - ss(520, 780, new)) * np.clip(M * 1.4 - .2, 0, 1) * ss(-.25, .15, noise(340, 3, seed=205)) * land
rgb = mix(rgb, mix((.36, .45, .18), (.47, .53, .25), ss(-.5, .5, noise(120, 2, seed=206))) * tone[..., None], alp * .85)
al = down(alp); weights = mix(weights, (1, 0, 0, 0), al * .85); grows = down(land.astype(np.float32)) * (plants.sum(-1) > .06); woods = down(g(J, 2)) * grows * (1 - ss(28, 38, down(slope))) * (1 - weights[..., 1])
plants[..., 0] = np.maximum(plants[..., 0] * np.where(down(M) > .5, .8, 1), np.maximum(woods * .19, al * .30)); plants[..., 1] = np.maximum(plants[..., 1], al * .62); plants[..., 3] = np.maximum(plants[..., 3], np.maximum(woods * .42, al * .22))

# --- ground weights: ice is plain "snow" at six tenths, so that only lava comes near nothing
wi = down(ice.astype(np.float32)); weights /= np.maximum(weights.sum(-1, keepdims=True), 1e-3); weights = weights * (1 - wi[..., None]) + np.array((0, 0, .6, 0)) * wi[..., None]
hot = down(lava.astype(np.float32)) > 0.5; weights[hot] = 0; plants *= (1 - np.maximum(wi, hot))[..., None]
H = np.clip((new + SEA) / FULL, 0, 1); v16 = np.round(H * 65535).astype(np.uint16); out = np.zeros((N, N, 3), np.uint8); out[..., 0] = v16 & 255; out[..., 1] = v16 >> 8; out[..., 2] = np.clip(rough / 8 * 255, 0, 255)
save = lambda a, name: Image.fromarray((np.clip(a, 0, 1) * 255 + .5).astype(np.uint8) if a.dtype != np.uint8 else a).save(project + "/world/" + name, optimize=False, compress_level=7)
save(out, "heightmap_30km.png"); save(np.dstack([rgb, alpha]), "ground_color_30km.png"); save(weights, "ground_weights_30km.png"); save(plants, "plants_30km.png")
def table(path_, about, key, items): open(path_, "w", encoding="utf8", newline="\n").write('{\n\t"_about": %s,\n\t"%s": [\n%s\n\t]\n}\n' % (json.dumps(about), key, ",\n".join("\t\t" + json.dumps(x) for x in items)))
table(project + "/data/gates.json", "Where the gates stand (0..1 across the map). Made by tools/art/7_fit_30km.py; the numbers per character are in gate_rules.json.", "gates", gates)
table(project + "/data/trails.json", "The way of the trails (0..1 across the map), made by tools/art/7_fit_30km.py.", "trails", trails)
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import gate_facing; gate_facing.turn(project); say("saved")

# --- a look at it, and what can be walked
gy, gx = np.gradient(new, PX); st = np.degrees(np.arctan(np.hypot(gx, gy))); nz = 1 / np.sqrt(1 + gx * gx + gy * gy); lit = np.clip((0.5 * gx + 0.6 * gy + 0.62) * nz, 0, 1)
for i, r in enumerate(REGIONS): k = (region == i) & land; say("%-9s height %4.0f..%4.0f m, steeper than 45 deg %4.1f%%, under 15 deg %3.0f%%" % (r, new[k].min(), new[k].max(), 100 * (st[k] > 45).mean(), 100 * (st[k] < 15).mean()))
V = rgb * np.where(land, .45 + .85 * lit, 1)[..., None]; V[nd.binary_dilation(path, iterations=1)] = (.75, .3, .1); V = np.where((alpha > .4)[..., None] & land[..., None], (1, .42, .08), V)
im = Image.fromarray((np.clip(V, 0, 1) * 255).astype(np.uint8)); from PIL import ImageDraw; dr = ImageDraw.Draw(im); tint = {"common": (255, 255, 255), "rare": (60, 160, 255), "epic": (200, 80, 255), "legendary": (255, 200, 0)}; kind = {w["id"]: w["rarity"] for w in roster}
for x in gates: a, b = x["at"][0] * N, x["at"][1] * N; dr.ellipse((a - 9, b - 9, a + 9, b + 9), fill=tint[kind[x["warrior"]]], outline=(0, 0, 0), width=2)
for c in centers.values(): a, b = c * N; dr.rectangle((a - 10, b - 10, a + 10, b + 10), fill=(255, 0, 0), outline=(0, 0, 0), width=2)
im.resize((1200, 1200), Image.LANCZOS).save(work + "/fitted.png"); say("done")
