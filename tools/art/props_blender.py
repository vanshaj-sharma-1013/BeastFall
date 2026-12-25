"""Blender script: turns the CC0 Quaternius nature models into phone-weight props.
Leaves become fewer, larger cards; fronds are refitted as bent quads; bark is simplified. Writes
props.json (mesh arrays, read by make_props.gd), leaf_layers.png (texture array) and billboards.png.
Usage: blender -b --python build_props.py -- <nature glTF dir> <ultimate OBJ dir> <out dir>"""
import bpy, sys, json, math, os
import numpy as np
A = sys.argv[sys.argv.index("--") + 1:]; NAT, ULT, OUT = A[:3]; rng = np.random.default_rng(3)
LAYERS = ["Bark_NormalTree", "Bark_TwistedTree", "Bark_DeadTree", "Leaves_NormalTree", "Leaves_TwistedTree", "Leaf_Pine", "Leaves", "Flowers"]; PLAIN = 8
GREEN = ((0.05, 0.19, 0.03), (0.33, 0.62, 0.10)); DEEP = ((0.04, 0.17, 0.05), (0.24, 0.53, 0.13)); PINE = ((0.03, 0.13, 0.07), (0.13, 0.36, 0.16)); ONE = ((0.55, 0.55, 0.55), (1, 1, 1))
#  name: source, leaf colours, scale, near (bark tris, leaf cards), far (bark tris, leaf cards)
T = {}
for i in range(1, 6): T[f"tree_{i}"] = (f"CommonTree_{i}", GREEN, 1.25, (380, 330), (64, 84))
for i in (1, 2, 4): T[f"giant_{i}"] = (f"TwistedTree_{i}", DEEP, 1.0, (640, 480), (110, 130))
for i in (1, 2, 4, 5): T[f"pine_{i}"] = (f"Pine_{i}", PINE, 1.35, (150, -4), (36, -2))
for i in (1, 2, 5): T[f"dead_{i}"] = (f"DeadTree_{i}", ONE, 0.62, (760, 0), (170, 0))
T["bush"] = ("Bush_Common", GREEN, 1.15, (0, 150), (0, 40)); T["bush_flower"] = ("Bush_Common_Flowers", GREEN, 1.0, (0, 130), (0, 36))
T["fern"] = ("Fern_1", ONE, 1.15, (0, -6), None); T["plant"] = ("Plant_1_Big", ONE, 0.42, (0, -4), None)
T["flower_a"] = ("Flower_3_Group", ONE, 0.42, (36, -2), None); T["flower_b"] = ("Flower_4_Group", ONE, 0.42, (36, -2), None)
for i in (1, 2, 3): T[f"rock_{i}"] = (f"Rock_Medium_{i}", ONE, 1.0, (9999, 0), (74, 0))
for i in (1, 2, 3, 4): T[f"palm_{i}"] = (f"@PalmTree_{i}", ONE, 2.1, (620, 0), (170, 0))
for i in (1, 2, 3): T[f"cactus_{i}"] = (f"@Cactus_{i}", ONE, 1.7, (300, 0), (90, 0))
PAINT = {"Wood": (0.62, 0.47, 0.33), "Green": (0.50, 0.70, 0.22), "DarkGreen": (0.36, 0.58, 0.20), "Coconuts": (0.30, 0.18, 0.09), "LightOrange": (0.93, 0.55, 0.30)}

def tri_mesh(ob):
    m = ob.data; m.calc_loop_triangles(); n = len(m.loop_triangles); li = np.empty(n * 3, int); m.loop_triangles.foreach_get("loops", li); vi = np.empty(n * 3, int); m.loop_triangles.foreach_get("vertices", vi)
    mi = np.empty(n, int); m.loop_triangles.foreach_get("material_index", mi); co = np.empty(len(m.vertices) * 3); m.vertices.foreach_get("co", co); co = co.reshape(-1, 3); M = np.array(ob.matrix_world); co = co @ M[:3, :3].T + M[:3, 3]
    nr = np.empty(len(m.loops) * 3); m.corner_normals.foreach_get("vector", nr); nr = nr.reshape(-1, 3) @ M[:3, :3].T; uv = np.zeros((len(m.loops), 2)); 
    if m.uv_layers: b = np.empty(len(m.loops) * 2); m.uv_layers[0].data.foreach_get("uv", b); uv = b.reshape(-1, 2)
    y = lambda p: np.stack([p[:, 0], p[:, 2], -p[:, 1]], 1)  # Blender Z-up -> Godot Y-up
    return y(co)[vi].reshape(-1, 3, 3), y(nr)[li].reshape(-1, 3, 3), np.stack([uv[li][:, 0], 1 - uv[li][:, 1]], 1).reshape(-1, 3, 2), mi
def islands(P):
    key = np.unique(P.reshape(-1, 3).round(4), axis=0, return_inverse=True)[1].reshape(-1, 3); par = np.arange(key.max() + 1)
    def f(a):
        while par[a] != a: par[a] = par[par[a]]; a = par[a]
        return a
    for a, b, c in key: ra, rb, rc = f(a), f(b), f(c); par[rb] = ra; par[f(rc)] = f(ra)
    r = np.array([f(a) for a in key[:, 0]]); return [np.where(r == k)[0] for k in np.unique(r)]
