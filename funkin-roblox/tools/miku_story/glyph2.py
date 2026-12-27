from PIL import Image, ImageDraw;import numpy as np
SRC={'t':'/home/claude/funkin-assets/funkin-roblox/upload/images/storymenu_titles_%s_1.png',
     'x':'/mnt/project-files/funkin-source/mods/sonicexe/images/storymenu/titles/%s.png','k':'/mnt/project-files/funkin-source/mods/kapi/images/dpz/kapi/storymenu/titles/%s.png'}
def load(f):
    p=(SRC[f[0]]%f[2:]) if f[1:2]==':' else SRC['t']%f
    return Image.open(p).convert('RGBA')
def seam(a,x,w):
    H,W=a.shape;lo,hi=max(0,x-w),min(W-1,x+w)
    if x<=0: return np.zeros(H,int)
    if x>=W: return np.full(H,W,int)
    c=a[:,lo:hi+1].astype(float)+0.01*np.abs(np.arange(lo,hi+1)-x)[None,:]
    D=c.copy();B=np.zeros_like(c,int)
    for y in range(1,H):
        for dx in (-1,0,1):
            pass
        prev=D[y-1];l=np.r_[np.inf,prev[:-1]];r=np.r_[prev[1:],np.inf]
        st=np.stack([l,prev,r]);k=st.argmin(0);D[y]+=st.min(0);B[y]=k-1
    xs=np.zeros(H,int);xi=int(D[-1].argmin())
    for y in range(H-1,-1,-1):
        xs[y]=xi+lo;xi+=B[y,xi] if y>0 else 0
    return xs
SW=5
def cut(f,x0,x1,w=10):
    im=load(f);A=np.asarray(im).copy();a=A[...,3]
    L=seam(a,x0,w);R=seam(a,x1,w)
    X=np.arange(A.shape[1])[None,:]
    m=(X>=L[:,None])&(X<R[:,None])
    from scipy import ndimage
    F=ndimage.binary_fill_holes(a>8)
    Fb=F&m
    edge=Fb&~ndimage.binary_erosion(Fb,iterations=SW)
    Hh,Ww=a.shape;yy=np.arange(Hh)
    hitL=F[yy,np.clip(L,0,Ww-1)]&(L>0);hitR=F[yy,np.clip(R,0,Ww-1)]&(R<Ww)
    hitL=ndimage.binary_dilation(hitL,iterations=SW);hitR=ndimage.binary_dilation(hitR,iterations=SW)
    near=((np.abs(X-L[:,None])<=SW+2)&hitL[:,None])|((np.abs(X-R[:,None])<=SW+2)&hitR[:,None])
    edge&=near
    A[...,3]=np.where(m,np.maximum(a,edge*255),0)
    A[...,:3]=np.where((edge&m)[...,None],255,A[...,:3])
    g=Image.fromarray(A);bb=g.getbbox();return g.crop((bb[0],0,bb[2],im.height))
G={'L':('tutorial',390,443),'E':('week1',144,199),'A':('tutorial',329,390),'R':('tutorial',237,292),
'I':('tutorial',292,328),'N':('majin',236,330),'G':('k:gnw',59,131),'C':('x:chaos',0,58),'O':('tutorial',185,236),
'T':('tutorial',124,183),'U':('tutorial',67,124),'D':('x:badass',180,240),'M':('x:mouse',0,70)}
def word(text,gap=1,space=24):
    gs=[None if ch==' ' else cut(*G[ch]) for ch in text]
    H=max(g.height for g in gs if g);W=sum(space if g is None else g.width+gap for g in gs)
    out=Image.new('RGBA',(W,H));x=0
    for g in gs:
        if g is None: x+=space;continue
        out.alpha_composite(g,(x,(H-g.height)//2));x+=g.width+gap
    return out.crop(out.getbbox())
if __name__=='__main__':
    s=Image.new('RGBA',(13*130,130),(80,0,0,255));dd=ImageDraw.Draw(s)
    for i,(k,v) in enumerate(G.items()):
        g=cut(*v);s.alpha_composite(g,(i*130,20));dd.text((i*130,2),k+str(g.size),fill=(255,255,0))
    s.save('gl.png')
