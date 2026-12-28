"""Blender, two steps.
prep: body mesh -> game mesh (decimated, UV unwrapped) and texel position/normal maps for texels.py.
rig:  game mesh + texture -> humanoid skeleton, skin weights, GLB, and preview pictures."""
import bpy, sys, math, numpy as np
from mathutils import Vector, Matrix
a = sys.argv[sys.argv.index("--") + 1:]; mode, base = a[0], a[1]
B = lambda p, k=1.0: Vector((p[0], -p[2], p[1])) * k  # glTF (Y up, +Z front) -> Blender (Z up, -Y front)

def bake(ob, image, socket):
    mat = ob.data.materials[0]; nt = mat.node_tree
    for n in list(nt.nodes): nt.nodes.remove(n)
    geo = nt.nodes.new("ShaderNodeNewGeometry"); em = nt.nodes.new("ShaderNodeEmission"); out = nt.nodes.new("ShaderNodeOutputMaterial"); tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = image
    nt.links.new(geo.outputs[socket], em.inputs["Color"]); nt.links.new(em.outputs[0], out.inputs["Surface"]); nt.nodes.active = tex
    bpy.ops.object.bake(type="EMIT", margin=0, use_clear=True)
    px = np.empty(image.size[0] * image.size[1] * 4, np.float32); image.pixels.foreach_get(px); px = px.reshape(image.size[1], image.size[0], 4)[::-1, :, :3]
    return np.stack([px[..., 0], px[..., 2], -px[..., 1]], -1)  # back to glTF axes, top row first

def part_overlaps(me, size):
    """Unwrapping can lay two places of a curled part, such as a horn, over each other, and then one of them shows the
    other's colours. The faces on top become islands of their own. Returns how many faces moved."""
    n = len(me.polygons); layer = me.uv_layers.active.uv; UV = np.empty(n * 6, np.float32); layer.foreach_get("vector", UV); UV = UV.reshape(n, 3, 2)
    vert = np.empty(n * 3, np.int32); me.loops.foreach_get("vertex_index", vert); corner = [[(v, *p) for v, p in zip(*f)] for f in zip(vert.reshape(n, 3).tolist(), np.round(UV * 65536).astype(int).tolist())]
    sides, near = {}, [[] for _ in range(n)]
    for i, c in enumerate(corner):
        for k in range(3): sides.setdefault(tuple(sorted((c[k], c[k - 1]))), []).append(i)
    for faces in sides.values():
        for i in faces: near[i] += [j for j in faces if j != i]
    def texels(t):
        lo, hi = np.ceil(t.min(0)).astype(int), np.floor(t.max(0)).astype(int); (ax, ay), (bx, by), (cx, cy) = t; d = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
        if (hi < lo).any() or abs(d) < 1e-9: return set()
        x, y = np.meshgrid(np.arange(lo[0], hi[0] + 1), np.arange(lo[1], hi[1] + 1)); u = ((by - cy) * (x - cx) + (cx - bx) * (y - cy)) / d; v = ((cy - ay) * (x - cx) + (ax - cx) * (y - cy)) / d
        m = (u > 1e-6) & (v > 1e-6) & (u + v < 1 - 1e-6); return set((y[m] * 65536 + x[m]).tolist())
    spots = [texels(t) for t in UV.astype(np.float64) * size - 0.5]; left = set(range(n)); parts = moved = 0
    def grow(face, taken):
        """The island around a face, as far as its spots are still free."""
        group, queue = [], [face]
        while queue:
            i = queue.pop()
            if i in left and not spots[i] & taken: left.discard(i); taken |= spots[i]; group.append(i); queue += near[i]
        return group
    taken = set()
    for i in sorted(range(n), key=lambda i: -len(spots[i])): grow(i, taken)
    while left: group = grow(next(iter(left)), set()); parts += 1; moved += len(group); UV[group] += (2.0 * parts, 0.0)
    layer.foreach_set("vector", UV.ravel()); me.update(); return moved