def spread(C, k, w):
    """Picks k well-spread cards, preferring the outside of the crown."""
    k = min(k, len(C)); pick = [int(np.argmax(w))]; d = np.linalg.norm(C - C[pick[0]], axis=1)
    while len(pick) < k: i = int(np.argmax(d * w)); pick.append(i); d = np.minimum(d, np.linalg.norm(C - C[i], axis=1)); d[i] = -1
    return np.array(pick)
def simplify(objs, tris):
    bpy.ops.object.select_all(action="DESELECT"); c = [o.copy() for o in objs]
    for o in c: o.data = o.data.copy(); bpy.context.collection.objects.link(o); o.select_set(True)
    bpy.context.view_layer.objects.active = c[0]
    if len(c) > 1: bpy.ops.object.join()
    o = bpy.context.view_layer.objects.active; bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.remove_doubles(threshold=0.0005); bpy.ops.object.mode_set(mode="OBJECT")
    n = sum(len(p.vertices) - 2 for p in o.data.polygons)
    if tris < n: m = o.modifiers.new("d", "DECIMATE"); m.ratio = tris / n; bpy.ops.object.modifier_apply(modifier="d")
    r = tri_mesh(o); mats = [x.name.split(".")[0] for x in o.data.materials]; bpy.data.objects.remove(o); return r, mats
class Out:
    def __init__(s): s.p, s.n, s.u, s.l, s.c = [], [], [], [], []
    def add(s, P, N, U, layer, C): s.p.append(P.reshape(-1, 3)); s.n.append(N.reshape(-1, 3)); s.u.append(U.reshape(-1, 2)); s.l.append(np.full(len(s.u[-1]), layer, float)); s.c.append(C.reshape(-1, 3))
    def done(s, scale):
        P, N, U, L, C = [np.concatenate(x) for x in (s.p, s.n, s.u, s.l, s.c)]; P = P * scale; N /= np.linalg.norm(N, axis=1, keepdims=True) + 1e-9
        k = np.concatenate([P.round(3), N.round(2), U.round(3), L[:, None], C.round(2)], 1); _, first, inv = np.unique(k, axis=0, return_index=True, return_inverse=True); return dict(p=P[first], n=N[first], u=U[first], l=L[first], c=np.clip(C[first], 0, 1), i=inv.reshape(-1))
