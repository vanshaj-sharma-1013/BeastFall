"""Blender: builds one wild animal from a CC0 Mesh2Motion body and its recipe in animals.json.
The skeleton is never changed, so the animations stay correct: proportions are changed by moving
vertices, and colours are painted per texel from where each texel sits on the body.
Usage: blender -b --python animals_blender.py -- <animals.json> <species> <decoded bases dir> <python libs> <out dir>"""
import bpy, bmesh, sys, json, math, os, zlib
import numpy as np
from mathutils import Vector, Matrix

A = sys.argv[sys.argv.index("--") + 1:]
CFG_PATH, SID, BASES, LIBS, OUT = A[:5]
sys.path.insert(0, LIBS)
from scipy import ndimage as nd
from scipy.spatial import cKDTree
from PIL import Image

CFG = json.load(open(CFG_PATH)); SP = CFG["species"][SID]; BASE = CFG["bases"][SP["base"]]; PAINT = SP["paint"]; SHAPE = SP.get("shape", {})
TEX = 1024
RNG = np.random.default_rng(zlib.crc32(SID.encode()))
hexc = lambda h: np.array([int(h[i:i + 2], 16) / 255.0 for i in (1, 3, 5)])
ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(np.clip((x - a) / (b - a), 0, 1))

# --- Load the base body ---------------------------------------------------------------------------
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=os.path.join(BASES, BASE["model"]))
arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
body = max((o for o in bpy.data.objects if o.type == "MESH"), key=lambda o: len(o.data.vertices))  # some files carry a stray extra mesh
for o in list(bpy.data.objects):
    if o.type == "MESH" and o != body:
        bpy.data.objects.remove(o)
names = [b.name for b in arm.data.bones]; AM = arm.matrix_world

def weights():
    W = np.zeros((len(body.data.vertices), len(names)))
    gi = {g.index: names.index(g.name) for g in body.vertex_groups if g.name in names}
    for v in body.data.vertices:
        for g in v.groups:
            if g.group in gi: W[v.index, gi[g.group]] = g.weight
    return W

def group(*pats):
    return np.array([any(p in n for p in pats) for n in names])

def bone_pt(name, tail=False):
    b = arm.data.bones.get(name)
    return None if b is None else np.array(AM @ (b.tail_local if tail else b.head_local))

def world_verts():
    M = body.matrix_world; co = np.empty(len(body.data.vertices) * 3); body.data.vertices.foreach_get("co", co); co = co.reshape(-1, 3)
    return co @ np.array(M.to_3x3()).T + np.array(M.translation)

def set_world_verts(V):
    Mi = body.matrix_world.inverted(); co = V @ np.array(Mi.to_3x3()).T + np.array(Mi.translation)
    body.data.vertices.foreach_set("co", co.ravel()); body.data.update()

# Lizards: the dragon body without its wings and horns.
W = weights()
if BASE.get("remove"):
    cut = W[:, group(*BASE["remove"])].sum(1) > 0.5
    bm = bmesh.new(); bm.from_mesh(body.data); bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.verts[i] for i in np.nonzero(cut)[0]], context="VERTS")
    bmesh.ops.holes_fill(bm, edges=[e for e in bm.edges if e.is_boundary], sides=0)  # close where the wings were
    bm.to_mesh(body.data); bm.free(); body.data.update()
    W = weights()