if mode == "prep":
    tris, size = int(a[2]), int(a[3]); bpy.ops.wm.read_factory_settings(use_empty=True)
    d = np.load(base + "_body.npz"); V, F = d["v"], d["f"]
    me = bpy.data.meshes.new("Body"); me.from_pydata([B(v) for v in V.tolist()], [], F.tolist()); me.update(); ob = bpy.data.objects.new("Body", me); bpy.context.collection.objects.link(ob); bpy.context.view_layer.objects.active = ob; ob.select_set(True)
    m = ob.modifiers.new("d", "DECIMATE"); m.ratio = tris / len(F); bpy.ops.object.modifier_apply(modifier="d")
    bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.normals_make_consistent(inside=False)
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.0025, area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    bpy.ops.object.mode_set(mode="OBJECT"); moved = part_overlaps(ob.data, size); bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=0.002, shape_method="CONCAVE"); bpy.ops.object.mode_set(mode="OBJECT"); bpy.ops.object.shade_smooth()
    ob.data.materials.append(bpy.data.materials.new("Skin")); ob.data.materials[0].use_nodes = True
    sc = bpy.context.scene; sc.render.engine = "CYCLES"; sc.cycles.samples = 1; sc.cycles.device = "CPU"; sc.render.bake.use_selected_to_active = False
    pos = bake(ob, bpy.data.images.new("pos", size, size, float_buffer=True), "Position"); nrm = bake(ob, bpy.data.images.new("nrm", size, size, float_buffer=True), "Normal")
    np.save(base + "_tex_pos.npy", pos.astype(np.float32)); np.save(base + "_tex_nrm.npy", nrm.astype(np.float32))
    for n in list(ob.data.materials[0].node_tree.nodes): ob.data.materials[0].node_tree.nodes.remove(n)
    bpy.ops.wm.save_as_mainfile(filepath=base + "_game.blend"); print("PREP tris", len(ob.data.polygons), "verts", len(ob.data.vertices), "texels", int((np.linalg.norm(nrm, axis=-1) > 0.5).sum()), "overlapping faces parted", moved)
    sys.exit(0)

