"""Turns the song tester's frame dumps into pictures.

usage (from the funkin-roblox folder):
    python tools/test/make_pictures.py test-output/<song>

Every <name>.txt that song_test.luau wrote in that folder becomes <name>.png next to it. The
pictures come from upload/images, so it shows exactly the files you would upload. It's a rough
preview: Roblox draws text and some effects a little differently.
"""
import glob
import math
import os
import sys

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(os.path.dirname(HERE))
W, H = 1280, 720


def load_font(size):
    for f in ("DejaVuSansMono.ttf", "consola.ttf", "cour.ttf", "arial.ttf",
              "/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"):
        try:
            return ImageFont.truetype(f, size)
        except OSError:
            pass
    return ImageFont.load_default()


FONT = load_font(28)


def clip_of(r, rects):
    """the rect of the frame that clips this row (a camera panel), if any"""
    name = r[27] if len(r) > 27 else ''
    return rects.get(name) if name else None


def paste(canvas, im, x, y, clip):
    """alpha_composite, cut to the clipping rect"""
    if clip:
        cx0, cy0, cw, ch = clip
        x0, y0 = max(x, round(cx0)), max(y, round(cy0))
        x1, y1 = min(x + im.width, round(cx0 + cw)), min(y + im.height, round(cy0 + ch))
        if x1 <= x0 or y1 <= y0:
            return
        im = im.crop((x0 - x, y0 - y, x1 - x, y1 - y))
        x, y = x0, y0
    if x >= W or y >= H or x + im.width <= 0 or y + im.height <= 0:
        return
    if x < 0 or y < 0:
        im = im.crop((max(0, -x), max(0, -y), im.width, im.height))
        x, y = max(x, 0), max(y, 0)
    canvas.alpha_composite(im, (x, y))