HEAD, MUZZLE, EARS, TAIL = group("head", "nose", "mouth", "ear"), group("nose", "mouth"), group("ear"), group("tail")
LEGS = group("leg", "ankle", "foot", "toe", "Leg", "Foot", "Toes", "humerus", "scapula", "collar", "Ankle")
WINGS = group("wing")
BODY = ~(HEAD | TAIL | LEGS | WINGS) & ~group("root")
gw = lambda m: np.clip(W[:, m].sum(1), 0, 1)
V = world_verts()
hips, head_p = bone_pt("hips"), bone_pt("head")
nose = bone_pt("nose") if bone_pt("nose") is not None else (bone_pt("mouth_upper_tip") if bone_pt("mouth_upper_tip") is not None else bone_pt("head", True))
up = np.array([0.0, 0.0, 1.0]); fwd = head_p - hips; fwd[2] = 0; fwd /= np.linalg.norm(fwd); right = np.cross(fwd, up)
head_dir = (nose - head_p) / np.linalg.norm(nose - head_p)
# The real head size and snout tip come from the mesh: some rigs put the nose bone close to the head bone.
_in_head = gw(HEAD) > 0.5
snout_tip = V[_in_head][np.argmax((V[_in_head] - head_p) @ head_dir)] if _in_head.any() else nose
head_len = max(np.linalg.norm(snout_tip - head_p), np.linalg.norm(nose - head_p))
tail_bones = [n for n in names if n.startswith("tail_")]

def closest_on(P, a, b):
    d = b - a; t = np.clip(((P - a) @ d) / max(d @ d, 1e-12), 0, 1); return a + t[:, None] * d

def thicken(P, w, segments, factor):
    """Pushes points away from the nearest of `segments` (bone lines)."""
    if factor == 1.0 or not segments: return P
    C = np.stack([closest_on(P, a, b) for a, b in segments]); d = np.linalg.norm(P[None] - C, axis=2); near = C[d.argmin(0), np.arange(len(P))]
    return P + (factor - 1) * w[:, None] * (P - near)

# --- Shape ----------------------------------------------------------------------------------------
segs = lambda mask: [(bone_pt(n), bone_pt(n, True)) for n, m in zip(names, mask) if m]
V = thicken(V, gw(BODY), [(hips, head_p)], SHAPE.get("bulk", 1.0))
V = thicken(V, gw(LEGS), segs(LEGS), SHAPE.get("legs", 1.0))
V = thicken(V, gw(TAIL), segs(TAIL), SHAPE.get("tail_bulk", 1.0))
if tail_bones:
    V = V + (SHAPE.get("tail", 1.0) - 1) * gw(TAIL)[:, None] * (V - bone_pt(tail_bones[0]))
V = V + (SHAPE.get("head", 1.0) - 1) * gw(HEAD)[:, None] * (V - head_p)
V = V + (SHAPE.get("snout", 1.0) - 1) * gw(MUZZLE)[:, None] * (((V - head_p) @ head_dir)[:, None] * head_dir)
V = V + (SHAPE.get("head_wide", 1.0) - 1) * gw(HEAD)[:, None] * (((V - head_p) @ right)[:, None] * right)
for side in ("l", "r", "L", "R"):
    anchor = bone_pt("ear_1_" + side)
    if anchor is not None:
        w = np.clip(W[:, [i for i, n in enumerate(names) if n.startswith("ear") and n.endswith("_" + side)]].sum(1), 0, 1)
        V = V + (SHAPE.get("ears", 1.0) - 1) * w[:, None] * (V - anchor)
set_world_verts(V)
W = weights()

# --- Horns and tusks: separate meshes that follow the head bone -----------------------------------
def tube(points, radii, sides=8):
    verts, faces = [], []
    for i, (p, rad) in enumerate(zip(points, radii)):
        d = points[min(i + 1, len(points) - 1)] - points[max(i - 1, 0)]; d /= np.linalg.norm(d) + 1e-9
        a = np.cross(d, up if abs(d @ up) < 0.9 else fwd); a /= np.linalg.norm(a); b = np.cross(d, a)
        for k in range(sides):
            t = 2 * math.pi * k / sides; verts.append(p + rad * (math.cos(t) * a + math.sin(t) * b))
    for i in range(len(points) - 1):
        for k in range(sides):
            faces.append((i * sides + k, i * sides + (k + 1) % sides, (i + 1) * sides + (k + 1) % sides, (i + 1) * sides + k))
    faces.append(tuple(range(sides))[::-1]); return verts, faces

