"""Blender: measures how far the front of the lynx's head reaches, on a 1 mm grid. Arguments: old lynx.glb, out .npz"""
import bpy,sys,numpy as np
from mathutils.bvhtree import BVHTree
from mathutils import Vector
a=sys.argv[sys.argv.index("--")+1:]
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=a[0])
me=[o for o in bpy.data.objects if o.type=="MESH"][0].data
V=[v.co.copy() for v in me.vertices]; F=[tuple(p.vertices) for p in me.polygons]
uv=np.array([l.uv for l in me.uv_layers[0].data]).reshape(-1,3,2)
t=BVHTree.FromPolygons(V,F)
xs=np.arange(-.14,.14,.001)+.047; zs=np.arange(1.86,1.56,-.001)
H=np.full((len(zs),len(xs)),np.nan); N=np.full((len(zs),len(xs),3),np.nan)
for i,z in enumerate(zs):
    for j,x in enumerate(xs):
        p,n,_,_=t.ray_cast(Vector((x,-1,z)),Vector((0,1,0)))
        if p: H[i,j]=-p.y; N[i,j]=n
np.savez(a[1],H=H,N=N,xs=xs,zs=zs,uv=uv,V=np.array(V),F=np.array(F))
