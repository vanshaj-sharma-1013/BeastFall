"""Blender: dense body -> game mesh. Decimates with more triangles for head and hands, unwraps with more texture for them,
and writes <out>_low.npz (corner positions, normals and UVs).
prep_blender.py -- <out> <triangles> <head UV scale> [<body.npz>]"""
import bpy, sys, math, numpy as np
from mathutils.kdtree import KDTree; from mathutils.bvhtree import BVHTree
a = sys.argv[sys.argv.index("--") + 1:]; out, tris, uvk = a[0], int(a[1]), float(a[2]); import os; d = np.load(out + ("_shape.npz" if os.path.exists(out + "_shape.npz") else "_body.npz")); V, F, N = d["v"].astype(np.float64), d["f"], d["n"]
head_y = float(d["head_y"]) if "head_y" in d else 1.52; hand_x = float(d["hand_x"]) if "hand_x" in d else 0.68; mx = (V[:, 0].min() + V[:, 0].max()) / 2; mx *= abs(mx) > .03; hand_x -= abs(mx)      # hands start this far from the middle; the lynx stands to one side
Z = [d["zoom"][i] for i in range(len(d["zoom"]))] if "zoom" in d else []  # extra places: x, y, z, radius, scale
HANDS = float(os.environ.get("HANDS", 1.7)); PC = np.load(out + "_pieces.npz") if os.path.exists(out + "_pieces.npz") else None; PC = PC if PC is not None and len(PC["f"]) else None
# Places that need more triangles are blown up before decimating and shrunk back after it.
top = V[(V[:, 1] > head_y) & (np.abs(V[:, 0]) < .2)]; hc = np.median(top, 0)
spots = [(np.array(c[:3]), c[3], c[4]) for c in Z] + [(hc, .15, 2.0)] + [(np.array([mx + s * (hand_x + .05), V[s * (V[:, 0] - mx) > hand_x, 1].mean(), V[s * (V[:, 0] - mx) > hand_x, 2].mean()]), .095, HANDS) for s in (1, -1)]
def curve(R, k):
    r = np.linspace(0, 4, 8001); s = np.where(r < R, k, 1 + (k - 1) * np.clip(1 - (r - R) / (1.2 * R), 0, 1) ** 2); return r, np.r_[0, np.cumsum((s[1:] + s[:-1]) / 2 * np.diff(r))]
def warp(p, back=False):
    for c, R, k in (spots[::-1] if back else spots):
        q = p - c; r = np.linalg.norm(q, axis=1); x, y = curve(R, k); g = np.interp(r, y, x) if back else np.interp(r, x, y); p = c + q * (g / np.maximum(r, 1e-9))[:, None]
    return p
G2B = lambda p: np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1); B2G = lambda p: np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1)
bpy.ops.wm.read_factory_settings(use_empty=True); me = bpy.data.meshes.new("Body"); co = G2B(warp(V)).astype(np.float32)
me.vertices.add(len(V)); me.vertices.foreach_set("co", co.ravel()); me.loops.add(F.size); me.loops.foreach_set("vertex_index", F.ravel().astype(np.int32)); me.polygons.add(len(F)); me.polygons.foreach_set("loop_start", np.arange(0, F.size, 3, dtype=np.int32)); me.update(calc_edges=True)
ob = bpy.data.objects.new("Body", me); bpy.context.collection.objects.link(ob); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
m = ob.modifiers.new("d", "DECIMATE"); m.ratio = (tris - (len(PC["f"]) if PC is not None else 0)) / len(F); bpy.ops.object.modifier_apply(modifier="d"); me = ob.data
n = len(me.vertices); co = np.empty(n * 3, np.float32); me.vertices.foreach_get("co", co); low = warp(B2G(co.reshape(-1, 3).astype(np.float64)), True); me.vertices.foreach_set("co", G2B(low).astype(np.float32).ravel()); me.update()
# Claws, spikes and ear tips end in a point again: where the dense body has a tip, the blunt end of the light mesh is drawn together there.
def tri_of(me): t = np.empty(len(me.polygons) * 3, np.int32); me.loops.foreach_get("vertex_index", t); return t.reshape(-1, 3)
def drawn(low, tri, tips, reach=.0070, most=8):
    done = 0
    for tip in tips:
        d = tip[3:6]; end = tip[:3] + d * .0012; near = np.nonzero(np.linalg.norm(low - end, axis=1) < reach)[0]; used = np.zeros(len(low), bool); used[tri.ravel()] = True; near = near[used[near]]
        if not len(near): near = np.array([np.where(used, np.linalg.norm(low - end, axis=1), 9).argmin()])
        if np.linalg.norm(low[near] - end, axis=1).min() > .014: continue
        first = near[np.linalg.norm(low[near] - end, axis=1).argmin()]; hot = tri[np.isin(tri, near).any(1)]; group = {int(first)}; grown = True      # only corners that hang together
        while grown:
            grown = False
            for q in hot:
                inside = [int(i) for i in q if int(i) in group]
                if inside:
                    for i in q:
                        if int(i) not in group and i in near and len(group) < most: group.add(int(i)); grown = True
        g = np.array(sorted(group)); to = np.arange(len(low)); to[g] = g[0]; t2 = to[tri]; ok = (t2[:, 0] != t2[:, 1]) & (t2[:, 1] != t2[:, 2]) & (t2[:, 2] != t2[:, 0]); t2 = t2[ok]
        k = np.sort(t2, 1); _, inv, cnt = np.unique(k, axis=0, return_inverse=True, return_counts=True); t2 = t2[cnt[inv.ravel()] == 1]                 # flaps with nothing between them
        E = np.sort(np.r_[t2[:, [0, 1]], t2[:, [1, 2]], t2[:, [2, 0]]], 1); _, c = np.unique(E[:, 0].astype(np.int64) * len(low) + E[:, 1], return_counts=True)
        if (c != 2).any(): continue
        low = low.copy(); low[g[0]] = end; tri = t2; done += 1
    left = np.unique(tri); new = np.full(len(low), -1); new[left] = np.arange(len(left)); return low[left], new[tri], done