def add_horns(kind, color):
    # Measured on the reshaped head, and seated on its skin.
    Vh = world_verts(); inside = np.clip(weights()[:, HEAD].sum(1), 0, 1) > 0.5; Hv = Vh[inside]
    tip = Hv[np.argmax((Hv - head_p) @ head_dir)]; hs = np.linalg.norm(tip - head_p); parts = []
    def skin_top(point, reach):
        near = Hv[np.linalg.norm((Hv - point)[:, :2], axis=1) < reach]
        return np.array([point[0], point[1], near[:, 2].max()]) if len(near) else point
    if kind == "ram":
        for s in (-1, 1):
            pts = []
            top = skin_top(head_p + head_dir * 0.12 * hs + right * s * 0.1 * hs, 0.1 * hs) - up * 0.04 * hs
            for t in np.linspace(0, 1, 26):
                th = t * 1.7 * math.pi; rho = 0.58 * hs * (1 - 0.35 * t)
                c = top - up * 0.58 * hs
                pts.append(c + up * rho * math.cos(th) - fwd * rho * math.sin(th) + right * s * (0.12 * hs + 0.22 * hs * t))
            parts.append(tube(np.array(pts), np.linspace(0.21 * hs, 0.04 * hs, 26)))
    elif kind == "rhino":
        for at, length, rad in ((0.95, 0.5, 0.11), (0.8, 0.24, 0.08)):
            base = skin_top(head_p + (tip - head_p) * at, 0.08 * hs) - up * 0.03 * hs; length *= hs; rad *= hs
            pts = [base + up * length * t - fwd * 0.18 * length * t * t for t in np.linspace(0, 1, 10)]
            parts.append(tube(np.array(pts), np.linspace(rad, 0.008 * hs, 10)))
    elif kind == "tusks":
        for s in (-1, 1):
            base = tip - head_dir * 0.16 * hs + right * s * 0.09 * hs
            pts = [base + up * 0.16 * hs * t + right * s * 0.06 * hs * t + fwd * 0.05 * hs * t for t in np.linspace(0, 1, 9)]
            parts.append(tube(np.array(pts), np.linspace(0.035 * hs, 0.006 * hs, 9)))
    verts, faces = [], []
    for v, f in parts:
        n = len(verts); verts += [tuple(x) for x in v]; faces += [tuple(i + n for i in q) for q in f]
    mat = bpy.data.materials.new("Horn"); mat.use_nodes = True; bs = mat.node_tree.nodes["Principled BSDF"]
    bs.inputs["Base Color"].default_value = (*[c ** 2.2 for c in hexc(color)], 1.0); bs.inputs["Roughness"].default_value = 0.55
    body.data.materials.append(mat); slot = len(body.data.materials) - 1
    Mi = body.matrix_world.inverted(); bm = bmesh.new(); bm.from_mesh(body.data); deform = bm.verts.layers.deform.verify()
    head_group = (body.vertex_groups.get("head") or body.vertex_groups.new(name="head")).index; new = []
    for v in verts:
        nv = bm.verts.new(Mi @ Vector(v)); nv[deform][head_group] = 1.0; new.append(nv)
    for f in faces:
        face = bm.faces.new([new[i] for i in f]); face.material_index = slot; face.smooth = True
    bm.to_mesh(body.data); bm.free(); body.data.update()
if SP.get("horns"):
    add_horns(SP["horns"], SP.get("horn_color", "#d8cfbd"))
    W = weights()

