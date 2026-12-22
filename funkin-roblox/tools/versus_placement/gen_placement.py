import re,sys
ref={}; box={}
for l in open(sys.argv[1]):
    p=l.split()
    if len(p)<4 or p[3]=='EMPTY': continue
    tag,cid,slot=p[0],p[1],p[2]
    kv=dict(x.split('=',1) for x in p[3:] if '=' in x)
    w=[float(v) for v in kv['world'].split(',')]
    rel=[float(v) for v in kv['rel'].split(',')]
    fx,fy=[float(v) for v in kv['focus'].split(',')]
    if tag.startswith('REF:'):
        ref.setdefault(tag[4:],{})[slot]=(cid,w,fx,fy)
    else:
        box.setdefault(cid,{})[slot]=rel
PIXEL={'boy-pixel'}
BF_H=394.0
out=['--!strict','-- Where each multiplayer pick stands on each background (made by tools/versus_placement:',
'-- every character was drawn alone and the drawn pixels measured, so empty frame space does not count).',
'--',
'-- REF[stage][slot]: the box the background\'s own character for that side covers (l, t, r, b) and its',
'-- camera point (fx, fy); unit: how big a Boyfriend-sized character is there (pixel school: 0.85).',
'-- BOX[character][slot]: the drawn box at scale 1, relative to the character\'s corner (x, y).',
'','local Placement = {}','','Placement.REF = {']
for st in sorted(s for s in ref if 'boy' in ref[s] and 'dad' in ref[s]):
    b=ref[st]['boy']; d=ref[st]['dad']
    bh=b[1][3]-b[1][1]
    # pixel stages: pixel Boyfriend sets the size; pixel Pico (Harder school) is drawn taller, so those
    # stages take pixel Boyfriend's unit from the plain school
    if b[0] in PIXEL:
        unit = bh/BF_H
    elif b[0] == 'pico-pixel' and 'school' in ref and ref['school']['boy'][0] in PIXEL:
        sb = ref['school']['boy'][1]
        unit = (sb[3]-sb[1])/BF_H
    else:
        unit = 1.0
    out.append('\t%s = {'%st)
    out.append('\t\tunit = %.3f,'%unit)
    for slot,(cid,w,fx,fy) in (('boy',b),('dad',d)):
        out.append('\t\t%s = { l = %.1f, t = %.1f, r = %.1f, b = %.1f, fx = %.1f, fy = %.1f }, -- %s'%(slot,w[0],w[1],w[2],w[3],fx,fy,cid))
    out.append('\t},')
out.append('}')
out.append('')
out.append('Placement.BOX = {')
for cid in box:
    out.append('\t["%s"] = {'%cid)
    for slot in ('boy','dad'):
        r=box[cid][slot]
        out.append('\t\t%s = { l = %.2f, t = %.2f, r = %.2f, b = %.2f },'%(slot,*r))
    out.append('\t},')
out.append('}')
out.append('')
out.append('return Placement')
open(sys.argv[2],'w').write('\n'.join(out)+'\n')
