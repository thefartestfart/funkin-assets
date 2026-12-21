# builds mainmenu/multiplayer.png + .xml (idle and selected frames) from the bold alphabet
import re, sys
from PIL import Image, ImageFilter, ImageOps, ImageChops
src='/mnt/project-files/funkin-source/assets/images/fonts/'
x=open(src+'bold.xml').read(); sheet=Image.open(src+'bold.png').convert('RGBA')
fr={}
for m in re.finditer(r'<SubTexture ([^>]*)/>',x):
    a=dict(re.findall(r'(\w+)="([^"]*)"',m.group(1)))
    fr[a['name']]=a
def letter(ch,i):
    a=fr['%s%04d'%(ch,i)]
    X,Y,W,H=[int(a[k]) for k in ('x','y','width','height')]
    return sheet.crop((X,Y,X+W,Y+H))
def word(text,i,scale):
    gl=[letter(c,i) for c in text]
    H=max(g.height for g in gl); W=sum(g.width for g in gl)+6*(len(gl)-1)
    im=Image.new('RGBA',(W,H),(0,0,0,0)); xx=0
    for g in gl:
        im.alpha_composite(g,(xx,H-g.height)); xx+=g.width+6
    return im.resize((int(W*scale),int(H*scale)),Image.LANCZOS)
def outlined(im,pad,thick):
    W,H=im.size; base=Image.new('RGBA',(W+pad*2,H+pad*2),(0,0,0,0)); base.alpha_composite(im,(pad,pad))
    a=base.split()[3].filter(ImageFilter.MaxFilter(thick*2+1))
    out=Image.new('RGBA',base.size,(0,0,0,0)); out.putalpha(a)
    black=Image.new('RGBA',base.size,(0,0,0,255)); black.putalpha(a)
    black.alpha_composite(base); return black
frames=[]
for i in range(3):
    w=word('MULTIPLAYER',i,1.45)
    # white letters like the other buttons: keep the black edge, make the fill white
    r,g,b,al=w.split()
    gray=ImageOps.grayscale(w.convert('RGB'))
    white=Image.merge('RGBA',(gray.point(lambda v:255 if v>60 else 0),)*3+(al,))
    frames.append(('idle',outlined(white,10,7)))
for i in range(3):
    w=word('MULTIPLAYER',i,1.7)
    r,g,b,al=w.split()
    gray=ImageOps.grayscale(w.convert('RGB'))
    fill=Image.merge('RGBA',(gray.point(lambda v:255 if v>60 else 0),gray.point(lambda v:225 if v>60 else 0),gray.point(lambda v:90 if v>60 else 0),al))
    frames.append(('selected',outlined(fill,14,9)))
Wmax=max(f.width for _,f in frames); Htot=sum(f.height for _,f in frames)
sheetout=Image.new('RGBA',(Wmax,Htot),(0,0,0,0)); y=0; xml=['<?xml version="1.0" encoding="UTF-8"?>','<TextureAtlas imagePath="multiplayer.png">']
counts={'idle':0,'selected':0}
for kind,f in frames:
    sheetout.alpha_composite(f,(0,y))
    for rep in range(3):
        xml.append('  <SubTexture name="multiplayer %s%04d" x="0" y="%d" width="%d" height="%d"/>'%(kind,counts[kind],y,f.width,f.height)); counts[kind]+=1
    y+=f.height
xml.append('</TextureAtlas>')
out=sys.argv[1]
sheetout.save(out+'/multiplayer.png'); open(out+'/multiplayer.xml','w').write('\n'.join(xml)+'\n')
print(sheetout.size)