# --- Bake where every texel sits on the body ------------------------------------------------------
orig = next((n.image for n in body.data.materials[0].node_tree.nodes if n.type == "TEX_IMAGE" and n.image), None)
old_uv = body.data.uv_layers[0].name if body.data.uv_layers else None
paint_uv = body.data.uv_layers.new(name="Paint"); body.data.uv_layers.active = paint_uv; paint_uv.active_render = True
for o in bpy.data.objects: o.select_set(o == body)
bpy.context.view_layer.objects.active = body; bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.006, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
bpy.ops.object.mode_set(mode="OBJECT")
region1 = body.data.color_attributes.new("R1", "FLOAT_COLOR", "POINT"); region2 = body.data.color_attributes.new("R2", "FLOAT_COLOR", "POINT")
r1 = np.stack([gw(HEAD), gw(LEGS), gw(TAIL), np.ones(len(W))], 1); r2 = np.stack([gw(MUZZLE), gw(EARS), gw(WINGS), np.ones(len(W))], 1)
region1.data.foreach_set("color", r1.astype(np.float32).ravel()); region2.data.foreach_set("color", r2.astype(np.float32).ravel())
bake_mat = bpy.data.materials.new("Bake"); bake_mat.use_nodes = True; body.data.materials[0] = bake_mat
for i in range(1, len(body.data.materials)): body.data.materials[i] = bake_mat
sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 1; sc.cycles.device = "CPU"
for o in bpy.data.objects: o.select_set(o == body)
bpy.context.view_layer.objects.active = body

def bake(make_source):
    nt = bake_mat.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    img = bpy.data.images.new("bake", TEX, TEX, float_buffer=True); tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img
    em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial"); nt.links.new(make_source(nt), em.inputs["Color"]); nt.links.new(em.outputs[0], out.inputs["Surface"]); nt.nodes.active = tex
    bpy.ops.object.bake(type="EMIT", margin=0, use_clear=True)
    px = np.empty(TEX * TEX * 4, np.float32); img.pixels.foreach_get(px); return px.reshape(TEX, TEX, 4)[::-1, :, :3].copy()

def attr(name):
    def make(nt):
        a = nt.nodes.new("ShaderNodeAttribute"); a.attribute_name = name; return a.outputs["Color"]
    return make
POS = bake(lambda nt: nt.nodes.new("ShaderNodeNewGeometry").outputs["Position"])
NRM = bake(lambda nt: nt.nodes.new("ShaderNodeNewGeometry").outputs["Normal"])
R1 = bake(attr("R1")); R2 = bake(attr("R2"))
OLD = None
if orig is not None and old_uv is not None:
    def old_texture(nt):
        uvn = nt.nodes.new("ShaderNodeUVMap"); uvn.uv_map = old_uv; t = nt.nodes.new("ShaderNodeTexImage"); t.image = orig; nt.links.new(uvn.outputs[0], t.inputs[0]); return t.outputs["Color"]
    OLD = bake(old_texture)
mask = np.linalg.norm(NRM, axis=2) > 0.5
P, N = POS[mask].astype(np.float64), NRM[mask].astype(np.float64); N /= np.linalg.norm(N, axis=1, keepdims=True)
wH, wL, wT = R1[mask].T; wM, wE, wW = R2[mask].T
wB = np.clip(1 - wH - wL - wT - wW, 0, 1)
n = len(P)

# --- Paint ----------------------------------------------------------------------------------------
Vb = world_verts(); length = np.ptp(Vb @ fwd); Q = (P - hips) / length
along = Q @ fwd; nz = N @ up; flank = 1 - np.abs(nz)
zb = P[:, 2]; zmin, zmax = Vb[:, 2].min(), Vb[:, 2].max(); hn = (zb - zmin) / (zmax - zmin)
bodyz = Vb[gw(BODY) > 0.5][:, 2] if (gw(BODY) > 0.5).any() else Vb[:, 2]; hb = (zb - bodyz.min()) / max(np.ptp(bodyz), 1e-6)
tail_t = np.zeros(n)
if tail_bones:
    t0, t1 = bone_pt(tail_bones[0]), bone_pt(tail_bones[-1], True); tail_t = np.clip(((P - t0) @ (t1 - t0)) / ((t1 - t0) @ (t1 - t0)), 0, 1)