def compose(dump, out, up, ids):
    canvas = Image.new('RGBA',(W,H),(40,40,40,255))
    rows=[l.split('|') for l in open(dump).read().splitlines()]
    items=[]
    keys={}
    for order,r in enumerate(rows):
        cls,name,img,px,py,sx,sy,rw,rh,ox,oy,z,tr,rot,ax,ay,parent,pz=r[:18]
        zi=int(float(z)) if z!='nil' else 0
        base=keys.get(parent,()) if parent not in ('State','Screen','Funkin') else ()
        k=base+((zi,order),)
        keys[name]=k
        items.append((k,order,r))
    items.sort(key=lambda t:t[0])
    items=[(0,0,o,r) for k,o,r in items]
    cache={}
    rects={}
    prect={}  # row order -> the rect of the latest frame before it with its parent's name
    for i,r in enumerate(rows):
        if r[16] in rects: prect[i]=rects[r[16]]
        if r[0]=='Frame' and r[1] not in ('Backdrop','Screen','State') and (r[16] in ('State','Screen','Funkin','Backdrop') or r[16] in rects):
            bx0,by0,bw0,bh0=rects.get(r[16],(0,0,W,H))
            o=(r[22:26]+['0','0','0','0'])[:4]; o=[float(v) if v not in ('nil','') else 0 for v in o]
            ww=float(r[5])*bw0+o[2]; hh=float(r[6])*bh0+o[3]
            rects[r[1]]=(bx0+float(r[3])*bw0+o[0]-float(r[14])*ww, by0+float(r[4])*bh0+o[1]-float(r[15])*hh, ww, hh)
    for pz,z,order_,r in items:
        cls,name,img,px,py,sx,sy,rw,rh,ox,oy,z,tr,rot,ax,ay,parent,pz=r[:18]
        extra=r[18:]+['nil','','','nil']
        col,text,talign,ttr=extra[0],extra[1],extra[2],extra[3]
        if cls=='TextLabel':
            if parent not in ('State','Screen','Funkin','Backdrop') and parent not in rects:
                continue  # hidden parent
            font=FONT
            d=ImageDraw.Draw(canvas)
            txt=text.replace('\\n','\n')
            rgb=tuple(int(float(v)) for v in col.split(',')) if col!='nil' else (255,255,255)
            a=255 if ttr in ('nil','') else round(255*(1-float(ttr)))
            if a<=0: continue
            bb=d.multiline_textbbox((0,0),txt,font=font,align='center' if 'Center' in talign else ('right' if 'Right' in talign else 'left'))
            tw=bb[2]-bb[0]
            bx,by,bw,bh=prect.get(order_,(0,0,W,H)) if parent not in ('State','Screen','Funkin') else (0,0,W,H)
            lw=float(sx)*bw
            x=bx+float(px)*bw-float(ax)*tw
            if 'Right' in talign and lw>tw: x+=lw-tw
            d.multiline_text((x,by+float(py)*bh),txt,font=font,fill=rgb+(a,),align='center' if 'Center' in talign else ('right' if 'Right' in talign else 'left'))
            continue
        px,py,sx,sy=map(float,(px,py,sx,sy)); ax,ay=float(ax),float(ay)
        oo=(r[22:27]+['0','0','0','0','nil'])[:5]; pox,poy,sox,soy=[float(v) if v not in ('nil','') else 0 for v in oo[:4]]; icol=oo[4]
        tr=0 if tr=='nil' else float(tr)
        bx,by,bw,bh=0,0,W,H
        if parent not in ('State','Screen','Funkin','Backdrop') and parent not in rects:
            continue  # its parent is hidden, so Roblox hides it too
        if name.startswith('Transition'):
            continue
        if order_ in prect and parent!=name:
            bx,by,bw,bh=prect[order_]
        elif parent not in ('State','Screen','Funkin','Backdrop','Game','HUD'):
            continue  # its parent frame isn't drawn before it (a hidden one with the same name)
        w,h=sx*bw+sox,sy*bh+soy
        px+=pox/bw if bw else 0; py+=poy/bh if bh else 0
        if w<1 or h<1: continue
        if cls=='Frame' and name in ('Background','BgFlash') and tr<1:
            top,bot=((254,204,92),(253,192,92)) if name=='Background' else ((255,241,166),(255,241,190))
            im=Image.new('RGBA',(round(w),round(h)))
            for yy in range(round(h)):
                f=yy/max(1,round(h)-1); c=tuple(round(top[i]+(bot[i]-top[i])*f) for i in range(3))
                im.paste(c+(round(255*(1-tr)),),(0,yy,round(w),yy+1))
            canvas.alpha_composite(im,(round(bx+px*bw-ax*w),round(by+py*bh-ay*h)))
            continue
        if cls=='Frame':
            if tr<1 and (name in ('TitleBG','BlackScreen') or col!='nil') and name not in ('Backdrop','Screen','State','ScreenFx') or (name=='ScreenFx' and tr<1):
                rgb=tuple(int(float(v)) for v in col.split(',')) if col!='nil' else (0,0,0)
                im=Image.new('RGBA',(round(w),round(h)),rgb+(round(255*(1-tr)),))
                paste(canvas,im,round(bx+px*bw-ax*w),round(by+py*bh-ay*h),clip_of(r,rects))
            continue
        key=ids.get(img.replace('rbxassetid://',''))
        if not key: continue
        if key not in cache: cache[key]=Image.open(up+key+('.png' if os.path.exists(up+key+'.png') else '.jpg')).convert('RGBA')
        src=cache[key]
        if rw!='nil' and float(rw)!=0:
            fx,fy=float(rw)<0,float(rh)<0
            x0,x1=sorted((float(ox),float(ox)+float(rw))); y0,y1=sorted((float(oy),float(oy)+float(rh)))
            src=src.crop((int(x0),int(y0),int(x1),int(y1)))
            if fx: src=src.transpose(Image.FLIP_LEFT_RIGHT)
            if fy: src=src.transpose(Image.FLIP_TOP_BOTTOM)
        sw,sh=round(abs(w)),round(abs(h))
        im=src.resize((sw,sh),Image.LANCZOS)
        if icol not in ('nil','','255,255,255'):
            cr,cg,cb=(int(float(v)) for v in icol.split(','))
            rr,gg,bb_,aa=im.split()
            rr=rr.point(lambda v:v*cr//255); gg=gg.point(lambda v:v*cg//255); bb_=bb_.point(lambda v:v*cb//255)
            im=Image.merge('RGBA',(rr,gg,bb_,aa))
        if tr>0:
            a=im.getchannel('A').point(lambda v:int(v*(1-tr))); im.putalpha(a)
        cx=bx+px*bw-ax*w+w/2; cy=by+py*bh-ay*h+h/2
        if float(rot)!=0:
            im=im.rotate(-float(rot),expand=True,resample=Image.BICUBIC)
        paste(canvas,im,round(cx-im.width/2),round(cy-im.height/2),clip_of(r,rects))
    canvas.convert('RGB').save(out)


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else "test-output"
    up = os.path.join(PROJECT, "upload", "images") + os.sep
    idmap = os.path.join(folder, "idmap.txt")
    if not os.path.isfile(idmap):
        sys.exit(f"no idmap.txt in {folder}: run song_test.luau into that folder first")
    ids = dict(l.rstrip("\n").split(None, 1) for l in open(idmap) if l.strip())
    made = 0
    for dump in sorted(glob.glob(os.path.join(folder, "*.txt"))):
        if os.path.basename(dump) in ("idmap.txt", "log.txt"):
            continue
        out = dump[:-4] + ".png"
        compose(dump, out, up, ids)
        print("made", out)
        made += 1
    if not made:
        print("no frame dumps found in", folder)


if __name__ == "__main__":
    main()