tri = tri_of(me); E_ = np.sort(np.r_[tri[:, [0, 1]], tri[:, [1, 2]], tri[:, [2, 0]]], 1); _, c_ = np.unique(E_[:, 0].astype(np.int64) * len(low) + E_[:, 1], return_counts=True); print("PREP after decimating: edges not used twice %d" % (c_ != 2).sum())
tips = np.load(out + "_tips.npy"); tips = tips[np.abs(tips[:, 0] - mx) < hand_x - .02]; low, tri, done = drawn(low, tri, tips); BV, BT = len(low), len(tri); cap = np.zeros(BT, bool); piece = np.zeros(BT, np.int32); sewn = set()
if PC is not None:                                                # the collars of the fingers are laid on the skin of the palm
    PV = PC["v"].astype(np.float64); laid = np.zeros(len(PV), bool)
    if len(PC["collar"]):
        skin = BVHTree.FromPolygons(low.tolist(), tri.tolist())
        C_ = PC["collar"]; cut_ = np.r_[0, np.nonzero(np.abs(np.diff(C_[:, 1:4], axis=0)).max(1) > 1e-7)[0] + 1, len(C_)]
        for a_, b_ in zip(cut_[:-1], cut_[1:]):
            ids_ = C_[a_:b_, 0].astype(int); o_ = C_[a_, 1:4]; way = PV[ids_] - o_; own_ = np.linalg.norm(way, axis=1); way /= own_[:, None]; r_ = own_.copy(); hit = np.zeros(len(ids_), bool)
            for q_ in range(len(ids_)):
                p_, n_, _, _ = skin.ray_cast(o_.tolist(), way[q_].tolist(), float(C_[a_, 4]))
                if p_ is not None and np.dot(n_, way[q_]) > .12: r_[q_] = np.linalg.norm(np.array(p_) - o_) + .0002; hit[q_] = True
            side_ = np.maximum(np.roll(r_, 1), np.roll(r_, -1)); hit &= r_ < 1.35 * side_; r_ = np.where(hit, r_, own_)      # no corner may stick out by itself
            PV[ids_] = o_ + way * r_[:, None]; laid[ids_] = hit
        print("PREP collars laid on the skin: %d of %d corners" % (laid.sum(), len(PC["collar"])))