hv = P - head_p; hax = (hv @ head_dir) / head_len; hz = (hv @ up) / head_len; hside = np.abs(hv @ right) / head_len

def vnoise(X):
    i = np.floor(X).astype(np.int64); f = X - i; u = f * f * (3 - 2 * f); out = 0.0
    for dx in (0, 1):
        for dy in (0, 1):
            for dz in (0, 1):
                h = ((i[:, 0] + dx) * 73856093) ^ ((i[:, 1] + dy) * 19349663) ^ ((i[:, 2] + dz) * 83492791)
                h = (h ^ (h >> 13)) * 1274126177; h = ((h ^ (h >> 16)) & 0xFFFF) / 65535.0 * 2 - 1
                w = (u[:, 0] if dx else 1 - u[:, 0]) * (u[:, 1] if dy else 1 - u[:, 1]) * (u[:, 2] if dz else 1 - u[:, 2]); out = out + h * w
    return out

def fbm(X, octaves=4):
    return sum(vnoise(X * 2 ** k + 13.7 * k) * 0.5 ** k for k in range(octaves)) / 1.875

C = np.tile(hexc(PAINT["base"]), (n, 1))
def mix(col, w):
    global C
    C = C + (hexc(col) - C) * np.clip(w, 0, 1)[:, None]
belly = ss(-0.05, -0.6, nz) * np.clip(wB + 0.6 * wH * (1 - wM), 0, 1)
if "back" in PAINT: mix(PAINT["back"], ss(0.15, 0.75, nz) * np.clip(wB + 0.5 * wT + wW, 0, 1) * (1 - wL))
if "belly" in PAINT: mix(PAINT["belly"], belly)
if "legs" in PAINT: mix(PAINT["legs"], wL * (0.55 + 0.45 * ss(0.45, 0.08, hn)))
if "head" in PAINT: mix(PAINT["head"], wH * (1 - wM) * (1 - wE))
if "tail" in PAINT: mix(PAINT["tail"], wT)
spot_pts = P[RNG.choice(n, size=min(n, 4000), replace=False)]
for pat in PAINT.get("patterns", []):
    kind = pat["type"]
    if kind == "stripes":
        warp = 0.05 * fbm(Q * 7); s_body = np.sin(2 * math.pi * (along + warp) * pat["count"]); s_leg = np.sin(2 * math.pi * (hn * pat["count"] * 0.5 + warp * 6))
        thr = 0.45 + 0.4 * ss(0.4, -0.2, nz)
        m = (wB + wT) * ss(thr, thr + 0.12, s_body) + wL * ss(0.55, 0.7, s_leg) * ss(0.5, 0.2, hn) + wH * (1 - wM) * ss(thr + 0.15, thr + 0.3, s_body) * 0.9
        mix(pat["color"], m * (1 - 0.92 * belly))
    elif kind in ("spots", "rosettes"):
        d, _ = cKDTree(spot_pts[:int(pat["scale"] ** 2 * 1.6)]).query(P, workers=4); r = pat["size"] / pat["scale"] * length; d = d / r
        m = ss(1.0, 0.8, d) if kind == "spots" else ss(0.6, 0.72, d) * ss(1.0, 0.88, d) * ss(-0.35, 0.05, vnoise(Q * 45))
        mix(pat["color"], m * (1 - 0.85 * belly) * (1 - wM))
    elif kind == "blotches":
        a1, a2 = fbm(Q * pat["scale"]), fbm(Q * pat["scale"] + 31.0); cols = pat["colors"]
        mix(cols[1], np.ones(n)); mix(cols[0], ss(-0.08, 0.02, -a1)); mix(cols[2], ss(0.18, 0.28, a2) * (1 - wM))
    elif kind == "rings":
        band = (np.floor(tail_t * pat["count"] * 2) % 2); mix(pat["colors"][1], wT * (1 - band)); mix(pat["colors"][0], wT * band)
    elif kind == "mask":
        m = wH * (1 - wE) * (1 - wM * 0.7) * ss(-0.1, 0.1, hax) * ss(0.75, 0.55, hax) * ss(-0.12, 0.05, hz) * ss(0.42, 0.28, hz)
        mix(pat["color"], m)
    elif kind == "side_band":
        mix(pat["color"], wB * ss(0.35, 0.45, hb) * ss(0.66, 0.56, hb) * ss(0.3, 0.6, flank))
    elif kind == "saddle":
        mix(pat["color"], wB * ss(0.1, 0.5, nz) * ss(0.25, -0.05, along))
    elif kind == "nose":
        mix(pat["color"], wM * ss(0.75, 0.95, hax) * ss(-0.05, 0.2, hz))
    elif kind == "speckle":
        mix(pat["color"], ss(1 - pat["amount"], 1 - pat["amount"] + 0.08, vnoise(Q * pat["scale"]) * 0.5 + 0.5) * (1 - wM))
    elif kind == "bars":
        mix(pat["color"], belly * ss(0.55, 0.75, np.sin(2 * math.pi * hn * pat["count"] + 2 * fbm(Q * 9))))
    elif kind == "face_disk":
        front = N @ head_dir; disk = wH * (1 - wM) * ss(0.15, 0.4, front); mix(pat["color"], disk); mix(pat["rim"], wH * ss(0.0, 0.12, front) * ss(0.3, 0.16, front))
    elif kind == "moustache":
        mix(pat["color"], wH * (1 - wM) * ss(0.1, 0.35, N @ head_dir) * ss(0.05, -0.2, hz) * ss(0.12, 0.25, hside))
    elif kind == "veins":
        mix(pat["color"], (1 - belly) * ss(0.05, 0.0, np.abs(fbm(Q * pat["scale"]))) * (1 - wM))
    elif kind == "bands":
        mix(pat["color"], (wB + wT + wL * 0.6) * ss(0.25, 0.45, np.sin(2 * math.pi * (along * pat["count"] + 0.6 * fbm(Q * 5)))))
    elif kind == "mottle":
        mix(pat["color"], ss(0.0, 0.35, fbm(Q * pat["scale"])) * 0.8 * (1 - belly))
