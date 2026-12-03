import sys; sys.path.insert(0,'.')
from glbio import load
import numpy as np
from PIL import Image
P,N,UV,T=load('src.glb')
c=(P.min(0)+P.max(0))/2; P=P-c
img=np.asarray(Image.open('concept.png').convert('RGB')).astype(np.float32)
H,W=img.shape[:2]
DS=4
h,w=H//DS,W//DS
small=np.asarray(Image.open('concept.png').convert('RGB').resize((w,h))).astype(np.float32)
mask=(small.min(2)<235)
print('mask frac',mask.mean())
Ps=P[::3]
def R(yaw,pitch,roll):
    cy,sy=np.cos(yaw),np.sin(yaw); cp,sp=np.cos(pitch),np.sin(pitch); cr,sr=np.cos(roll),np.sin(roll)
    Ry=np.array([[cy,0,sy],[0,1,0],[-sy,0,cy]]); Rx=np.array([[1,0,0],[0,cp,-sp],[0,sp,cp]]); Rz=np.array([[cr,-sr,0],[sr,cr,0],[0,0,1]])
    return Rz@Rx@Ry
def proj(par,Q):
    yaw,pitch,roll,s,tx,ty,persp=par
    q=Q@R(yaw,pitch,roll).T
    f=1.0/(1.0-persp*q[:,2])
    return np.stack([s*q[:,0]*f+tx, -s*q[:,1]*f+ty],1), q[:,2]
def score(par):
    xy,_=proj(par,Ps)
    x=(xy[:,0]/DS).astype(int); y=(xy[:,1]/DS).astype(int)
    ok=(x>=0)&(x<w)&(y>=0)&(y<h)
    m=np.zeros((h,w),bool); m[y[ok],x[ok]]=True
    # close small holes
    m2=m.copy(); m2[1:]|=m[:-1]; m2[:-1]|=m[1:]; m2[:,1:]|=m[:,:-1]; m2[:,:-1]|=m[:,1:]
    out=(~ok).mean()
    inter=(m2&mask).sum(); uni=(m2|mask).sum()
    return inter/uni - out
best=None
rng=np.random.default_rng(0)
for yaw in np.linspace(-0.9,0.9,19):
  for pitch in np.linspace(0.2,0.9,8):
    s=W*0.95/1.9
    par=np.array([yaw,pitch,0.0,s,W/2,H/2,0.0])
    sc=score(par)
    if best is None or sc>best[0]: best=(sc,par)
print('grid',best)
sc,par=best
steps=np.array([0.05,0.05,0.03,20,20,20,0.1])
for it in range(400):
    i=it%7
    for sgn in (1,-1):
        p2=par.copy(); p2[i]+=sgn*steps[i]
        s2=score(p2)
        if s2>sc: sc,par=s2,p2; break
    else:
        if i==6: steps*=0.7
print('final',sc,par.tolist())
np.save('cam.npy',par)
# overlay
xy,_=proj(par,P[::2])
ov=img.copy()
x=xy[:,0].astype(int); y=xy[:,1].astype(int); ok=(x>=0)&(x<W)&(y>=0)&(y<H)
ov[y[ok],x[ok]]=ov[y[ok],x[ok]]*0.5+np.array([255,0,0])*0.5
Image.fromarray(ov.astype(np.uint8)).resize((W//2,H//2)).save('overlay.png')