if PC is not None: low = np.r_[low, PV]; tri = np.r_[tri, PC["f"] + BV]; cap = np.r_[cap, PC["cap"]]; piece = np.r_[piece, PC["id"] + 1]; sewn = {(min(a_, b_) + BV, max(a_, b_) + BV) for a_, b_ in PC["seam"].tolist()}
bpy.data.objects.remove(ob); me = bpy.data.meshes.new("Body"); me.from_pydata(G2B(low).tolist(), [], tri.tolist()); me.update(calc_edges=True); ob = bpy.data.objects.new("Body", me); bpy.context.collection.objects.link(ob); bpy.context.view_layer.objects.active = ob; ob.select_set(True); n = len(low)
print("PREP tips found %d, drawn to a point %d" % (len(tips), done))
T = len(me.polygons); tri = tri_of(me)
import os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__))); import charts
lab = charts.cut(low[:BV], tri[:BT], first=[z[:3] for z in Z]); lab = lab if PC is None else np.r_[lab, lab.max() + 1 + PC["chart"]]; nb = charts.neighbours(tri); own = np.empty(T * 3, np.int32); me.loops.foreach_get("edge_index", own); own = own.reshape(-1, 3); me.uv_layers.new(name="UVMap"); ar3 = np.linalg.norm(np.cross(low[tri[:, 1]] - low[tri[:, 0]], low[tri[:, 2]] - low[tri[:, 0]]), axis=1) / 2 + 1e-12
def unwrap():
    seam = np.zeros(len(me.edges), bool)
    for k in range(3): seam[own[(nb[:, k] < 0) | (lab[nb[:, k]] != lab), k]] = True
    for t in range(BT, T):
        for k in range(3):
            a_, b_ = int(tri[t, k]), int(tri[t, (k + 1) % 3])
            if (min(a_, b_), max(a_, b_)) in sewn: seam[own[t, k]] = True
    me.edges.foreach_set("use_seam", seam); me.update(); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.unwrap(method="MINIMUM_STRETCH", fill_holes=True, correct_aspect=False, margin=0.001, iterations=20); bpy.ops.uv.select_all(action="SELECT"); bpy.ops.uv.average_islands_scale(); bpy.ops.object.mode_set(mode="OBJECT")
    UV = np.empty(T * 6, np.float32); me.uv_layers.active.uv.foreach_get("vector", UV); return UV.reshape(T, 3, 2).astype(np.float64)
def stretch(UV):
    """How much each triangle is squeezed and pulled in the texture, compared with the rest."""
    e1, e2 = low[tri[:, 1]] - low[tri[:, 0]], low[tri[:, 2]] - low[tri[:, 0]]; x = np.linalg.norm(e1, axis=1) + 1e-12; ux = e1 / x[:, None]; h = (e2 * ux).sum(1); y = np.linalg.norm(e2 - h[:, None] * ux, axis=1) + 1e-12; d1, d2 = UV[:, 1] - UV[:, 0], UV[:, 2] - UV[:, 0]; a_ = d1 / x[:, None]; b_ = (d2 - a_ * h[:, None]) / y[:, None]
    p_, q_ = (a_ ** 2).sum(1) + (b_ ** 2).sum(1), np.abs(a_[:, 0] * b_[:, 1] - a_[:, 1] * b_[:, 0]); r = np.sqrt(np.maximum(p_ * p_ - 4 * q_ * q_, 0)); hi, lo = np.sqrt((p_ + r) / 2), np.sqrt(np.maximum((p_ - r) / 2, 0)); s = np.sqrt((q_ * ar3).sum() / ar3.sum()); return lo / s, hi / s
def sprawling(UV):
    """Charts that fill only a small part of the smallest box around them: they waste texture."""
    a_ = np.abs((UV[:, 1, 0] - UV[:, 0, 0]) * (UV[:, 2, 1] - UV[:, 0, 1]) - (UV[:, 2, 0] - UV[:, 0, 0]) * (UV[:, 1, 1] - UV[:, 0, 1])) / 2; big = np.bincount(lab, a_); big /= big.sum(); o = []
    for k in np.nonzero(big > .012)[0]:
        p = UV[lab == k].reshape(-1, 2); box = min(np.ptp(p @ [np.cos(q), np.sin(q)]) * np.ptp(p @ [-np.sin(q), np.cos(q)]) for q in np.linspace(0, np.pi / 2, 19)[:-1]); full = big[k] * a_.sum() / box
        if full < (.36 if big[k] < .05 else .46): o.append(k)
    return o
