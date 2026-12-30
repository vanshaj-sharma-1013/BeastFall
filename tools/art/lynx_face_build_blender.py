"""Blender: gives the lynx's face more triangles, its refined shape and its own place in the texture, then exports."""
import bpy,bmesh,sys,numpy as np
src,pre,glb=sys.argv[sys.argv.index("--")+1:]; X0=.047
bpy.ops.wm.read_factory_settings(use_empty=True); bpy.ops.import_scene.gltf(filepath=src)
ob=[o for o in bpy.data.objects if o.type=="MESH"][0]; me=ob.data; bpy.context.view_layer.objects.active=ob; ob.select_set(True)
bpy.ops.mesh.customdata_custom_splitnormals_clear()
S=np.load(pre+"_shape.npz"); Q=np.load(pre+"_uv.npz"); a0,a1,Z0,Z1=Q["rng"]; RX,RY,RW,RH=Q["rect"]; su,sz,T=S["u"],S["z"],S["t"]
def target(u,z):
    x=np.clip((u-su[0])/(su[1]-su[0]),0,len(su)-1.001); y=np.clip((z-sz[0])/(sz[1]-sz[0]),0,len(sz)-1.001); i,j=int(y),int(x); f,g=y-i,x-j
    return (T[i,j]*(1-g)+T[i,j+1]*g)*(1-f)+(T[i+1,j]*(1-g)+T[i+1,j+1]*g)*f
bm=bmesh.new(); bm.from_mesh(me); n0=len(bm.faces); bmesh.ops.remove_doubles(bm,verts=bm.verts,dist=1e-6); bm.normal_update()
tag=bm.faces.layers.int.new("face"); bm.faces.ensure_lookup_table()
rad=lambda c:((c.x-X0)/.104)**2+((c.z-1.684)/.084)**2
def inside(f):
    c=f.calc_center_median(); return rad(c)<1.0 and f.normal.y<-.22 and c.y<-.005 and all(abs((v.co.x-X0)*1000)<114 and Z0+1<v.co.z*1000<Z1-1 for v in f.verts)
reg={f for f in bm.faces if inside(f)}
seed=min(reg,key=lambda f:(f.calc_center_median().x-X0)**2+(f.calc_center_median().z-1.68)**2); seen={seed}; st=[seed]
while st:
    for e in st.pop().edges:
        for g in e.link_faces:
            if g in reg and g not in seen: seen.add(g); st.append(g)

# small patches enclosed by the face, such as the underside of the lip, belong to it too
left={f for f in bm.faces if f not in seen and rad(f.calc_center_median())<1.3 and f.calc_center_median().y<.02}; filled=0; folds=set()
while left:
    s0=left.pop(); comp=[s0]; st=[s0]; open_=False
    while st:
        for e in st.pop().edges:
            for g in e.link_faces:
                if g in left: left.discard(g); comp.append(g); st.append(g)
                elif g not in seen and g not in comp: open_=True
    if not open_ and len(comp)<60: seen.update(comp); filled+=len(comp); folds.update(v for f in comp for v in f.verts)
print("INFO enclosed faces added",filled)
for _ in range(1): folds|={e.other_vert(v) for v in list(folds) for e in v.link_edges}
folds=[v for v in folds if all(f in seen for f in v.link_faces)]
for _ in range(25): bmesh.ops.smooth_vert(bm,verts=folds,factor=.5,use_axis_x=True,use_axis_y=False,use_axis_z=True)
bm.normal_update(); print("INFO folded faces left",sum(1 for f in seen if f.normal.y>0))
for f in seen: f[tag]=1
def split(test,longest):
    es={e for f in bm.faces if f[tag] and test(f.calc_center_median()) for e in f.edges if e.calc_length()>longest}
    bmesh.ops.subdivide_edges(bm,edges=list(es),cuts=1,use_grid_fill=True); bmesh.ops.triangulate(bm,faces=[f for f in bm.faces if len(f.verts)>3])
split(lambda c:True,.006)
def fine(c):
    a=abs(c.x-X0); return ((a-.047)/.028)**2+((c.z-1.703)/.020)**2<1 or (a<.034 and 1.618<c.z<1.664)
split(fine,.0042)
split(lambda c:abs(c.x-X0)<.018 and 1.640<c.z<1.662,.0030)
bm.verts.ensure_lookup_table(); moved=[]
for v in bm.verts:
    if v.link_faces and all(f[tag] for f in v.link_faces):
        r=rad(v.co)**.5; k=min(max((.97-r)/.22,0),1); k=k*k*(3-2*k)
        d=(-target(v.co.x-X0,v.co.z)-v.co.y)*k; d=max(-.02,min(.02,d)); v.co.y+=d; moved.append(abs(d))
uvl=bm.loops.layers.uv.active
for f in bm.faces:
    if f[tag]:
        for l in f.loops:
            s=(np.interp((l.vert.co.x-X0)*1000,Q["gu"],Q["arc"])-a0)/(a1-a0); t=(l.vert.co.z*1000-Z0)/(Z1-Z0)
            l[uvl].uv=((RX+t*RW)/2048,1-(RY+s*RH)/2048)
nf=sum(f[tag] for f in bm.faces); bm.faces.layers.int.remove(tag); 
for f in bm.faces: f.smooth=True
bm.to_mesh(me); bm.free(); me.update()
bpy.ops.object.mode_set(mode="WEIGHT_PAINT"); bpy.ops.object.vertex_group_limit_total(group_select_mode="ALL",limit=4); bpy.ops.object.vertex_group_normalize_all(lock_active=False); bpy.ops.object.mode_set(mode="OBJECT")
im=[i for i in bpy.data.images if i.size[0]>0][0]; name=im.name; new=bpy.data.images.load(pre+"_tex/lynx_albedo.png")
for m in me.materials:
    for n in m.node_tree.nodes:
        if n.type=="TEX_IMAGE": n.image=new
bpy.data.images.remove(im); new.name=name
print("INFO tris",n0,"->",len(me.polygons),"face tris",nf,"moved max mm %.1f"%(max(moved)*1000),"image",name,"unweighted",sum(1 for v in me.vertices if not v.groups))
bpy.ops.object.select_all(action="SELECT")
bpy.ops.export_scene.gltf(filepath=glb,export_format="GLB",export_animations=False,export_yup=True,export_skins=True,export_image_format="AUTO",export_vertex_color="NONE")
