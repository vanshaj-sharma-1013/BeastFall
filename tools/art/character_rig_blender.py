# Blender: solid mesh -> phone-weight mesh + humanoid skeleton (fitted from body slices) + skin weights -> GLB, plus preview renders.
import bpy, sys, numpy as np, math
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; src, out, png, TRIS = a[0], a[1], a[2], int(a[3]); col = [float(x) for x in a[4].split(",")]; K = float(a[5]) if len(a) > 5 else 1.0  # heat weighting sometimes only works on a larger copy
bpy.ops.wm.read_factory_settings(use_empty=True)
d = np.load(src); V = d["v"]; F = d["f"]; C = d["c"]
def cen(m): return V[m].mean(0)
half = np.abs(V[:, 0]).max(); arm = (np.abs(V[:, 0]) > 0.40) & (V[:, 1] > 1.2); ya = (np.percentile(V[arm, 1], 3) + np.percentile(V[arm, 1], 97)) / 2; za = (np.percentile(V[arm, 2], 3) + np.percentile(V[arm, 2], 97)) / 2
def two_legs(y):
    m = np.abs(V[:, 1] - y) < 0.012; x = np.sort(np.abs(V[m & (V[:, 2] > -0.15), 0])); return len(x) and x[: max(1, len(x) // 200)].mean() > 0.012
crotch = max([y for y in np.arange(0.35, 1.05, 0.01) if two_legs(y)] or [0.78]); crotch = min(max(crotch, 0.70), 0.88)
def leg(y, s):
    m = (np.abs(V[:, 1] - y) < 0.03) & (V[:, 0] * s > 0.02) & (np.abs(V[:, 0]) < 0.33) & (np.abs(V[:, 2]) < 0.22); lo, hi = V[m].min(0), V[m].max(0); return (lo + hi) / 2
def core(y, w=0.16):
    m = (np.abs(V[:, 1] - y) < 0.02) & (np.abs(V[:, 0]) < w) & (np.abs(V[:, 2]) < 0.25); return (V[m].min(0) + V[m].max(0)) / 2
ws = {y: np.ptp(V[(np.abs(V[:, 1] - y) < 0.01) & (np.abs(V[:, 0]) < 0.3)][:, 0]) for y in np.arange(ya + 0.08, 1.72, 0.01)}
neck = min(max(min(ws, key=ws.get), ya + 0.10), ya + 0.19); hipy = crotch + 0.10; J = {}
sp = np.linspace(hipy, neck, 5); z = [float(core(y)[2]) for y in sp]; z = [z[0], (z[0]+z[1]+z[2])/3, (z[1]+z[2]+z[3])/3, (z[2]+z[3]+z[4])/3, z[4]]
for n, y, zz in zip(["Hips", "Spine", "Chest", "UpperChest", "Neck"], [hipy, hipy + .10, hipy + .10 + (neck - hipy - .1) * .36, hipy + .10 + (neck - hipy - .1) * .70, neck], z): J[n] = (0, y, zz)
J["Head"] = (0, neck + 0.07, z[4] + 0.015); J["HeadTop"] = (0, 1.80, z[4] + 0.015)
for s, S in ((1, "Left"), (-1, "Right")):
    up, kn, an = leg(crotch - 0.04, s), leg(crotch * 0.585, s), leg(0.11, s)
    J[S + "UpperLeg"] = (up[0] * 0.92, hipy - 0.03, up[2]); J[S + "LowerLeg"] = (kn[0], crotch * 0.585, kn[2] + 0.01); J[S + "Foot"] = (an[0], 0.095, an[2] - 0.005)
    ft = V[(V[:, 1] < 0.06) & (V[:, 0] * s > 0) & (np.abs(V[:, 0]) < 0.4)]; zt = ft[:, 2].max(); J[S + "Toes"] = (an[0] + s * 0.01, 0.03, an[2] + (zt - an[2]) * 0.55); J[S + "ToeEnd"] = (an[0] + s * 0.015, 0.03, zt)
    J[S + "Shoulder"] = (s * 0.035, ya + 0.02, z[3] * .5 + za * .5); xs = 0.185
    J[S + "UpperArm"] = (s * xs, ya, za); J[S + "LowerArm"] = (s * (xs + (half - xs) * 0.43), ya, za); J[S + "Hand"] = (s * (xs + (half - xs) * 0.80), ya, za); J[S + "HandEnd"] = (s * half, ya, za)
print("LANDMARKS crotch %.2f arms %.2f neck %.2f half span %.2f" % (crotch, ya, neck, half))
B = lambda p: Vector((p[0], -p[2], p[1])) * K  # glTF (Y up, +Z front) -> Blender (Z up, -Y front)
me = bpy.data.meshes.new("Body"); me.from_pydata([B(v) for v in V.tolist()], [], F.tolist()); me.update(); ob = bpy.data.objects.new("Body", me); bpy.context.collection.objects.link(ob)
att = me.color_attributes.new("Col", "FLOAT_COLOR", "POINT"); k = np.clip((0.78 - C) / 0.42, 0, 1) ** 0.9; shade = 0.45 + 0.62 * k
rgba = np.ones((len(V), 4), np.float32); rgba[:, :3] = np.clip(np.array(col)[None] * shade[:, None], 0, 1); att.data.foreach_set("color", rgba.ravel())
bpy.context.view_layer.objects.active = ob; ob.select_set(True)
m = ob.modifiers.new("d", "DECIMATE"); m.ratio = TRIS / len(F); bpy.ops.object.modifier_apply(modifier="d")
bpy.ops.object.mode_set(mode="EDIT"); bpy.ops.mesh.select_all(action="SELECT"); bpy.ops.mesh.normals_make_consistent(inside=False); bpy.ops.object.mode_set(mode="OBJECT"); bpy.ops.object.shade_smooth()
arm_d = bpy.data.armatures.new("Armature"); ao = bpy.data.objects.new("Armature", arm_d); bpy.context.collection.objects.link(ao); bpy.context.view_layer.objects.active = ao
bpy.ops.object.mode_set(mode="EDIT"); chain = [("Hips", None, "Spine"), ("Spine", "Hips", "Chest"), ("Chest", "Spine", "UpperChest"), ("UpperChest", "Chest", "Neck"), ("Neck", "UpperChest", "Head"), ("Head", "Neck", "HeadTop")]
for S in ("Left", "Right"): chain += [(S + "Shoulder", "UpperChest", S + "UpperArm"), (S + "UpperArm", S + "Shoulder", S + "LowerArm"), (S + "LowerArm", S + "UpperArm", S + "Hand"), (S + "Hand", S + "LowerArm", S + "HandEnd"), (S + "UpperLeg", "Hips", S + "LowerLeg"), (S + "LowerLeg", S + "UpperLeg", S + "Foot"), (S + "Foot", S + "LowerLeg", S + "Toes"), (S + "Toes", S + "Foot", S + "ToeEnd")]
for n, par, end in chain:
    b = arm_d.edit_bones.new(n); b.head = B(J[n]); b.tail = B(J[end]); 
    if par: b.parent = arm_d.edit_bones[par]
bpy.ops.object.mode_set(mode="OBJECT"); bpy.ops.object.select_all(action="DESELECT"); ob.select_set(True); ao.select_set(True); bpy.context.view_layer.objects.active = ao
bpy.ops.object.parent_set(type="ARMATURE_AUTO")
if K != 1.0:
    from mathutils import Matrix
    ob.data.transform(Matrix.Scale(1.0 / K, 4)); ob.data.update(); bpy.context.view_layer.objects.active = ao; bpy.ops.object.mode_set(mode="EDIT")
    for b in arm_d.edit_bones: b.head = b.head / K; b.tail = b.tail / K
    bpy.ops.object.mode_set(mode="OBJECT")
un = sum(1 for v in ob.data.vertices if not v.groups); print("RIG tris", len(ob.data.polygons), "verts", len(ob.data.vertices), "without weights", un)
bpy.context.view_layer.objects.active = ob; bpy.ops.object.mode_set(mode="WEIGHT_PAINT"); bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL", limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False); bpy.ops.object.mode_set(mode="OBJECT")
mat = bpy.data.materials.new("Clay"); mat.use_nodes = True; nt = mat.node_tree; bs = nt.nodes["Principled BSDF"]; bs.inputs["Roughness"].default_value = 0.8; vc = nt.nodes.new("ShaderNodeVertexColor"); vc.layer_name = "Col"; nt.links.new(vc.outputs[0], bs.inputs["Base Color"]); ob.data.materials.append(mat)
bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=False, export_vertex_color="MATERIAL", export_yup=True, export_skins=True)
sc = bpy.context.scene; sc.render.engine = "BLENDER_WORKBENCH"; sc.display.shading.light = "STUDIO"; sc.display.shading.color_type = "VERTEX"; sc.display.shading.show_cavity = True; sc.render.resolution_x = 420; sc.render.resolution_y = 520; sc.render.film_transparent = False
ao.hide_render = True; cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.type = "ORTHO"; cam.data.ortho_scale = 2.05; bpy.context.collection.objects.link(cam); sc.camera = cam
def pose(on):
    for n, ax, deg in (("LeftUpperArm", (0, 1, 0), 62), ("RightUpperArm", (0, 1, 0), -62), ("LeftUpperLeg", (1, 0, 0), -48), ("LeftLowerLeg", (1, 0, 0), 62), ("RightUpperLeg", (1, 0, 0), 22), ("RightLowerArm", (1, 0, 0), -60), ("LeftLowerArm", (1, 0, 0), -70), ("Spine", (1, 0, 0), 8)):
        pb = ao.pose.bones[n]; from mathutils import Matrix
        R = Matrix.Rotation(math.radians(deg if on else 0), 4, Vector(ax)); h = pb.bone.matrix_local; pb.matrix_basis = h.inverted() @ (Matrix.Translation(h.translation) @ R @ Matrix.Translation(-h.translation)) @ h
for i, (ang, on) in enumerate(((0, 0), (90, 0), (180, 0), (35, 1))):
    pose(on); r = math.radians(ang); cam.location = (math.sin(r) * 5, -math.cos(r) * 5, 0.93); cam.rotation_euler = (math.pi / 2, 0, r); sc.render.filepath = f"{png}_{i}.png"; bpy.ops.render.render(write_still=True)
