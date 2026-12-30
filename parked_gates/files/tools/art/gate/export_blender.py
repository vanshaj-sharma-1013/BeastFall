"""Step 5 of the gates: the light models as one file for the game.

    blender -b --python export_blender.py -- <work folder> <project folder>

Writes world/art/gate.glb. The material is world/gate.gdshader, so none goes along."""
import sys

import bpy

work, project = sys.argv[sys.argv.index("--") + 1:]
bpy.ops.wm.open_mainfile(filepath=f"{work}/low.blend")
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=f"{project}/world/art/gate.glb", export_format="GLB", use_selection=True, export_yup=True, export_apply=True,
                          export_normals=True, export_tangents=False, export_materials="NONE", export_animations=False, export_texcoords=True)