if "muzzle" in PAINT: mix(PAINT["muzzle"], wM * (1 - wE) * ss(0.0, 0.2, hax))
if "ear_tip" in PAINT:
    ears = [bone_pt(f"ear_1_{s}") for s in ("l", "r") if bone_pt(f"ear_1_{s}") is not None]
    if ears:
        de = np.min([np.linalg.norm(P - e, axis=1) for e in ears], 0); mix(PAINT["ear_tip"], wE * ss(0.5, 0.85, de / (0.45 * head_len * SHAPE.get("ears", 1.0))))
if "tail_tip" in PAINT: mix(PAINT["tail_tip"], wT * ss(0.72, 0.9, tail_t))
# Keep the original fur and feather strokes, without the original colours.
if OLD is not None:
    lum = OLD.mean(2); filled = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True); lum = lum[filled[0], filled[1]]
    detail = np.clip(lum / (nd.gaussian_filter(lum, 6) + 1e-3), 0.6, 1.4)
    C = C * (1 + (detail[mask] - 1) * 0.8 * PAINT.get("detail", 1.0))[:, None]
C = C * (1 + 0.07 * fbm(Q * 40, 3))[:, None]
img = np.zeros((TEX, TEX, 3)); img[mask] = np.clip(C, 0, 1)
ix = nd.distance_transform_edt(~mask, return_distances=False, return_indices=True); img = img[ix[0], ix[1]]
albedo_path = os.path.join(OUT, f"{SID}_albedo.png"); Image.fromarray((img * 255 + 0.5).astype(np.uint8)).save(albedo_path, optimize=True)

