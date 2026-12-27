from PIL import Image;import numpy as np
def lineart(img,scale=0.5,lo=10,hi=18,glow=False):
    c=np.asarray(img.convert('RGBA')).astype(float)
    l=c[...,:3]@np.array([0.299,0.587,0.114])
    a=np.clip((hi-l)/(hi-lo),0,1)*np.clip((c[...,3]-200)/55,0,1)
    if glow:
        from scipy import ndimage
        r,g,b=c[...,0],c[...,1],c[...,2]
        core=(g>200)&(r<200)&(b<200)&(g-r>60)&(c[...,3]>200)
        core=ndimage.binary_opening(core,iterations=1)
        lab,n=ndimage.label(core)
        if n:
            sz=ndimage.sum(core,lab,range(1,n+1));core=lab==(int(sz.argmax())+1)
            core=ndimage.binary_fill_holes(ndimage.binary_closing(core,iterations=3))
            ring=ndimage.binary_dilation(core,iterations=4)&~core
            a=np.maximum(a,ring.astype(float))
    out=np.zeros(c.shape,np.uint8);out[...,3]=(a*255).astype(np.uint8)
    im=Image.fromarray(out)
    if scale!=1: im=im.resize((max(1,round(im.width*scale)),max(1,round(im.height*scale))),Image.LANCZOS)
    return im
if __name__=='__main__':
    a=lineart(Image.open('ev_miku_assets_f0.png'),1);b=lineart(Image.open('tricky_miku_assets_f0.png'),1,glow=True)
    s=Image.new('RGBA',(a.width+b.width+20,max(a.height,b.height)),(249,207,81,255));s.alpha_composite(a,(0,0));s.alpha_composite(b,(a.width+20,0));s.save('la.png')
