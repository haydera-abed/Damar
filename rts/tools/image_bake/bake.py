import sys; sys.path.insert(0,'.')
from glbio import load
import numpy as np
from PIL import Image
P,N,UV,T=load('src.glb')
c=(P.min(0)+P.max(0))/2; Pc=P-c
par=np.load('cam.npy')
img=np.asarray(Image.open('concept.png').convert('RGB')).astype(np.float32)
H,W=img.shape[:2]
bg=(img.min(2)>238)
def R(yaw,pitch,roll):
    cy,sy=np.cos(yaw),np.sin(yaw); cp,sp=np.cos(pitch),np.sin(pitch); cr,sr=np.cos(roll),np.sin(roll)
    Ry=np.array([[cy,0,sy],[0,1,0],[-sy,0,cy]]); Rx=np.array([[1,0,0],[0,cp,-sp],[0,sp,cp]]); Rz=np.array([[cr,-sr,0],[sr,cr,0],[0,0,1]])
    return Rz@Rx@Ry
Rm=R(*par[:3]); s,tx,ty,persp=par[3:]
def proj(Q):
    q=Q@Rm.T; f=1.0/(1.0-persp*q[:,2])
    return s*q[:,0]*f+tx, -s*q[:,1]*f+ty, q[:,2]
L=6
bc=np.array([(i/L,j/L,1-i/L-j/L) for i in range(L+1) for j in range(L+1-i)])
# shrink toward centroid slightly to avoid seam bleeding
bc=bc*0.92+0.08/3
NT=len(T); CH=40000
S=2048
# pass 1: zbuffer
zb=np.full((H,W),-1e9,np.float32)
def samples(t0,t1):
    tt=T[t0:t1]
    p=np.einsum('sk,tkd->tsd',bc,Pc[tt]).reshape(-1,3)
    n=np.einsum('sk,tkd->tsd',bc,N[tt]).reshape(-1,3)
    uv=np.einsum('sk,tkd->tsd',bc,UV[tt]).reshape(-1,2)
    return p,n,uv
for t0 in range(0,NT,CH):
    p,n,uv=samples(t0,min(NT,t0+CH))
    x,y,z=proj(p)
    xi=np.round(x).astype(int); yi=np.round(y).astype(int)
    ok=(xi>=0)&(xi<W)&(yi>=0)&(yi<H)
    np.maximum.at(zb,(yi[ok],xi[ok]),z[ok].astype(np.float32))
# fill small holes in zbuffer (max filter 3x3)
z2=zb.copy()
for dy in (-1,0,1):
    for dx in (-1,0,1):
        z2=np.maximum(z2,np.roll(np.roll(zb,dy,0),dx,1))
zb=z2
print('zbuffer done')
acc=np.zeros((S*S,3)); cnt=np.zeros(S*S)
VK=1<<22
vox={k:(np.zeros((VK,3)),np.zeros(VK)) for k in (0.006,0.015,0.04,0.1)}
pending=[]
EPS=0.006
for t0 in range(0,NT,CH):
    p,n,uv=samples(t0,min(NT,t0+CH))
    x,y,z=proj(p)
    nr=n@Rm.T
    xi=np.round(x).astype(int); yi=np.round(y).astype(int)
    ok=(xi>=0)&(xi<W)&(yi>=0)&(yi<H)
    vis=np.zeros(len(p),bool)
    vis[ok]=(z[ok]>=zb[yi[ok],xi[ok]]-EPS)&(~bg[yi[ok],xi[ok]])
    vis&=nr[:,2]>0.08
    col=np.zeros((len(p),3))
    col[vis]=img[yi[vis],xi[vis]]
    for vs,(va,vc) in vox.items():
        k=np.floor(p[vis]/vs).astype(np.int64); h=((k[:,0]*73856093)^(k[:,1]*19349663)^(k[:,2]*83492791))%VK
        np.add.at(vc,h,1.0)
        for ch in range(3): va[:,ch]+=np.bincount(h,col[vis][:,ch],VK)
    tx_=np.clip((uv[:,0]*S).astype(int),0,S-1); ty_=np.clip((uv[:,1]*S).astype(int),0,S-1)
    ti=ty_*S+tx_
    w_=np.where(vis,1.0,0.0)
    for ch in range(3): acc[:,ch]+=np.bincount(ti,col[:,ch]*w_,S*S)
    cnt+=np.bincount(ti,w_,S*S)
    pending.append((t0,(~vis)))
    print('chunk',t0,vis.mean().round(3))
# pass 3: hidden samples get colour from nearest visible voxel (finest available)
acc2=np.zeros((S*S,3)); cnt2=np.zeros(S*S)
for t0,hid in pending:
    p,n,uv=samples(t0,min(NT,t0+CH))
    p=p[hid]; uv=uv[hid]
    col=np.full((len(p),3),np.nan)
    for vs in sorted(vox):
        va,vc=vox[vs]
        k=np.floor(p/vs).astype(np.int64); h=((k[:,0]*73856093)^(k[:,1]*19349663)^(k[:,2]*83492791))%VK
        m=np.isnan(col[:,0])&(vc[h]>0)
        col[m]=va[h[m]]/vc[h[m]][:,None]
    col[np.isnan(col[:,0])]=[120,112,98]
    tx_=np.clip((uv[:,0]*S).astype(int),0,S-1); ty_=np.clip((uv[:,1]*S).astype(int),0,S-1)
    ti=ty_*S+tx_
    for ch in range(3): acc2[:,ch]+=np.bincount(ti,col[:,ch],S*S)
    cnt2+=np.bincount(ti,minlength=S*S)
tex=np.zeros((S*S,3)); 
m1=cnt>0; tex[m1]=acc[m1]/cnt[m1][:,None]
m2=(~m1)&(cnt2>0); tex[m2]=acc2[m2]/cnt2[m2][:,None]
filled=m1|m2
print('filled',filled.mean())
tex=tex.reshape(S,S,3); filled=filled.reshape(S,S)
# dilate into gaps
for it in range(16):
    if filled.all(): break
    nb=np.zeros_like(tex); nc=np.zeros((S,S))
    for dy,dx in ((1,0),(-1,0),(0,1),(0,-1)):
        nb+=np.roll(np.roll(tex*filled[...,None],dy,0),dx,1); nc+=np.roll(np.roll(filled,dy,0),dx,1)
    new=(~filled)&(nc>0)
    tex[new]=nb[new]/nc[new][:,None]; filled|=new
Image.fromarray(np.clip(tex,0,255).astype(np.uint8)).save('tex.png')
print('done')
