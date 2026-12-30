"""Paints the lynx's face over the front view of her splat and works out the refined face shape.
face_paint.py <libs> <folder of splat.py> <lynx .ply> <measured .npz> <old albedo.png> <out prefix>
The prefix gets _tex/lynx_albedo.png (the texture), _shape.npz and _uv.npz for lynx_face_build_blender.py."""
import sys, os; sys.path[:0]=[sys.argv[1],sys.argv[2]]
import numpy as np, splat; from PIL import Image; from scipy import ndimage as nd
ply,meas,old,out=sys.argv[3:7]
X0=.047; K=6.0                      # face middle (m); canvas pixels per mm
U0,U1,Z0,Z1=-116,116,1588,1778      # canvas window, mm
W,H=int((U1-U0)*K),int((Z1-Z0)*K)
u,z=np.meshgrid(U0+(np.arange(W)+.5)/K, Z1-(np.arange(H)+.5)/K); a=np.abs(u)
ss=lambda e0,e1,x:(lambda t:t*t*(3-2*t))(np.clip((x-e0)/(e1-e0),0,1))
mix=lambda c,col,m:c*(1-m[...,None])+np.asarray(col,float)*m[...,None]
G=lambda x,s:np.exp(-.5*(x/s)**2)
# ---- base: the splat seen from the front
cache=out+"_front.npy"
if os.path.exists(cache): base=np.load(cache)
else:
    g=splat.upright(splat.read(ply)); k=(g["pos"][:,1]>1.5); g={n:(v[k] if getattr(v,"shape",())[:1]==k.shape else v) for n,v in g.items()}
    g["pos"]=g["pos"]-np.array([X0,0,0]); q=2000
    im=splat.render(g,0,px_per_m=q,size=(int((U1-U0)*q/1000),int((Z1-Z0)*q/1000)),center_y=(Z0+Z1)/2000)
    base=np.stack([nd.zoom(im[...,c],(H/im.shape[0],W/im.shape[1]),order=3) for c in range(3)],-1).clip(0,1); np.save(cache,base)
edge=1-ss(.80,1.0,np.sqrt((u/104)**2+((z-1684)/84)**2))   # 1 inside the face, 0 where the old skin takes over
# her left half is the cleaner one: use it for both sides below the forehead
good=np.where((u<0)[...,None],base[:,::-1],base); m=edge*ss(1742,1722,z)
c=base*(1-m[...,None])+good*m[...,None]
# clear away the old eyes, nose smear and mouth, filling from the skin around them
def clear(c,mask,sig):
    k=1-mask; w=nd.gaussian_filter(k,sig)+1e-4
    f=np.stack([nd.gaussian_filter(c[...,i]*k,sig)/w for i in range(3)],-1); s=nd.gaussian_filter(mask,5)[...,None]
    s=np.maximum(s,mask[...,None]); return c*(1-s)+f*s
c=clear(c,((((a-47)/27)**2+((z-1702)/20)**2)<1).astype(float),42)
c=clear(c,((a<27)&(z>1642)&(z<1668)).astype(float),40)
# ---- soft face markings
c=mix(c,(.80,.49,.27),.45*G(a,15)*ss(1662,1680,z)*ss(1735,1700,z))            # clean nose bridge
muz=ss(1.12,.80,np.sqrt(((a-15)/27)**2+((z-1637)/16)**2)); c=mix(c,(.93,.85,.77),.88*muz)
c=mix(c,(.90,.81,.73),.75*ss(1.1,.75,np.sqrt((u/27)**2+((z-1609)/14)**2)))    # chin
c=mix(c,(.95,.84,.70),.62*G(z-(1684+.10*(a-46)),4.2)*G(a-47,17))              # light under the eyes
c=mix(c,(.97,.87,.74),.70*G(z-(1723+.20*(a-46)-.006*(a-50)**2),4.2)*G(a-47,16)) # light brows
c=mix(c,(.36,.19,.10),.55*G(z-(1702+.32*(a-66)),3.0)*ss(64,70,a)*ss(94,76,a))  # stripe from the outer corner
c=mix(c,(.42,.22,.12),.40*G(z-(1668-.10*(a-50)),2.6)*ss(44,58,a)*ss(92,74,a))  # cheek stripe
c=mix(c,(.45,.25,.14),.35*G(a-(25-.10*(1696-z)),2.6)*ss(1664,1676,z)*ss(1698,1688,z)) # tear line
# ---- fine fur: noise smeared along the way the hair lies
rng=np.random.default_rng(7); n=rng.standard_normal((H,W)); n=nd.gaussian_filter(n,1.0)
du,dz=u*1.0,(z-1662)*1.0; du=np.where(z<1650,u*1.1,du); L=np.hypot(du,dz)+6; du,dz=du/L,dz/L
yy,xx=np.mgrid[0:H,0:W].astype(float); f=np.zeros((H,W)); 
for s in range(-14,15,2): f+=nd.map_coordinates(n,[yy-dz*s*1.5,xx+du*s*1.5],order=1,mode="reflect")*(1-abs(s)/18)
f/=f.std(); furry=edge*(1-.35*muz); c*=(1+.060*f*furry)[...,None]
# ---- mouth
def line(d,w,s=.35): return ss(w+s,w-s,np.abs(d))
mouth=1628.8-3.6*G(a-10,6.5)+ss(12,42,a)*7.0
c=mix(c,(.50,.30,.23),.40*G(z-mouth+1.6,2.6)*ss(44,34,a))                     # soft shade under the lip
c=mix(c,(.20,.09,.07),.92*line(z-mouth,1.0-.6*ss(12,40,a),.5)*ss(42,30,a))
c=mix(c,(.24,.11,.09),.85*line(u,.75)*ss(1627.5,1629,z)*ss(1645,1642,z))
for zz,k0,cnt in ((1643.8,18,4),(1639.4,15.5,5),(1635.2,18,4)):               # whisker roots, fading outwards
    for i in range(cnt):
        jx,jz=rng.uniform(-.6,.6,2); c=mix(c,(.38,.23,.17),(.62-.08*i)*ss(1.15,.25,np.hypot((a-(k0+i*4.7+jx))/1.15,z-(zz+.5*i+jz))))
