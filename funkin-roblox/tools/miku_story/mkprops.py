import sys,re,xml.etree.ElementTree as ET
sys.path.insert(0,'/tmp/sm')
from lineart import lineart
from PIL import Image
CH='/home/user/mods/miku_x/miku_fnf_21_mod/assets/shared/images/characters/'
OUT='/mnt/project-files/funkin-source/mods/miku/images/storymenu/props/'
import os;os.makedirs(OUT,exist_ok=True)
def make(src,prefix,name,glow,S=0.5):
    sheet=Image.open(CH+src+'.png').convert('RGBA')
    subs=[s.attrib for s in ET.parse(CH+src+'.xml').getroot() if re.fullmatch(re.escape(prefix)+r'\d{4}',s.get('name'))]
    uniq={};crops=[]
    for a in subs:
        k=(a['x'],a['y'],a['width'],a['height'])
        if k not in uniq:
            x,y,w,h=map(int,k);uniq[k]=len(crops);crops.append(lineart(sheet.crop((x,y,x+w,y+h)),S,glow=glow))
    cols=4;cw=max(c.width for c in crops)+2;chh=max(c.height for c in crops)+2
    rows=(len(crops)+cols-1)//cols;big=Image.new('RGBA',(cols*cw,rows*chh));pos=[]
    for i,c in enumerate(crops):
        px,py=(i%cols)*cw,(i//cols)*chh;big.paste(c,(px,py));pos.append((px,py))
    big.save(OUT+name+'.png')
    lines=['<?xml version="1.0" encoding="utf-8"?>',f'<TextureAtlas imagePath="{name}.png">']
    for a in subs:
        i=uniq[(a['x'],a['y'],a['width'],a['height'])];c=crops[i];px,py=pos[i]
        fx=round(int(a.get('frameX',0))*S);fy=round(int(a.get('frameY',0))*S)
        fw=round(int(a.get('frameWidth',a['width']))*S);fh=round(int(a.get('frameHeight',a['height']))*S)
        lines.append(f'\t<SubTexture name="{a["name"]}" x="{px}" y="{py}" width="{c.width}" height="{c.height}" frameX="{fx}" frameY="{fy}" frameWidth="{fw}" frameHeight="{fh}"/>')
    lines.append('</TextureAtlas>');open(OUT+name+'.xml','w').write('\n'.join(lines)+'\n')
    print(name,len(subs),'frames',len(crops),'unique',big.size)
make('ev_miku_assets','Miku idle dance','miku',False)
make('tricky_miku_assets','Idle','tricky-miku',True)
