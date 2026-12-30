"""Blender: puts a new body on the skeleton of an existing game model. The skeleton is not touched, so every animation, pose
and ear position keeps working; each corner takes the bone weights of the nearest place on the old body.
rig_blender.py -- <old.glb> <low.npz> <albedo.png> <out.glb> <id>"""
import bpy, sys, numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector
old, low, tex, out, id = sys.argv[sys.argv.index("--") + 1:][:5]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=old)
ob = [o for o in bpy.data.objects if o.type == "MESH" and o.vertex_groups][0]; [bpy.data.objects.remove(o) for o in list(bpy.data.objects) if o.type == "MESH" and o != ob]  # bone shapes of the importer
me = ob.data; names = [g.name for g in ob.vertex_groups]; n0 = len(me.vertices); M = np.array(ob.matrix_world); P0 = np.array([v.co for v in me.vertices]) @ M[:3, :3].T + M[:3, 3]; W0 = np.zeros((n0, len(names)))
for v in me.vertices:
    for g in v.groups: W0[v.index, g.group] = g.weight
W0 /= np.maximum(W0.sum(1, keepdims=True), 1e-9); me.calc_loop_triangles(); T0 = np.array([t.vertices for t in me.loop_triangles]); tree = BVHTree.FromPolygons(P0.tolist(), T0.tolist())
d = np.load(low); V, F, UV, N = d["v"].astype(np.float64), d["f"], d["uv"], d["n"]; G2B = lambda p: np.stack([p[:, 0], -p[:, 2], p[:, 1]], 1); P, Nb = G2B(V), G2B(N); W = np.zeros((len(P), len(names))); far = []
for i, (p, n) in enumerate(zip(P.tolist(), Nb.tolist())):
    p, n = Vector(p), Vector(n); hits = tree.find_nearest_range(p, .035) or [tree.find_nearest(p)]; c, nn, t, r = min(hits, key=lambda h: h[3] + .012 * (1 - max(h[1].dot(n), -1)) / 2); far.append(r); a, b, e = P0[T0[t]]; q = np.array(c); v0, v1, v2 = b - a, e - a, q - a
    d00, d01, d11, d20, d21 = v0 @ v0, v0 @ v1, v1 @ v1, v2 @ v0, v2 @ v1; den = d00 * d11 - d01 * d01; k = np.array([1., 0, 0]) if abs(den) < 1e-18 else np.array([1 - ((d11 * d20 - d01 * d21) + (d00 * d21 - d01 * d20)) / den, (d11 * d20 - d01 * d21) / den, (d00 * d21 - d01 * d20) / den]); k = np.clip(k, 0, 1); W[i] = (k / k.sum()) @ W0[T0[t]]
E = np.r_[F[:, [0, 1]], F[:, [1, 2]], F[:, [2, 0]]]; I, J = np.r_[E[:, 0], E[:, 1]], np.r_[E[:, 1], E[:, 0]]; cnt = np.bincount(I, minlength=len(P))
for _ in range(2): W = .5 * W + .5 * np.stack([np.bincount(I, W[J, c], len(P)) for c in range(len(names))], 1) / cnt[:, None]
if "piece" in d.files:
    for k in range(1, int(d["piece"].max()) + 1): v = np.unique(F[d["piece"] == k]); W[v] = W[v[:8]].mean(0)
top = np.argsort(-W, 1)[:, 4:]; np.put_along_axis(W, top, 0, 1); W[W < .01] = 0; W /= W.sum(1, keepdims=True)
new = bpy.data.meshes.new("Body"); new.from_pydata(P.tolist(), [], F.tolist()); new.update(calc_edges=True); new.uv_layers.new(name="UVMap").uv.foreach_set("vector", UV.astype(np.float32).ravel()); new.shade_smooth(); Mi = np.linalg.inv(M)
if not np.allclose(M, np.eye(4), atol=1e-6): new.transform(ob.matrix_world.inverted())
mat = me.materials[0]; mat.name = "Skin"; new.materials.append(mat); ob.data = new; bpy.data.meshes.remove(me); new.name = "Body"
for c, name in enumerate(names):
    g = ob.vertex_groups.get(name) or ob.vertex_groups.new(name=name)
    for w in np.unique(np.round(W[:, c], 4)):
        if w > 0: g.add(np.nonzero(np.round(W[:, c], 4) == w)[0].tolist(), float(w), "REPLACE")
new.normals_split_custom_set_from_vertices(Nb.tolist()); mat.use_backface_culling = True
for i in list(bpy.data.images): bpy.data.images.remove(i)
im = bpy.data.images.load(tex); im.name = id + "_albedo"; im.colorspace_settings.name = "sRGB"; bs = [n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED"][0]; nodes = [n for n in mat.node_tree.nodes if n.type == "TEX_IMAGE"]
t = nodes[0] if nodes else mat.node_tree.nodes.new("ShaderNodeTexImage"); t.image = im; mat.node_tree.links.new(t.outputs["Color"], bs.inputs["Base Color"]); bs.inputs["Roughness"].default_value = .85; bs.inputs["Specular IOR Level"].default_value = .25
far = np.array(far) * 1000; print("RIG %s tris %d corners %d, distance to the old body: middle %.1f mm, 95%% %.1f mm, most %.1f mm; bones per corner %.2f; roughness %.2f" % (id, len(F), len(P), np.median(far), np.percentile(far, 95), far.max(), (W > 0).sum(1).mean(), bs.inputs["Roughness"].default_value))
bpy.ops.object.select_all(action="SELECT"); bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", export_animations=False, export_yup=True, export_skins=True, export_image_format="AUTO", export_vertex_color="NONE")
