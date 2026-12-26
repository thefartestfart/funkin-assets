# the first idle frame of a character, at the sprite sheet's own resolution, as an RGBA picture
import re, os
from PIL import Image
REPO = "/home/claude/funkin-assets/funkin-roblox/src/shared"
UP = "/home/user/frl/upload/images/"
def idle_frame(cid):
    d = open(f"{REPO}/Data/CharacterData/{cid}.luau").read()
    asset = re.search(r'assetPath = "([^"]+)"', d).group(1)
    m = re.search(r'name = "idle"', d)
    seg = d[max(0, m.start() - 400): m.start() + 400] if m else d
    pm = re.findall(r'prefix = "([^"]*)"', seg)
    prefix = pm[0] if pm else "idle"
    # the prefix nearest to name = "idle"
    best = None
    for mm in re.finditer(r'prefix = "([^"]*)"', seg):
        dist = abs(mm.start() - (m.start() - max(0, m.start() - 400)) if m else 0)
        if best is None or dist < best[0]:
            best = (dist, mm.group(1))
    prefix = best[1] if best else prefix
    p = f"{REPO}/Atlases/{asset}.luau"
    if not os.path.exists(p):
        return None
    a = open(p).read()
    pages = re.findall(r'\{ key = "([^"]+)", w = (\d+), h = (\d+) \}', a)
    for fm in re.finditer(r'\{ name = "(.*?)", page = (\d+), x = (\d+), y = (\d+), w = (\d+), h = (\d+)', a):
        if fm.group(1).startswith(prefix):
            pg = pages[int(fm.group(2)) - 1][0]
            x, y, w, h = map(int, fm.groups()[2:6])
            im = Image.open(UP + pg + ".png").convert("RGBA")
            return im.crop((x, y, x + w, y + h))
    return None
