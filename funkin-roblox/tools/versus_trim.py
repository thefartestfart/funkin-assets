# For each character, how much of its first idle frame is empty: fractions of the frame's box
# (top, bottom, left, right) where nothing is drawn. Only characters with real empty room are kept.
import sys, os, glob, re
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from versus_frame import idle_frame
REPO = "/home/claude/funkin-assets/funkin-roblox/src/shared"
out = []
for f in sorted(glob.glob(REPO + "/Data/CharacterData/*.luau")):
    cid = os.path.basename(f)[:-5]
    try:
        im = idle_frame(cid)
    except Exception:
        im = None
    if im is None or im.width < 2 or im.height < 2:
        continue
    bb = im.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if not bb:
        continue
    w, h = im.size
    t, b, l, r = bb[1] / h, (h - bb[3]) / h, bb[0] / w, (w - bb[2]) / w
    if max(t, b, l, r) > 0.04:
        out.append((cid, t, b, l, r))
lines = ["-- How much of each character's first idle frame is empty, as fractions of the frame's box",
         "-- (top, bottom, left, right), measured from the pictures by tools/versus_trim.py. Multiplayer",
         "-- uses it to see how tall a character really is.",
         "return {"]
for cid, t, b, l, r in out:
    key = cid if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", cid) else '["%s"]' % cid
    lines.append("\t%s = { %.4f, %.4f, %.4f, %.4f }," % (key, t, b, l, r))
lines.append("}")
open(REPO + "/Versus/Trim.luau", "w").write("\n".join(lines) + "\n")
print(len(out))
for o in out:
    if o[0] in ("senpai", "boy-pixel", "spirit", "boy", "zalgosonic", "sunshinetails"):
        print(o)
