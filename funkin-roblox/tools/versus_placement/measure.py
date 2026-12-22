from PIL import Image
import re,sys
d=sys.argv[1]
rows={}
for l in open(d+'/log'):
    if l.startswith('BOX '):
        p=l.split()
        n=int(re.search(r'cb(\d+)',p[4]).group(1))
        kv=dict(x.split('=') for x in p[5:])
        rows[n]=(p[1],p[2],p[3],kv)
for i in sorted(rows):
    im=Image.open(f'{d}/cb{i}.png')
    from PIL import ImageChops; bb=ImageChops.difference(im.convert("RGB"),Image.new("RGB",im.size,(40,40,40))).convert("L").point(lambda v:255 if v>14 else 0).getbbox()
    tag,id_,slot,kv=rows[i]
    sx,sy,z=map(float,kv['cam'].split(','))
    if not bb: print(tag,id_,slot,'EMPTY'); continue
    wl=(bb[0]-640)/z+640+sx; wr=(bb[2]-640)/z+640+sx
    wt=(bb[1]-360)/z+360+sy; wb=(bb[3]-360)/z+360+sy
    edge = bb[0]==0 or bb[1]==0 or bb[2]==1280 or bb[3]==720
    x,y,s=float(kv['x']),float(kv['y']),float(kv['s'])
    print(tag,id_,slot,'world=%.0f,%.0f,%.0f,%.0f w=%.0f h=%.0f rel=%.2f,%.2f,%.2f,%.2f focus=%s,%s'%(wl,wt,wr,wb,wr-wl,wb-wt,(wl-x)/s,(wt-y)/s,(wr-x)/s,(wb-y)/s,kv['fx'],kv['fy']),'EDGE' if edge else '')
