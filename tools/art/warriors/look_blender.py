"""Pictures of a <out>_low.npz with its texture: <texture.png or -> <low.npz> <picture prefix> <pixels> then x,y,z|yaw|pitch|metres|flat or grey or sun ... (y up, z front)"""
import bpy, sys, math, numpy as np
from mathutils import Vector
a = sys.argv[sys.argv.index("--") + 1:]; tex, low, out, px = a[0], a[1], a[2], int(a[3]); d = np.load(low); V, F, UV, N = d["v"], d["f"], d["uv"], d["n"]
bpy.ops.wm.read_factory_settings(use_empty=True); sc = bpy.context.scene; me = bpy.data.meshes.new("b"); me.vertices.add(len(V)); me.vertices.foreach_set("co", np.stack([V[:, 0], -V[:, 2], V[:, 1]], 1).astype(np.float32).ravel()); me.loops.add(F.size); me.loops.foreach_set("vertex_index", F.ravel().astype(np.int32)); me.polygons.add(len(F)); me.polygons.foreach_set("loop_start", np.arange(0, F.size, 3, dtype=np.int32)); me.update(calc_edges=True); me.shade_smooth()
me.uv_layers.new(name="UVMap").uv.foreach_set("vector", UV.astype(np.float32).ravel()); me.normals_split_custom_set_from_vertices(np.stack([N[:, 0], -N[:, 2], N[:, 1]], 1).tolist()); ob = bpy.data.objects.new("b", me); sc.collection.objects.link(ob)
mat = bpy.data.materials.new("m"); mat.use_nodes = True; me.materials.append(mat); nt = mat.node_tree
if tex != "-":
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = bpy.data.images.load(tex); nt.nodes.active = t
sc.render.engine = "BLENDER_WORKBENCH"; sh = sc.display.shading; sc.view_settings.view_transform = "Standard"; sc.render.resolution_x = sc.render.resolution_y = px; w = bpy.data.worlds.new("w"); sc.world = w; w.color = (.05, .055, .065); sh.show_backface_culling = True
cam = bpy.data.objects.new("c", bpy.data.cameras.new("c")); cam.data.type = "ORTHO"; sc.collection.objects.link(cam); sc.camera = cam
for k, s in enumerate(a[4:]):
    c, y, p, m, mode = s.split("|"); c = [float(v) for v in c.split(",")]; c = Vector((c[0], -c[2], c[1])); r, q = math.radians(float(y)), math.radians(float(p)); cam.data.ortho_scale = float(m)
    sh.color_type = "SINGLE" if mode == "grey" else "TEXTURE"; sh.light = "FLAT" if mode == "flat" else "STUDIO"; sh.show_cavity = False
    cam.location = c + Vector((math.sin(r) * math.cos(q), -math.cos(r) * math.cos(q), math.sin(q))) * 4; cam.rotation_euler = (math.pi / 2 - q, 0, r); sc.render.filepath = f"{out}_{k}.png"; bpy.ops.render.render(write_still=True)