# ---- nose: a soft rose triangle with nostrils
t=(z-1643)/15.5; half=2.0+15.0*np.clip(t,0,1)**.72; top=1658.5+1.4*G(a-10,5)-1.2*G(a,4)
nd_=np.minimum(np.minimum(half-a,(top-z)*.95),(z-1643)*.9); nd_=nd.gaussian_filter(nd_,5)
c=mix(c,(.28,.13,.10),.75*ss(-2.0,-.2,nd_)); nose=ss(-.35,.45,nd_)
rose=np.array((.80,.43,.40))*(.80+.34*ss(1645,1657,z))[...,None]; c=c*(1-nose[...,None])+rose*nose[...,None]
c=mix(c,(.98,.76,.72),.60*nose*G(z-1655.2,1.5)*G(a-3.5,4.2))
nos=ss(1.12,.80,np.sqrt(((a-8.6+.35*(z-1649.5))/3.7)**2+((z-1649.6-.18*(a-8))/2.1)**2)); c=mix(c,(.16,.05,.05),.94*nos*nose)
c=mix(c,(.52,.24,.22),.65*nose*line(u,.45)*ss(1653,1649,z))
# ---- eyes
IN,OUT=(26.5,1695.0),(68.5,1708.0); s=np.clip((a-IN[0])/(OUT[0]-IN[0]),0,1); ax=IN[1]+(OUT[1]-IN[1])*s
up=ax+14.2*np.sin(np.pi*s**.86)**.80; lo=ax-9.8*np.sin(np.pi*s**1.12)**.85
inx=np.minimum(a-IN[0],OUT[0]-a); dup,dlo=up-z,z-lo; eye=nd.gaussian_filter(np.minimum(np.minimum(dup,dlo),inx*.8),1.2)
c=mix(c,(.24,.12,.07),.50*np.exp(-np.clip(-eye,0,99)/4.0)*(eye<8)*ss(1690,1702,z))    # smoky shade round the lid
E_=ss(-.25,.35,eye); ic,iz,R=47.0,1702.4,13.8; ox=u-np.sign(u)*ic; oz=z-iz; r=np.hypot(ox,oz)/R; th=np.arctan2(oz,ox)
ball=np.ones(c.shape)*np.array((.34,.21,.12))
fib=.5+.5*np.sin(th*46+3*np.sin(th*7))*np.cos(th*19+1.3)
iris=np.array((.98,.80,.24))*(1-ss(.35,.95,r))[...,None]+np.array((.70,.50,.09))*ss(.35,.95,r)[...,None]
iris=iris*(1-(.40*G(r-.30,.17))[...,None])+np.array((.62,.78,.27))*(.40*G(r-.30,.17))[...,None]
iris=iris*(.86+.24*fib*ss(.2,.5,r))[...,None]*(1+.22*ss(.2,-.8,oz/R))[...,None]; iris=mix(iris,(.16,.09,.03),.92*ss(.84,1.0,r))
ball=ball*(1-ss(1.03,.97,r)[...,None])+iris*ss(1.03,.97,r)[...,None]
pw=3.0*np.clip(1-(oz/10.8)**2,0,1)**.75; ball=mix(ball,(.03,.02,.02),ss(-.35,.35,pw-np.abs(ox))*(np.abs(oz)<10.8))
ball*=(1-.55*np.exp(-np.clip(dup,0,99)/3.4))[...,None]                                 # shade of the upper lid
ball=mix(ball,(1,1,.97),.97*ss(1.12,.86,np.hypot((ox+4.6)/2.7,(oz-4.9)/3.1)))         # catch lights
ball=mix(ball,(1,.95,.80),.55*ss(1.3,.5,np.hypot((ox-4.8)/1.7,(oz+5.4)/1.5)))
c=c*(1-E_[...,None])+ball*E_[...,None]
def band(lo_,hi_,q=.4): return ss(-q,q,z-lo_)*ss(-q,q,hi_-z)
ink=(.085,.045,.035); inside=(a>IN[0])&(a<=OUT[0]); w=.5+2.5*ss(0,.45,s)
wt=np.clip((OUT[0]+9.5-a)/9.5,0,1); wz=OUT[1]+.52*(a-OUT[0])+.02*(a-OUT[0])**2                       # drawn-out outer corner
liner=np.where(inside,band(up-.7,up+w),np.where(a>OUT[0],band(wz-.7*wt,wz+3.0*wt)*ss(0,.12,wt),0))
wl=.35+.85*np.sin(np.pi*s)+.5*s; lower=np.where(inside,band(lo-wl,lo+.4),0)
tt=np.clip((a-20.5)/6,0,1); tz=IN[1]+.7*(a-IN[0]); tear=np.where(a<=IN[0],band(tz-.8*tt,tz+.6*tt)*ss(0,.2,tt),0)
allink=nd.gaussian_filter(np.maximum(np.maximum(liner,lower*.9),tear*.85),1.6); c=mix(c,ink,.96*allink)
c=np.clip(c,0,1); c=base*(1-edge[...,None])+c*edge[...,None]
Image.fromarray((c*255+.5).astype(np.uint8)).save(out+"_canvas.png")
# ---- shape, in mm forward, on the measured 1 mm grid
d=np.load(meas); h=d["H"]*1000; gu=(d["xs"]-X0)*1000; gz=d["zs"]*1000; bad=np.isnan(h); ix=nd.distance_transform_edt(bad,return_distances=False,return_indices=True); h=h[ix[0],ix[1]]
U,Z=np.meshgrid(gu,gz); A=np.abs(U); mir=np.stack([np.interp(-gu,gu,row) for row in h]); t=nd.gaussian_filter((h+mir)/2,3.0)
s=np.clip((A-IN[0])/(OUT[0]-IN[0]),0,1); ax=IN[1]+(OUT[1]-IN[1])*s; up=ax+14.2*np.sin(np.pi*s**.86)**.8
rr=np.hypot((A-47)/24,(Z-1702)/17); t+=3.2*np.sqrt(np.clip(1-rr**2,0,1))-2.6*G(rr-1.12,.16)            # eyeball in its socket
t+=2.4*G(Z-up-2.4,2.4)*ss(27,36,A)*ss(72,62,A)+1.6*G(Z-1722-.2*(A-46),5)*G(A-47,17)                    # upper lid, brow
t+=3.4*np.exp(-((U/14)**4+((Z-1651.5)/8)**4))-1.8*G(np.hypot(A-8.6,(Z-1649.6)*1.3),2.6)                # nose, nostrils
t+=2.0*G(np.hypot(A-15,Z-1636),9)-1.6*G(U,2.2)*ss(1626,1630,Z)*ss(1645,1641,Z)                         # whisker pads, cleft
mo=1628.8-3.6*G(A-10,6.5)+ss(12,42,A)*7; t-=1.1*G(Z-mo,2.4)*ss(30,16,A)
np.savez(out+"_shape.npz",t=t/1000,u=gu/1000,z=gz/1000)
# ---- into the free place in the texture: face width runs down, face height across
RX,RY,RW,RH=1124,900,264,500
tex=Image.open(old).convert("RGB"); prof=nd.gaussian_filter1d(t[np.argmin(np.abs(gz-1690))],4)
arc=np.cumsum(np.sqrt(1+np.gradient(prof,gu)**2))*(gu[1]-gu[0]); arc-=np.interp(0,gu,arc); a0,a1=np.interp(U0,gu,arc),np.interp(U1,gu,arc)
O=4; v=(np.arange(RH*O)+.5)/(RH*O); uu=np.interp(a0+v*(a1-a0),arc,gu); w=(np.arange(RW*O)+.5)/(RW*O); zz=Z0+w*(Z1-Z0)
cu,cz=np.meshgrid((uu-U0)*K-.5,(Z1-zz)*K-.5,indexing="ij")
big=np.stack([nd.map_coordinates(c[...,i],[cz,cu],order=1,mode="nearest") for i in range(3)],-1).reshape(RH,O,RW,O,3).mean((1,3))
tex.paste(Image.fromarray((big*255+.5).astype(np.uint8)),(RX,RY)); os.makedirs(out+"_tex",exist_ok=True); tex.save(out+"_tex/lynx_albedo.png",optimize=True)
np.savez(out+"_uv.npz",gu=gu,arc=arc,rng=[a0,a1,Z0,Z1],rect=[RX,RY,RW,RH])