def halves(t_):
    """The cheapest cut through a chart: short, not too far from its middle, and never through an eye."""
    m_ = low[tri[t_]].mean(1); w_ = ar3[t_]; q_ = (m_ - (m_ * w_[:, None]).sum(0) / w_.sum()) * np.sqrt(w_)[:, None]; ax = np.linalg.eigh(q_.T @ q_)[1]; inside = np.zeros(T + 1, bool); inside[t_] = True; best = (1e9, None); ln = [np.linalg.norm(low[tri[t_, k]] - low[tri[t_, (k + 1) % 3]], axis=1) for k in range(3)]
    for a_ in (2, 1):
        s_ = np.full(T + 1, np.nan); s_[t_] = m_ @ ax[:, a_]; own_ = s_[t_]; o_ = np.argsort(own_); cw = np.cumsum(w_[o_]) / w_.sum()
        for f_ in np.linspace(.20, .80, 31):
            x_ = own_[o_][min(np.searchsorted(cw, f_), len(o_) - 1)]; left_ = own_ < x_; L_ = sum(ln[k][left_ & inside[nb[t_, k]] & (s_[nb[t_, k]] >= x_)].sum() for k in range(3))
            for z in Z:
                if abs(np.dot(z[:3], ax[:, a_]) - x_) < z[3] * 1.4 and np.linalg.norm(m_ - z[:3], axis=1).min() < z[3]: L_ += 5
            c_ = (L_ + .03) / min(f_, 1 - f_)
            if c_ < best[0]: best = (c_, left_.copy())
    return best[1]
for round_ in range(8):
    UV = unwrap(); lo_, hi_ = stretch(UV); bad = (lo_ < .60) | (hi_ > 1.75); share = np.bincount(lab, bad * ar3) / np.bincount(lab, ar3); cen = np.stack([np.bincount(lab, ar3 * low[tri].mean(1)[:, c]) / np.bincount(lab, ar3) for c in range(3)], 1); onhead = (np.linalg.norm(cen - hc, axis=1) < .24) & (cen[:, 1] > head_y); worst = [k for k in np.nonzero(share > np.where(onhead, .05, .16))[0] if (lab == k).sum() > 24] if round_ < 3 else []; wide = [k for k in sprawling(UV) if k not in worst] if round_ < 7 else []
    if not worst and not wide: break
    for k in wide:
        t_ = np.nonzero((lab == k) & (np.arange(T) < BT))[0]
        if len(t_) > 60: lab[t_[halves(t_)]] = lab.max() + 1
    for k in worst:
        t_ = np.nonzero(lab == k)[0]; vs_, inv_ = np.unique(tri[t_], return_inverse=True); sub = charts.cut(low[vs_], inv_.reshape(-1, 3), cone=max(62 - 14 * (round_ + 1), 28), smallest=14)
        if sub.max() == 0: m_ = low[tri[t_]].mean(1); m_ -= m_.mean(0); sub = (m_ @ np.linalg.eigh(m_.T @ m_)[1][:, -1] > 0).astype(int)
        lab[t_] = np.where(sub == 0, k, lab.max() + sub)
    lab = np.unique(charts.parts(lab, nb), return_inverse=True)[1]
print("PREP charts %d after %d rounds, squeezed or pulled %.1f%% of the skin" % (lab.max() + 1, round_ + 1, 100 * (bad * ar3).sum() / ar3.sum())); lay = me.uv_layers.active.uv
# Islands: triangles joined over edges whose UVs agree.
key = {}; par = np.arange(T)
def find(i):
    while par[i] != i: par[i] = par[par[i]]; i = par[i]
    return i
R = np.round(UV * 65536).astype(np.int64)
for t in range(T):
    for k in range(3):
        a_, b_ = (int(tri[t, k]), int(R[t, k, 0]), int(R[t, k, 1])), (int(tri[t, k - 1]), int(R[t, k - 1, 0]), int(R[t, k - 1, 1])); e = (a_, b_) if a_ < b_ else (b_, a_)
        if e in key: par[find(t)] = find(key[e])
        else: key[e] = t
isl = np.array([find(i) for i in range(T)])
# One texture spot must never serve two places: the parts of an island that lie on top of others become islands of their own.
def texels(t):
    lo, hi = np.ceil(t.min(0)).astype(int), np.floor(t.max(0)).astype(int); (ax, ay), (bx, by), (cx, cy) = t; dd = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
    if (hi < lo).any() or abs(dd) < 1e-9: return []
    x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1)); u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / dd; v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / dd
    k = (u > 1e-6) & (v > 1e-6) & (u + v < 1 - 1e-6); return (y[k] * 65536 + x[k]).tolist()
size = 2048; spots_ = [texels(t) for t in UV.astype(np.float64) * size - .5]; near = [[] for _ in range(T)]; key = {}
for t in range(T):
    for k in range(3):
        a_, b_ = (int(tri[t, k]), int(R[t, k, 0]), int(R[t, k, 1])), (int(tri[t, k - 1]), int(R[t, k - 1, 0]), int(R[t, k - 1, 1])); e = (a_, b_) if a_ < b_ else (b_, a_)
        if e in key: near[t].append(key[e]); near[key[e]].append(t)
        else: key[e] = t
