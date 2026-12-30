"""Step 2 of the gates: light models of the sculptures, cut open for one shared texture.

    blender -b --python low_blender.py -- <work folder> [part=triangles ...]

Reads <part>_plain.npz, writes low.blend, and <part>_low.npz (corners with position, normal and texture place).
"""
import math
import sys

import bpy
import numpy as np

work, *wanted = sys.argv[sys.argv.index("--") + 1:]
MOST = {"gate": 13500, "claw": 760, "spire": 620, "heap": 1700, "lock": 620, "link": 132}
# How sharp each part has to be in the texture, compared with the gate.
SHARP = {"gate": 1.0, "claw": 0.75, "spire": 0.6, "heap": 0.8, "lock": 1.1, "link": 0.8}
MOST.update({name: int(many) for name, many in (one.split("=") for one in wanted)})

bpy.ops.wm.read_factory_settings(use_empty=True)
made = []
for part, most in MOST.items():
    z = np.load(f"{work}/{part}_plain.npz")
    v, f = z["v"], z["f"]
    if part not in ("lock", "link"):       # Nobody sees it from below.
        floor = v[:, 1].min() + 0.02
        f = f[(v[f][:, :, 1] > floor).any(1)]
    mesh = bpy.data.meshes.new(part)
    mesh.vertices.add(len(v))
    mesh.vertices.foreach_set("co", np.stack([v[:, 0], -v[:, 2], v[:, 1]], -1).astype(np.float32).ravel())
    mesh.loops.add(f.size)
    mesh.loops.foreach_set("vertex_index", f.astype(np.int32).ravel())
    mesh.polygons.add(len(f))
    mesh.polygons.foreach_set("loop_start", np.arange(0, f.size, 4, dtype=np.int32))
    mesh.update(calc_edges=True)
    mesh.validate()
    thing = bpy.data.objects.new(part, mesh)
    bpy.context.collection.objects.link(thing)
    bpy.context.view_layer.objects.active = thing
    thing.select_set(True)
    # Twice: a quick rough one first, then the careful one.
    for target in ([most * 12] if len(f) * 2 > most * 14 else []) + [most]:
        fewer = thing.modifiers.new("fewer", "DECIMATE")
        thing.data.calc_loop_triangles()
        fewer.ratio = min(1.0, target / len(thing.data.loop_triangles))
        fewer.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier="fewer")
    thing.data.polygons.foreach_set("use_smooth", np.ones(len(thing.data.polygons), bool))
    made.append(thing)
    print("LOW", part, len(thing.data.polygons), flush=True)

for thing in made:                          # All of them share one texture.
    thing.scale = [SHARP[thing.name]] * 3
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
bpy.ops.object.mode_set(mode="EDIT")
bpy.ops.mesh.select_all(action="SELECT")
bpy.ops.uv.smart_project(angle_limit=math.radians(75), island_margin=0.0, area_weight=0.6, correct_aspect=True, scale_to_bounds=False)
bpy.ops.uv.select_all(action="SELECT")
bpy.ops.uv.average_islands_scale()
bpy.ops.uv.pack_islands(rotate=True, scale=True, margin_method="FRACTION", margin=0.0009, shape_method="CONCAVE")
bpy.ops.object.mode_set(mode="OBJECT")
used = 0.0
for thing in made:
    mesh = thing.data
    mesh.transform(__import__("mathutils").Matrix.Scale(1.0 / SHARP[thing.name], 4))
    mesh.update()
    mesh.calc_loop_triangles()
    many = len(mesh.vertices)
    co, no = np.zeros(many * 3, np.float32), np.zeros(many * 3, np.float32)
    mesh.vertices.foreach_get("co", co)
    mesh.vertices.foreach_get("normal", no)
    uv = np.zeros(len(mesh.loops) * 2, np.float32)
    mesh.uv_layers.active.data.foreach_get("uv", uv)
    corner, place = np.zeros(len(mesh.loop_triangles) * 3, np.int32), np.zeros(len(mesh.loop_triangles) * 3, np.int32)
    mesh.loop_triangles.foreach_get("vertices", corner)
    mesh.loop_triangles.foreach_get("loops", place)
    to_game = lambda a: np.stack([a.reshape(-1, 3)[:, 0], a.reshape(-1, 3)[:, 2], -a.reshape(-1, 3)[:, 1]], -1)
    uv = uv.reshape(-1, 2)[place].reshape(-1, 3, 2)
    np.savez(f"{work}/{thing.name}_low.npz", v=to_game(co), n=to_game(no), f=corner.reshape(-1, 3), uv=uv)
    a, b = uv[:, 1] - uv[:, 0], uv[:, 2] - uv[:, 0]
    used += np.abs(a[:, 0] * b[:, 1] - a[:, 1] * b[:, 0]).sum() / 2
print("LOW texture used %.0f%%" % (used * 100))
bpy.ops.wm.save_as_mainfile(filepath=f"{work}/low.blend")