def build(spec, budget):
    src, tint, scale, _, _ = spec; nb, nl = budget; out = Out(); bark = []; leaf = []
    for o in OBJ:
        for i, m in enumerate(o.data.materials): (leaf if m.name.split(".")[0].startswith(("Leaves", "Flowers")) else bark).append((o, i, m.name.split(".")[0]))
    if bark and nb:
        objs = list({id(o): o for o, _, _ in bark}.values()); split = []
        for o in objs:  # keep only bark faces
            c = o.copy(); c.data = o.data.copy(); bpy.context.collection.objects.link(c); keep = {i for (oo, i, _) in bark if oo is o}; import bmesh; bm = bmesh.new(); bm.from_mesh(c.data); bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.material_index not in keep], context="FACES"); bm.to_mesh(c.data); bm.free()
            if len(c.data.polygons): split.append(c)
        (P, N, U, mi), mats = simplify(split, nb); [bpy.data.objects.remove(c) for c in split]; top = P[..., 1].max()
        for k in np.unique(mi):
            s = mi == k; nme = mats[k]; ao = np.clip(0.62 + 0.38 * P[s][..., 1] / max(1.0, top * 0.25), 0, 1)
            if nme in PAINT: C = np.array(PAINT[nme]) * np.ones(P[s].shape) * np.clip(0.75 + 0.25 * N[s][..., 1:2], .5, 1); out.add(P[s], N[s], U[s] * 0, PLAIN, C)
            elif src.startswith("Rock"): out.add(P[s], N[s], U[s], PLAIN, np.ones(P[s].shape) * np.clip(0.72 + 0.28 * P[s][..., 1:2] / 0.7, .6, 1))
            elif nme.startswith("Bark"): out.add(P[s], N[s], U[s], LAYERS.index(nme), ao[..., None] * np.ones(3))
            else: out.add(P[s], N[s], U[s], LAYERS.index(nme) if nme in LAYERS else 6, np.ones(P[s].shape) * 0.8)
    for o, i, nme in leaf:
        P, N, U, mi = tri_mesh(o); s = mi == i; P, N, U = P[s], N[s], U[s]; lay = {"Leaves_Pine": 5, "Leaves": 6, "Flowers": 7}.get(nme, None); lay = LAYERS.index(nme) if lay is None else lay; isl = islands(P)
        cen = np.array([P[k].reshape(-1, 3).mean(0) for k in isl]); lo, hi = P.reshape(-1, 3).min(0), P.reshape(-1, 3).max(0); mid, half = (lo + hi) / 2, (hi - lo) / 2 + 1e-6; q = (cen - mid) / half; r = np.linalg.norm(q, axis=1); lit = np.clip(0.30 + 0.45 * r + 0.32 * q[:, 1], 0, 1); a, b = np.array(tint[0]), np.array(tint[1])
        if nl > 0 and lay != 7 and all(len(k) == 2 for k in isl[:20]):
            sel = spread(cen, nl, 0.25 + r ** 1.5); grow = math.sqrt(len(isl) / len(sel)) * 0.86; grow = min(grow, 3.1)
            blob = cen[spread(cen, 7, np.ones(len(cen)))]
            for _ in range(8): own = np.argmin(((cen[:, None] - blob[None]) ** 2).sum(-1), 1); blob = np.array([cen[own == k].mean(0) if (own == k).any() else blob[k] for k in range(len(blob))])
            for k in sel:
                t = isl[k]; p = cen[k] + (P[t] - cen[k]) * grow; n = (p - blob[own[k]]) / (np.linalg.norm(p - blob[own[k]], axis=-1, keepdims=True) + 1e-6) * 0.75 + (p - mid) / half * 0.45 + np.array([0, 0.35, 0]); c = a + (b - a) * np.clip(lit[k] + 0.16 * (p[..., 1:2] - cen[k][1]) / (0.4 * grow), 0, 1) * rng.uniform(0.86, 1.1); out.add(p, n, U[t], lay, c)
        elif nl:
            seg = max(1, abs(nl) // 2) if lay != 7 else 1
            for k, t in enumerate(isl):
                p, u = P[t].reshape(-1, 3), U[t].reshape(-1, 2); u0, u1 = u.min(0), u.max(0); w = (u - u0) / (u1 - u0 + 1e-6); B = lambda w: np.stack([np.ones(len(w)), w[:, 0], w[:, 1], w[:, 0] * w[:, 1], w[:, 1] ** 2, w[:, 0] ** 2], 1); K = np.linalg.lstsq(B(w), p, rcond=1e-3)[0]
                if len(t) > 60: out.add(P[t][::2], N[t][::2], U[t][::2], lay, np.ones(P[t][::2].shape) * .8); continue
                g = np.array([[x, y] for y in np.linspace(0, 1, seg + 1) for x in (0.0, 1.0)]); pg = B(g) @ K; ug = u0 + g * (u1 - u0); f = np.array([[2 * s_, 2 * s_ + 1, 2 * s_ + 2, 2 * s_ + 1, 2 * s_ + 3, 2 * s_ + 2] for s_ in range(seg)]).reshape(-1, 3)
                if lay == 5: n = (pg - np.array([mid[0], pg[:, 1].min() - 0.8, mid[2]])); n /= np.linalg.norm(n, axis=1, keepdims=True); n = n * 0.8 + np.array([0, .45, 0]); rad = np.linalg.norm((pg - mid)[:, [0, 2]] / half[[0, 2]], axis=1); c = a + (b - a) * np.clip(0.15 + 0.8 * rad + 0.25 * q[k, 1], 0, 1)[:, None]
                else: n = np.cross(pg[1] - pg[0], pg[-2] - pg[0]); n = n / (np.linalg.norm(n) + 1e-9); n = np.tile(n if n[1] > 0 else -n, (len(pg), 1)) * 0.5 + np.array([0, 0.8, 0]); hgt = np.clip((pg[:, 1] - lo[1]) / (hi[1] - lo[1] + 1e-6), 0, 1); c = a + (b - a) * (0.35 + 0.65 * hgt)[:, None] if lay != 7 else np.ones((len(pg), 3))
                if lay == 6 and spec[1] is ONE: c = c * np.array([0.92, 1.0, 0.86])
                out.add(pg[f], n[f], ug[f], lay, np.asarray(c)[f])
    return out.done(scale)
def load(src):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if src[0] == "@": bpy.ops.wm.obj_import(filepath=f"{ULT}/{src[1:]}.obj")
    else: bpy.ops.import_scene.gltf(filepath=f"{NAT}/{src}.gltf")
    bpy.context.view_layer.update(); return [o for o in bpy.data.objects if o.type == "MESH"]
data = {"layers": LAYERS + ["plain"], "props": {}}
names = A[3].split(",") if len(A) > 3 and A[3] else list(T)
for name in names:
    spec = T[name]; OBJ = load(spec[0]); near = build(spec, spec[3]); far = build(spec, spec[4]) if spec[4] else None; e = {}
    for lod, m in (("near", near), ("far", far)):
        if m: e[lod] = {k: (np.round(v, 4).ravel().tolist() if k != "i" else v.astype(int).tolist()) for k, v in m.items()}
    P = near["p"]; e["size"] = [float(np.abs(P[:, [0, 2]]).max() * 2), float(P[:, 1].max())]; data["props"][name] = e; print("PROP %-12s near %5d tris  far %4d tris  size %.1f x %.1f m" % (name, len(near["i"]) // 3, len(far["i"]) // 3 if far else 0, *e["size"]), flush=True)
json.dump(data, open(OUT + f"/props_{A[4] if len(A) > 4 else 'all'}.json", "w"), separators=(",", ":"))