left = set(range(T)); parts = moved = 0; taken = set(); new = np.full(T, -1)
def grow(face, taken, name):
    group, queue = [], [face]
    while queue:
        i = queue.pop()
        if i in left and not any(s in taken for s in spots_[i]): left.discard(i); taken.update(spots_[i]); group.append(i); new[i] = name; queue += near[i]
    return group
for i in sorted(range(T), key=lambda i: -len(spots_[i])): grow(i, taken, isl[i])
while left: parts += 1; g = grow(next(iter(left)), set(), T + parts); moved += len(g); UV[g] += (3.0 * parts, 0)
# More texture for the head (and its places to zoom in on), a little more for the hands.
mid = low[tri].mean(1); area = np.linalg.norm(np.cross(low[tri[:, 1]] - low[tri[:, 0]], low[tri[:, 2]] - low[tri[:, 0]]), axis=1) + 1e-12; ids, inv = np.unique(new, return_inverse=True); w = np.bincount(inv, area); c = np.stack([np.bincount(inv, area * mid[:, k]) / w for k in range(3)], 1)
k = np.ones(len(ids)); ish = (np.linalg.norm(c - hc, axis=1) < .24) & (c[:, 1] > head_y); k[ish] = uvk; k[np.abs(c[:, 0] - mx) > hand_x] = 1.25
for z in Z: k[np.linalg.norm(c - np.array(z[:3]), axis=1) < z[3]] = max(uvk, 1) * (z[5] if len(z) > 5 else 1)
k[np.unique(inv[piece > 0])] *= 1.15; k[np.unique(inv[cap])] *= .15
UV *= k[inv][:, None, None]
# Smooth light: the normals come from the dense body, not from the few triangles that are left.
kd = KDTree(len(V)); [kd.insert(v, i) for i, v in enumerate(V.tolist())] ; kd.balance(); nn = np.zeros((n, 3)); f = np.zeros((n, 3)); g = np.cross(low[tri[:, 1]] - low[tri[:, 0]], low[tri[:, 2]] - low[tri[:, 0]])
for q in range(3):
    for c_ in range(3): f[:, c_] += np.bincount(tri[:, q], g[:, c_], n)
f /= np.linalg.norm(f, axis=1, keepdims=True) + 1e-20
for i, p in enumerate(low[:BV].tolist()):
    hits = kd.find_n(p, 24); j = [h[1] for h in hits]; w_ = np.array([math.exp(-(h[2] / .006) ** 2) for h in hits]) * np.clip(N[j] @ f[i], 0, 1) + 1e-9; s = (N[j] * w_[:, None]).sum(0); nn[i] = s / (np.linalg.norm(s) + 1e-9) if np.linalg.norm(s) > 1e-6 else f[i]
bad = (nn * f).sum(1) < .3; nn[bad] = f[bad]
if PC is not None:
    nn[BV:] = PC["n"]                                             # flesh takes over the light of the body where it comes out of it
    for i in np.nonzero(PC["lean"] > 0)[0] + BV:
        hits = kd.find_n(low[i].tolist(), 16); j = [h[1] for h in hits]; close = hits[0][2]
        if close > .008: continue
        w_ = np.exp(-(np.array([h[2] for h in hits]) / .004) ** 2) + 1e-9; m_ = (N[j] * w_[:, None]).sum(0); m_ /= np.linalg.norm(m_) + 1e-9; t_ = float(PC["lean"][i - BV]) * (1.0 if laid[i - BV] or PC["lean"][i - BV] < 1 else 0)
        if m_ @ nn[i] > .1: q_ = nn[i] * (1 - t_) + m_ * t_; nn[i] = q_ / (np.linalg.norm(q_) + 1e-9)
ht = (mid[:, 1] > head_y) & (np.linalg.norm(mid - hc, axis=1) < .24)
np.savez(out + "_raw.npz", v=low.astype(np.float32), f=tri, uv=(UV * 1000).astype(np.float32), n=nn.astype(np.float32), isl=inv, head=ht, piece=piece, soft=np.r_[np.zeros(BT, bool), PC["soft"]] if PC is not None else np.zeros(T, bool))
print("PREP tris %d (head %d, hands %d) corners %d pieces %d parted %d" % (T, ht.sum(), (np.abs(mid[:, 0] - mx) > hand_x).sum(), n, len(ids), moved))