skin = bpy.data.materials.new(SID); skin.use_nodes = True; nt = skin.node_tree; bs = nt.nodes["Principled BSDF"]
tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = bpy.data.images.load(albedo_path); nt.links.new(tex.outputs["Color"], bs.inputs["Base Color"])
bs.inputs["Roughness"].default_value = 0.9; bs.inputs["Specular IOR Level"].default_value = 0.2
for i in range(len(body.data.materials)): body.data.materials[i] = skin
body.data.color_attributes.remove(body.data.color_attributes["R1"]); body.data.color_attributes.remove(body.data.color_attributes["R2"])
if old_uv is not None: body.data.uv_layers.remove(body.data.uv_layers[old_uv])

# --- Size: feet on the ground, nose-to-tail length (or wingspan) as asked ------------------------
span = np.ptp(Vb @ (right if SP["base"] == "bird" else fwd)); k = SP["length_m"] / span
arm.scale = arm.scale * k; bpy.context.view_layer.update()
Vs = world_verts(); arm.location.z -= Vs[:, 2].min(); arm.location.x -= (Vs[:, 0].min() + Vs[:, 0].max()) / 2; arm.location.y -= (Vs[:, 1].min() + Vs[:, 1].max()) / 2

# --- Animations ----------------------------------------------------------------------------------
ad = arm.animation_data or arm.animation_data_create(); ad.action = None
for track in list(ad.nla_tracks): ad.nla_tracks.remove(track)
for name, src in BASE["anims"].items():
    before_obj, before_act = set(bpy.data.objects), set(bpy.data.actions)
    bpy.ops.import_scene.gltf(filepath=os.path.join(BASES, src + ".glb"))
    new_acts = [a for a in bpy.data.actions if a not in before_act]
    for o in [o for o in bpy.data.objects if o not in before_obj]: bpy.data.objects.remove(o)
    act = new_acts[0]; act.name = name; act.use_fake_user = True
    track = ad.nla_tracks.new(); track.name = name; strip = track.strips.new(name, 1, act)
    if hasattr(strip, "action_slot") and strip.action_slot is None and len(getattr(act, "slots", [])):
        strip.action_slot = act.slots[0]
for o in bpy.data.objects: o.select_set(o in (arm, body))
glb = os.path.join(OUT, f"{SID}.glb")
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", use_selection=True, export_animations=True, export_animation_mode="NLA_TRACKS",
	export_skins=True, export_yup=True, export_force_sampling=True, export_image_format="AUTO", export_vertex_color="NONE")
print("ANIMAL %s tris %d horns %s length %.2f m texels %d -> %s" % (SID, sum(len(p.vertices) - 2 for p in body.data.polygons), SP.get("horns", "-"), SP["length_m"], n, glb))

# --- Preview -------------------------------------------------------------------------------------
sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "STUDIO"; sh.color_type = "TEXTURE"; sc.view_settings.view_transform = "Standard"
sc.render.resolution_x, sc.render.resolution_y = 400, 300; w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.55, 0.65, 0.75)
for o in bpy.data.objects:
    if o.type == "MESH": o.hide_render = False
Vs = world_verts(); mid = (Vs.min(0) + Vs.max(0)) / 2; size = np.linalg.norm(np.ptp(Vs, 0))
cam = bpy.data.objects.new("cam", bpy.data.cameras.new("cam")); cam.data.type = "ORTHO"; cam.data.ortho_scale = size * 0.95; sc.collection.objects.link(cam); sc.camera = cam
side = (np.array(right) * 0.85 - np.array(fwd) * 0.15 + np.array([0, 0, 0.32])) if SP["base"] != "bird" else (np.array(fwd) * 0.7 + np.array([0, 0, 0.7])); side /= np.linalg.norm(side)
cam.location = Vector(mid + side * size * 3); cam.rotation_euler = Vector(-side).to_track_quat("-Z", "Y").to_euler()
sc.render.filepath = os.path.join(OUT, f"{SID}_preview.png"); bpy.ops.render.render(write_still=True)
