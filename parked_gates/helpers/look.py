# blender -b --python look.py -- <high.npz> <out prefix> <size> "yaw|pitch|dist|height" ...   quick clay renders
import sys, math, numpy as np, bpy
a = sys.argv[sys.argv.index('--') + 1:]
bpy.ops.wm.read_factory_settings(use_empty=True)
z = np.load(a[0]); v, f = z['v'], z['f']
me = bpy.data.meshes.new('m')
me.vertices.add(len(v)); me.vertices.foreach_set('co', np.stack([v[:, 0], -v[:, 2], v[:, 1]], -1).astype(np.float32).ravel())
n = f.shape[1]
me.loops.add(f.size); me.loops.foreach_set('vertex_index', f.astype(np.int32).ravel())
me.polygons.add(len(f)); me.polygons.foreach_set('loop_start', np.arange(0, f.size, n, dtype=np.int32))
me.update(calc_edges=True)
me.polygons.foreach_set('use_smooth', np.ones(len(f), bool))
k = z['kind'] if 'kind' in z else np.zeros((len(v), 3)); 
col = k @ np.array([[0.05, 0.048, 0.052], [0.42, 0.34, 0.24], [0.07, 0.055, 0.05]])
if 'color' in z: col = z['color']
at = me.color_attributes.new('Col', 'FLOAT_COLOR', 'POINT'); at.data.foreach_set('color', np.concatenate([col, np.ones((len(v), 1))], 1).astype(np.float32).ravel())
ob = bpy.data.objects.new('m', me); bpy.context.collection.objects.link(ob)
mat = bpy.data.materials.new('m'); mat.use_nodes = True
b = mat.node_tree.nodes['Principled BSDF']; c = mat.node_tree.nodes.new('ShaderNodeVertexColor'); c.layer_name = 'Col'
mat.node_tree.links.new(c.outputs[0], b.inputs['Base Color']); b.inputs['Roughness'].default_value = 0.75
me.materials.append(mat)
w = bpy.data.worlds.new('w'); bpy.context.scene.world = w; w.use_nodes = True
w.node_tree.nodes['Background'].inputs[0].default_value = (0.55, 0.65, 0.8, 1); w.node_tree.nodes['Background'].inputs[1].default_value = 0.7
def light(kind, loc, energy, color, size=1):
    l = bpy.data.lights.new('l', kind); l.energy = energy; l.color = color
    if kind == 'AREA': l.size = size
    o = bpy.data.objects.new('l', l); bpy.context.collection.objects.link(o); o.location = loc; return o
s = light('SUN', (0, 0, 10), 3.5, (1, 0.93, 0.82)); s.rotation_euler = (math.radians(50), math.radians(-15), math.radians(-35))
light('POINT', (0, 0.6, 2.2), 900, (1, 0.25, 0.05))
sc = bpy.context.scene; sc.render.engine = 'CYCLES'; sc.cycles.samples = 20; sc.cycles.use_denoising = True; sc.cycles.max_bounces = 3
sc.view_settings.view_transform = 'Standard'
size = int(a[2]); sc.render.resolution_x = size; sc.render.resolution_y = int(size * 0.95)
cam = bpy.data.objects.new('c', bpy.data.cameras.new('c')); bpy.context.collection.objects.link(cam); sc.camera = cam; cam.data.angle = math.radians(50)
from mathutils import Vector
for i, spec in enumerate(a[3:]):
    yaw, pitch, dist, h = map(float, spec.split('|'))
    y, p = math.radians(yaw), math.radians(pitch)
    look = Vector((0, 0, h)); at_ = look + Vector((math.sin(y) * math.cos(p), -math.cos(y) * math.cos(p), math.sin(p))) * dist
    cam.location = at_; cam.rotation_euler = (look - at_).to_track_quat('-Z', 'Y').to_euler()
    sc.render.filepath = f'{a[1]}_{i}.png'; bpy.ops.render.render(write_still=True)