# --- rig -----------------------------------------------------------------------------------------
glb, K = a[2], 10.0
bpy.ops.wm.open_mainfile(filepath=base + "_game.blend"); ob = bpy.data.objects["Body"]; sc = bpy.context.scene
V = np.load(base + "_body.npz")["v"].astype(np.float64)
arm = (np.abs(V[:, 0]) > 0.40) & (V[:, 1] > 1.15) & (np.abs(V[:, 2]) < 0.25); ya = (np.percentile(V[arm, 1], 3) + np.percentile(V[arm, 1], 97)) / 2; za = (np.percentile(V[arm, 2], 3) + np.percentile(V[arm, 2], 97)) / 2
half = np.abs(V[(np.abs(V[:, 1] - ya) < 0.14) & (np.abs(V[:, 2] - za) < 0.2), 0]).max()  # arm tips only, never a tail
def two_legs(y):
    m = np.abs(V[:, 1] - y) < 0.012; x = np.sort(np.abs(V[m & (V[:, 2] > -0.15), 0])); return len(x) and x[: max(1, len(x) // 200)].mean() > 0.012
crotch = max([y for y in np.arange(0.35, 1.05, 0.01) if two_legs(y)] or [0.78]); crotch = min(max(crotch, 0.70), 0.88)
def leg(y, s):
    m = (np.abs(V[:, 1] - y) < 0.03) & (V[:, 0] * s > 0.02) & (np.abs(V[:, 0]) < 0.33) & (np.abs(V[:, 2]) < 0.22); lo, hi = V[m].min(0), V[m].max(0); return (lo + hi) / 2
def core(y, w=0.16):
    m = (np.abs(V[:, 1] - y) < 0.02) & (np.abs(V[:, 0]) < w) & (np.abs(V[:, 2]) < 0.25); return (V[m].min(0) + V[m].max(0)) / 2
ws = {y: np.ptp(V[(np.abs(V[:, 1] - y) < 0.01) & (np.abs(V[:, 0]) < 0.3)][:, 0]) for y in np.arange(ya + 0.08, 1.72, 0.01)}
neck = min(max(min(ws, key=ws.get), ya + 0.10), ya + 0.19); hipy = crotch + 0.10; J = {}
sp = np.linspace(hipy, neck, 5); z = [float(core(y)[2]) for y in sp]; z = [z[0], (z[0] + z[1] + z[2]) / 3, (z[1] + z[2] + z[3]) / 3, (z[2] + z[3] + z[4]) / 3, z[4]]
for n, y, zz in zip(["Hips", "Spine", "Chest", "UpperChest", "Neck"], [hipy, hipy + .10, hipy + .10 + (neck - hipy - .1) * .36, hipy + .10 + (neck - hipy - .1) * .70, neck], z): J[n] = (0, y, zz)
J["Head"] = (0, neck + 0.07, z[4] + 0.015); J["HeadTop"] = (0, 1.80, z[4] + 0.015)
for s, Sd in ((1, "Left"), (-1, "Right")):
    up, kn, an = leg(crotch - 0.04, s), leg(crotch * 0.585, s), leg(0.11, s)
    J[Sd + "UpperLeg"] = (up[0] * 0.92, hipy - 0.03, up[2]); J[Sd + "LowerLeg"] = (kn[0], crotch * 0.585, kn[2] + 0.01); J[Sd + "Foot"] = (an[0], 0.095, an[2] - 0.005)
    ft = V[(V[:, 1] < 0.06) & (V[:, 0] * s > 0) & (np.abs(V[:, 0]) < 0.4)]; zt = ft[:, 2].max(); J[Sd + "Toes"] = (an[0] + s * 0.01, 0.03, an[2] + (zt - an[2]) * 0.55); J[Sd + "ToeEnd"] = (an[0] + s * 0.015, 0.03, zt)
    J[Sd + "Shoulder"] = (s * 0.035, ya + 0.02, z[3] * .5 + za * .5); xs = 0.185
    J[Sd + "UpperArm"] = (s * xs, ya, za); J[Sd + "LowerArm"] = (s * (xs + (half - xs) * 0.43), ya, za); J[Sd + "Hand"] = (s * (xs + (half - xs) * 0.80), ya, za); J[Sd + "HandEnd"] = (s * half, ya, za)
print("LANDMARKS crotch %.2f arms %.2f neck %.2f half span %.2f" % (crotch, ya, neck, half))
ob.data.transform(Matrix.Scale(K, 4))  # heat weighting is reliable on a larger copy
arm_d = bpy.data.armatures.new("Armature"); ao = bpy.data.objects.new("Armature", arm_d); sc.collection.objects.link(ao); bpy.context.view_layer.objects.active = ao
bpy.ops.object.mode_set(mode="EDIT"); chain = [("Hips", None, "Spine"), ("Spine", "Hips", "Chest"), ("Chest", "Spine", "UpperChest"), ("UpperChest", "Chest", "Neck"), ("Neck", "UpperChest", "Head"), ("Head", "Neck", "HeadTop")]
for Sd in ("Left", "Right"): chain += [(Sd + "Shoulder", "UpperChest", Sd + "UpperArm"), (Sd + "UpperArm", Sd + "Shoulder", Sd + "LowerArm"), (Sd + "LowerArm", Sd + "UpperArm", Sd + "Hand"), (Sd + "Hand", Sd + "LowerArm", Sd + "HandEnd"), (Sd + "UpperLeg", "Hips", Sd + "LowerLeg"), (Sd + "LowerLeg", Sd + "UpperLeg", Sd + "Foot"), (Sd + "Foot", Sd + "LowerLeg", Sd + "Toes"), (Sd + "Toes", Sd + "Foot", Sd + "ToeEnd")]
for n, par, end in chain:
    b = arm_d.edit_bones.new(n); b.head = B(J[n], K); b.tail = B(J[end], K)
    if par: b.parent = arm_d.edit_bones[par]
bpy.ops.object.mode_set(mode="OBJECT"); ob.data.transform(Matrix.Scale(1 / K, 4)); bpy.context.view_layer.objects.active = ao; bpy.ops.object.mode_set(mode="EDIT")
for b in arm_d.edit_bones: b.head = b.head / K; b.tail = b.tail / K
bpy.ops.object.mode_set(mode="OBJECT")
def scale_all(k):
    ob.data.transform(Matrix.Scale(k, 4)); ob.data.update(); bpy.context.view_layer.objects.active = ao; bpy.ops.object.mode_set(mode="EDIT")
    for b in arm_d.edit_bones: b.head = b.head * k; b.tail = b.tail * k
    bpy.ops.object.mode_set(mode="OBJECT")
def unskinned():
    return sum(1 for v in ob.data.vertices if not v.groups)
def heat(k):
    """Blender's heat weighting, which sometimes only works at another size."""
    ob.vertex_groups.clear(); [ob.modifiers.remove(m) for m in list(ob.modifiers) if m.type == "ARMATURE"]; ob.parent = None
    scale_all(k); bpy.ops.object.select_all(action="DESELECT"); ob.select_set(True); ao.select_set(True); bpy.context.view_layer.objects.active = ao
    bpy.ops.object.parent_set(type="ARMATURE_AUTO"); scale_all(1 / k); return unskinned()
def bone_distances(P):
    out = []
    for b in arm_d.bones:
        h, t = np.array(b.head_local), np.array(b.tail_local); d = t - h; s = np.clip(((P - h) @ d) / max(d @ d, 1e-9), 0, 1); out.append(np.linalg.norm(P - (h + s[:, None] * d), axis=1))
    return np.stack(out, 1)
def distance_weights():
    """Backup: weights fall off with distance to each bone; no bone reaches across to the other side."""
    ob.vertex_groups.clear(); [ob.modifiers.remove(m) for m in list(ob.modifiers) if m.type == "ARMATURE"]
    P = np.array([v.co for v in ob.data.vertices]); D = bone_distances(P); names = [b.name for b in arm_d.bones]
    for i, n in enumerate(names):
        if n.startswith("Left"): D[P[:, 0] < -0.04, i] = 9
        if n.startswith("Right"): D[P[:, 0] > 0.04, i] = 9
    w = 1 / (D ** 4 + 1e-8); w[D > np.sort(D, 1)[:, [2]] + 1e-9] = 0; w /= w.sum(1, keepdims=True)
    groups = {n: ob.vertex_groups.new(name=n) for n in names}
    for vi in range(len(P)):
        for bi in np.nonzero(w[vi] > 0.01)[0]: groups[names[bi]].add([vi], float(w[vi, bi]), "REPLACE")
    mod = ob.modifiers.new("Armature", "ARMATURE"); mod.object = ao; ob.parent = ao
used = "heat"
for k in (10.0, 1.0, 30.0, 3.0):
    left = heat(k)
    if left <= len(ob.data.vertices) * 0.01: break
else:
    distance_weights(); used = "distance"
# Bits that never got a weight take their nearest bone's.
P = np.array([v.co for v in ob.data.vertices]); names = [b.name for b in arm_d.bones]; nearest = bone_distances(P).argmin(1)
for vi, v in enumerate(ob.data.vertices):
    if not v.groups: (ob.vertex_groups.get(names[nearest[vi]]) or ob.vertex_groups.new(name=names[nearest[vi]])).add([vi], 1.0, "REPLACE")
# A tail (anything sticking far out behind the back or beside the hips) simply follows the hips.
x, zf, y = P[:, 0], -P[:, 1], P[:, 2]; behind = (J["Hips"][2] - 0.20) - zf; side = np.abs(x) - 0.36
t = np.clip(np.maximum(behind, side) / 0.10, 0, 1) * ((y > 0.25) & (y < crotch + 0.35)); moved = 0
hips = ob.vertex_groups.get("Hips") or ob.vertex_groups.new(name="Hips")
for vi in np.nonzero(t > 0.01)[0]:
    v = ob.data.vertices[vi]
    for g in v.groups: g.weight *= 1 - t[vi]
    hips.add([int(vi)], float(t[vi]), "ADD"); moved += 1
un = unskinned(); print("RIG tris", len(ob.data.polygons), "verts", len(ob.data.vertices), "without weights", un, "method", used, "tail/cloth vertices on hips", moved)
bpy.context.view_layer.objects.active = ob; bpy.ops.object.mode_set(mode="WEIGHT_PAINT"); bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False); bpy.ops.object.mode_set(mode="OBJECT")
img = bpy.data.images.load(base + "_albedo.png"); img.colorspace_settings.name = "sRGB"; mat = ob.data.materials[0]; nt = mat.node_tree
for n in list(nt.nodes): nt.nodes.remove(n)
bs = nt.nodes.new("ShaderNodeBsdfPrincipled"); out = nt.nodes.new("ShaderNodeOutputMaterial"); tex = nt.nodes.new("ShaderNodeTexImage"); tex.image = img; nt.nodes.active = tex
bs.inputs["Roughness"].default_value = 0.85; bs.inputs["Specular IOR Level"].default_value = 0.25
nt.links.new(tex.outputs["Color"], bs.inputs["Base Color"]); nt.links.new(bs.outputs[0], out.inputs["Surface"]); mat.name = "Skin"
if len(a) > 3 and a[3] == "cut_tail":
    # Removes only the tail: the largest connected piece sticking out behind or beside the hips.
    import bmesh
    P = np.array([v.co for v in ob.data.vertices]); x, zf, y = P[:, 0], -P[:, 1], P[:, 2]
    cand = (np.maximum((J["Hips"][2] - 0.20) - zf, np.abs(x) - 0.36) > 0.0) & (y > 0.1) & (y < crotch + 0.45)
    bm = bmesh.new(); bm.from_mesh(ob.data); bm.verts.ensure_lookup_table(); seen = set(); tail = []
    for v in bm.verts:
        if not cand[v.index] or v.index in seen: continue
        comp, stack = [], [v]; seen.add(v.index)
        while stack:
            u = stack.pop(); comp.append(u)
            for e in u.link_edges:
                o = e.other_vert(u)
                if cand[o.index] and o.index not in seen: seen.add(o.index); stack.append(o)
        if len(comp) > len(tail): tail = comp
    ids = {v.index for v in tail}; uv = bm.loops.layers.uv.active
    faces = [f for f in bm.faces if any(v.index in ids for v in f.verts)]
    bmesh.ops.delete(bm, geom=faces, context="FACES")
    edges = [e for e in bm.edges if e.is_boundary]; rim = {v for e in edges for v in e.verts}
    patch_uv = next(l[uv].uv.copy() for v in rim for l in v.link_loops)
    filled = bmesh.ops.holes_fill(bm, edges=edges, sides=0)["faces"]
    for f in filled:
        for l in f.loops: l[uv].uv = patch_uv
    bm.to_mesh(ob.data); bm.free(); ob.data.update()
    print("TAIL removed %d tail vertices, %d faces; patched %d openings; now %d tris" % (len(ids), len(faces), len(filled), sum(len(p.vertices) - 2 for p in ob.data.polygons)))
bpy.ops.export_scene.gltf(filepath=glb, export_format="GLB", export_animations=False, export_yup=True, export_skins=True, export_image_format="AUTO", export_vertex_color="NONE")
sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sh.light = "FLAT"; sh.color_type = "TEXTURE"; sc.view_settings.view_transform = "Standard"
sc.render.resolution_x, sc.render.resolution_y = 420, 540; sc.render.film_transparent = False; w = bpy.data.worlds.new("w"); sc.world = w; w.color = (0.006, 0.006, 0.007)
ao.hide_render = True; cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.type = "ORTHO"; cam.data.ortho_scale = 2.0; sc.collection.objects.link(cam); sc.camera = cam
def pose(on):
    for n, ax, deg in (("LeftUpperArm", (0, 1, 0), 62), ("RightUpperArm", (0, 1, 0), -62), ("LeftUpperLeg", (1, 0, 0), -48), ("LeftLowerLeg", (1, 0, 0), 62), ("RightUpperLeg", (1, 0, 0), 22), ("RightLowerArm", (1, 0, 0), -60), ("LeftLowerArm", (1, 0, 0), -70), ("Spine", (1, 0, 0), 8)):
        pb = ao.pose.bones[n]; R = Matrix.Rotation(math.radians(deg if on else 0), 4, Vector(ax)); h = pb.bone.matrix_local; pb.matrix_basis = h.inverted() @ (Matrix.Translation(h.translation) @ R @ Matrix.Translation(-h.translation)) @ h
for i, (yaw, on) in enumerate(((0, 0), (90, 0), (180, 0), (35, 0), (35, 1))):
    pose(on); r = math.radians(yaw); cam.location = (math.sin(r) * 5, -math.cos(r) * 5, 0.93); cam.rotation_euler = (math.pi / 2, 0, r); sc.render.filepath = f"{base}_view_{i}.png"; bpy.ops.render.render(write_still=True)
