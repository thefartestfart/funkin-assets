"""Turns songs of "Vs Sonic.exe Unofficial" (a Psych Engine 1.0 build with its own engine changes) into a
V-Slice style mod folder the port's build reads.

usage: python3 -I unoff_convert.py <the game's folder (unofficial-windows-hotfix4b)> <resources folder> <output folder>

The game keeps all its data (charts, characters, stage and event scripts) inside "Vs Sonic.exe"; the
resources folder is what tools/unoff_resmap.py took out of it (contents_<folder>_<path> files). The
pictures and the music are in the game's folders (contents/<FOLDER>/images, songs).

Each song gets its own id (<song>-unofficial) so it sits next to the Rerun port's song of the same name.
Characters end in -unoff, the stages are <stage>Unoff, and the pictures go under images/unoff.

What is converted here (the rest of each song's scripts is rewritten by hand in
src/shared/States/Play/Unofficial.luau, which reads the chart's UnoffEvent events):
  - the chart (Psych 1.0: lanes 0-3 are the player's), its note kinds (Static, Phantom, Ring, Alt
    Animation, No Animation, Hey!) and the engine's own events
  - the camera: this engine points it at fixed spots from data/<song>/camerasettings.json (BFx, DADx,
    MiddleX...), not at the characters; each section's spot becomes a FocusCamera event, cameracenter
    and Set customCamera Position change them
  - the stages: the picture lists at the top of each stage script, and the stage changes (TT's
    tripletroublebgchange, YCR's stageMode) as extra stages with ChangeStage events
  - the characters, Sparrow sheets and Animate atlases (frame labels or symbols)
"""
import ast
import json
import math
import os
import re
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

GAME, RES, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
SM = os.path.join(GAME, "contents", "STORY MODE")
IMG_ROOTS = [os.path.join(SM, "images"), os.path.join(GAME, "assets", "shared", "images")]
MODKEY = "story_mode"  # the folder the songs being converted come from (its resource name prefix)


# songs whose music and vocals stay separate files (the rest are mixed into one, the user's choice)
SEPARATE_VOCALS = {"triple-trouble-unofficial"}

def script_pic(path, name, atlas=False, folder=None):
    """a picture (or Sparrow sheet) a song's own script shows, from the current folder's images (or
    another folder's), as images/unoff/script/<name> (UnofficialScripts.luau draws it)"""
    src = os.path.join(GAME, "contents", folder, "images", path) if folder else os.path.join(SM, "images", path)
    dst = os.path.join(OUT, "images", "unoff", "script", name)
    to_png(OVERRIDES.get(path) or (src + ".webp"), dst + ".png")
    key = os.path.relpath(src, os.path.join(GAME, "contents")).replace(os.sep, "/")
    t = None if atlas else TRIMS.get(key)
    if t and Image.open(src + ".webp").size != (round(float(t[4])), round(float(t[5]))):
        t = None
    if t:
        # (image_trims.json: put the cut picture back into its full size, so the script's numbers fit)
        f = float(t[6]) if len(t) > 6 else 1.0
        im = Image.open(dst + ".png").convert("RGBA")
        full = Image.new("RGBA", (round(float(t[2]) / f), round(float(t[3]) / f)), (0, 0, 0, 0))
        full.paste(im, (round(float(t[0]) / f), round(float(t[1]) / f)))
        full.save(dst + ".png")
        if f != 1:
            print("!! script picture made smaller by the game, draw it", f, "times bigger:", name)
    if atlas:
        shutil.copyfile(src + ".xml", dst + ".xml")


def use_folder(name):
    """convert songs of another folder of the game (contents/<name>)"""
    global SM, MODKEY
    SM = os.path.join(GAME, "contents", name)
    MODKEY = re.sub(r"[ \-]", "_", name.lower())
    IMG_ROOTS[0] = os.path.join(SM, "images")
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_assets as B  # noqa: E402  (its Animate atlas readers)
from PIL import Image  # noqa: E402

# the user's censored pictures (blood painted black), by the picture's path in the mod
OVERRIDES = {}
ov_file = os.path.join(HERE, "unoff_overrides.json")
if os.path.isfile(ov_file):
    OVERRIDES = json.load(open(ov_file, encoding="utf-8"))


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def res(rel):
    """a resource file by its path in the mod (e.g. story_mode/data/too_slow/too_slow.json)"""
    name = "contents_" + re.sub(r"[ /\-\.]", "_", rel.rsplit(".", 1)[0]).lower() + "." + rel.rsplit(".", 1)[1]
    p = os.path.join(RES, name)
    return p if os.path.isfile(p) else None


def save(rel, data):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1, ensure_ascii=False)


def find_image(path):
    for root in IMG_ROOTS:
        for ext in (".webp", ".png"):
            p = os.path.join(root, path + ext)
            if os.path.isfile(p):
                return p
    return None


def find_atlas(path):
    for root in IMG_ROOTS:
        p = os.path.join(root, path)
        if os.path.isdir(p):
            return p
    return None


def to_png(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    Image.open(src).convert("RGBA").save(dst)


COPIED = {}


def clean_rel(path):
    """the picture's name in the port: spaces to _, and bf / gf in names as boy / girl"""
    sub = "" if MODKEY == "story_mode" else MODKEY.replace("_", "") + "/"
    rel = "unoff/" + sub + path.replace(" ", "_")
    return re.sub(r"(?<![a-z])gf", "girl", re.sub(r"(?<![a-z])bf", "boy", rel))


# data/image_trims.json: the game ships its pictures cut down to what they draw (and some made smaller):
# [x, y, full width, full height, cut width, cut height, (how much smaller)], by folder and path. Its
# Paths.image puts the cut picture back where it sits in the full one, so the scripts' numbers are for
# the full picture: the port moves each picture by its cut-off corner (and draws a smaller one bigger)
TRIMS = {}
for _cand in (os.path.join(RES, "contents_shared_data_image_trims.json"),):
    if os.path.isfile(_cand):
        TRIMS = load(_cand)


def trim_of(path):
    """(x, y, full w, full h, factor) of a picture's cut, or None"""
    src = OVERRIDES.get(path) and find_image(path) or find_image(path)
    if not src:
        return None
    rel = os.path.relpath(os.path.splitext(src)[0], os.path.join(GAME, "contents")).replace(os.sep, "/")
    t = TRIMS.get(rel)
    if not t:
        return None
    # (only when the picture is the cut one the list was made for: a few were swapped since, like the
    # Gotta Go ring, now half as big and drawn as it is, as the user's video shows)
    if Image.open(src).size != (round(float(t[4])), round(float(t[5]))):
        return None
    return (float(t[0]), float(t[1]), float(t[2]), float(t[3]), float(t[6]) if len(t) > 6 else 1.0)


def copy_image(path, sparrow=False):
    """the picture (and its .xml) under images/unoff; gives (asset path, width, height)"""
    if (MODKEY, path) in COPIED:
        return COPIED[(MODKEY, path)]
    src = OVERRIDES.get(path) or find_image(path)
    if not src:
        print("!! missing picture", path)
        COPIED[(MODKEY, path)] = (None, 0, 0)
        return COPIED[(MODKEY, path)]
    rel = clean_rel(path)
    to_png(src, os.path.join(OUT, "images", rel + ".png"))
    if sparrow:
        xml = os.path.splitext(find_image(path))[0] + ".xml"
        if os.path.isfile(xml):
            txt = open(xml, encoding="utf-8-sig").read().replace(".webp", ".png")
            with open(os.path.join(OUT, "images", rel + ".xml"), "w", encoding="utf-8") as f:
                f.write(txt)
        else:
            print("!! missing sheet", path + ".xml")
    w, h = Image.open(src).size
    COPIED[(MODKEY, path)] = (rel, w, h)
    return COPIED[(MODKEY, path)]


def copy_atlas(path):
    """an Animate atlas folder: Animation.json and spritemaps (from the program's resources when the
    folder only holds the pictures)"""
    folder = find_atlas(path)
    rel = clean_rel(path)
    dst = os.path.join(OUT, "images", rel)
    os.makedirs(dst, exist_ok=True)
    key = re.sub(r"[ /\-\.]", "_", path).lower()
    anim = os.path.join(folder, "Animation.json")
    if not os.path.isfile(anim):
        anim = os.path.join(RES, f"contents_{MODKEY}_images_{key}_animation.json")
    shutil.copyfile(anim, os.path.join(dst, "Animation.json"))
    i = 1
    while True:
        pic = OVERRIDES.get(f"{path}/spritemap{i}") or os.path.join(folder, f"spritemap{i}.webp")
        if not os.path.isfile(pic):
            pic = os.path.join(folder, f"spritemap{i}.png")
        if not os.path.isfile(pic):
            break
        sm = os.path.join(folder, f"spritemap{i}.json")
        if not os.path.isfile(sm):
            sm = os.path.join(RES, f"contents_{MODKEY}_images_{key}_spritemap{i}.json")
        data = load(sm)
        data.setdefault("meta", {})["image"] = f"spritemap{i}.png"
        with open(os.path.join(dst, f"spritemap{i}.json"), "w", encoding="utf-8") as f:
            json.dump(data, f)
        to_png(pic, os.path.join(dst, f"spritemap{i}.png"))
        i += 1
    return rel, dst


def atlas_info(dst):
    """(labels on the main timeline, the main timeline's whole box (x0, y0, w, h), symbol names)"""
    anim = B.shorten_keys(load(os.path.join(dst, "Animation.json")))  # (M3D matrices as MX, like the build reads them)
    sizes = {}
    for fn in os.listdir(dst):
        if fn.startswith("spritemap") and fn.endswith(".json"):
            for sp in (x["SPRITE"] for x in load(os.path.join(dst, fn))["ATLAS"]["SPRITES"]):
                sizes[sp["name"]] = (sp["h"], sp["w"]) if sp.get("rotated") else (sp["w"], sp["h"])
    symbols = {x["SN"]: x for x in anim.get("SD", {}).get("S", [])}
    labels = set()
    for layer in anim["AN"]["TL"].get("L", []):
        for fr in layer.get("FR", []):
            if fr.get("N"):
                labels.add(fr["N"])

    def box(tl, frames=None):
        x0 = y0 = math.inf
        x1 = y1 = -math.inf
        for i in (frames if frames is not None else range(B.timeline_length(tl))):
            pieces = []
            B.flatten_timeline(tl, i, symbols, [1, 0, 0, 1, 0, 0], 1.0, (1.0, 1.0, 1.0), pieces, set())
            for name, m, *_ in pieces:
                if name not in sizes:
                    continue
                w, h = sizes[name]
                for px, py in ((0, 0), (w, 0), (0, h), (w, h)):
                    x, y = m[0] * px + m[2] * py + m[4], m[1] * px + m[3] * py + m[5]
                    x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
        if x0 == math.inf:
            return 0, 0, 0, 0
        return x0, y0, x1 - x0, y1 - y0

    spans = {}
    for layer in anim["AN"]["TL"].get("L", []):
        for fr in layer.get("FR", []):
            if fr.get("N"):
                spans[fr["N"]] = range(fr["I"], fr["I"] + fr["DU"])
    return labels, box(anim["AN"]["TL"]), symbols, box, spans, anim["AN"]["TL"]


def first_frame(xml_path, prefix):
    root = ET.parse(xml_path).getroot()
    for st in root.iter("SubTexture"):
        if st.get("name", "").startswith(prefix):
            w, h = int(float(st.get("width"))), int(float(st.get("height")))
            return int(float(st.get("frameWidth", w))), int(float(st.get("frameHeight", h)))
    st = next(root.iter("SubTexture"))
    w, h = int(float(st.get("width"))), int(float(st.get("height")))
    return int(float(st.get("frameWidth", w))), int(float(st.get("frameHeight", h)))


# ------------------------------------------------------------------ characters
NAME_FIX = {"bf": "boy", "gf": "girl", "boyfriend": "boy", "girlfriend": "girl"}


def char_id(psych):
    words = re.split(r"[ \-\.]+", psych.lower())
    words = [re.sub(r"^bf", "boy", re.sub(r"^gf", "girl", w)) for w in words]
    return "-".join(NAME_FIX.get(w, w) for w in words if w).replace("boygf", "boygirl") + "-unoff"


def char_json(psych):
    p = res(f"{MODKEY}/characters/{psych}.json")
    if not p:
        p = os.path.join(GAME, "assets", "shared", "characters", psych + ".json")
    if not os.path.isfile(p):
        # Psych loads its default character (bf) for a name with no file (Yourself's opponent)
        p = os.path.join(GAME, "assets", "shared", "characters", "bf.json")
    return load(p)


ICONS = {}


def icon_of(name):
    if name in ICONS:
        return ICONS[name]
    for path in (f"icons/{name}", f"icons/icon-{name}"):
        src = find_image(path)
        if src:
            short = re.sub(r"[^a-z0-9]", "", name.lower())
            short = re.sub(r"^icon", "", short).replace("bf", "boy").replace("gf", "girl")
            to_png(src, os.path.join(OUT, "images", "icons", f"icon-unoff{short}.png"))
            ICONS[name] = "unoff" + short
            return ICONS[name]
    ICONS[name] = {"bf": "boy", "gf": "girl"}.get(name, name)
    return ICONS[name]


CHAR_DONE = {}
SCALE_OVERRIDE = {"bfpixel": 4, "sonic.exe 2 p": 4, "gf pixel yrc": 4}


# Girls the user asked to have gone (never converted, so nothing of them is built or uploaded)
REMOVED_CHARS = {"gf-exe"}


def convert_char(psych, player=False):
    if psych in REMOVED_CHARS:
        return ""
    cid = char_id(psych)
    if cid in CHAR_DONE:
        return cid
    c = char_json(psych)
    # (YCR's PixelMode: scale.set(4, 4) on the pixel characters with no updateHitbox, which Psych draws
    # the same way as a character made at that scale)
    scale = SCALE_OVERRIDE.get(psych, c.get("scale", 1))
    pos = c.get("position", [0, 0])
    img = c["image"]
    atlas = find_atlas(img) is not None and find_image(img) is None
    anims_in = c["animations"]
    idle = next((a for a in anims_in if a["anim"] in ("idle", "danceLeft", "danceRight")), anims_in[0])
    shifts = None
    if atlas:
        rel, dst = copy_atlas(img)
        labels, (bx, by, fw, fh), symbols, box, spans, main_tl = atlas_info(dst)
        # names like "bf/idle" or "bf/misses/bf/missleft" are the symbol's folder path in the FLA; the
        # exported library keeps the symbol's own name ("idle"), which is what flixel-animate finds
        def short(n):
            if n in symbols or n in labels or "/" not in n:
                return n
            last = n.split("/")[-1]
            return last if last in symbols else n
        anims_in = [dict(a, name=short(a["name"])) for a in anims_in]
        idle = next((a for a in anims_in if a["anim"] in ("idle", "danceLeft", "danceRight")), anims_in[0])
        whole = (bx, by, fw, fh)  # the main timeline's box: the port's frame box (Animate bounds)
        ix, iy = bx, by
        # flixel-animate's addBySymbol (what the mod's Character calls) plays a symbol of that name when the
        # library has one and only falls back to a frame label when it hasn't: bfUnofficial has both, and
        # its labels are one-frame keys in front of the frames that animate, so they played as still poses
        use_labels = all(a["name"] in labels for a in anims_in) and not all(a["name"] in symbols for a in anims_in)
        if not use_labels and not all(a["name"] in symbols for a in anims_in):
            use_labels = all(a["name"] in labels for a in anims_in)
        if use_labels and idle["name"] in spans:
            # (the box of the idle's own frames: the pose it is made with)
            ix, iy, fw, fh = box(main_tl, spans[idle["name"]])
        if not use_labels:
            # symbols played on their own: each is drawn from its own box's corner in the port
            shifts = {}
            for a in anims_in:
                if a["name"] in symbols:
                    b = box(symbols[a["name"]]["TL"])
                    shifts[a["name"]] = (b[0], b[1])
            b = box(symbols[idle["name"]]["TL"]) if idle["name"] in symbols else (0, 0, fw, fh)
            ix, iy, fw, fh = b
        # The mod draws atlas characters with flixel-animate (the exe names animate.FlxAnimate): each
        # animation from its own timeline's box corner, at x - offset, scaled about the origin that
        # updateHitbox gave the character at load, the middle of the main timeline's box (whole). The port
        # stands the character by that same whole box (feet at width / 2, height), adds the global offset
        # once when placing and once more, scaled, when drawing, and draws each animation from its own
        # box's corner too, so: (x + whole w / 2 * (1 - s)) - (pos - w * s / 2) = g * (1 + s).
        # (The old sum used the idle pose's own box, which put Faker, whose atlas holds every pose side by
        # side in a 5000 pixel box, far below his spot.)
        gx = (pos[0] + whole[2] / 2) / (1 + scale)
        gy = pos[1] / (1 + scale) + whole[3] / 2
        mid_x, mid_y = pos[0], pos[1]
    else:
        rel, _, _ = copy_image(img, sparrow=True)
        xml = os.path.join(OUT, "images", rel + ".xml")
        fw0, fh0 = first_frame(xml, "")
        fwi, fhi = first_frame(xml, idle["name"])
        gx = (pos[0] + fw0 * (1 - scale) / 2 + fwi * scale / 2) / (1 + scale)
        gy = (pos[1] + fh0 * (1 - scale) / 2 + fhi * scale) / (1 + scale)
        fw, fh = fwi, fhi
        mid_x, mid_y = pos[0] + fw * scale / 2, pos[1] + fh * scale / 2
    cam = c.get("camera_position", [0, 0])
    focus_x = mid_x - 100 - cam[0] if player else mid_x + 150 + cam[0]
    focus_y = mid_y - 100 + cam[1]
    names = {a["anim"] for a in anims_in}
    alternates = "danceLeft" in names and "danceRight" in names
    anims = []
    for a in anims_in:
        if a["anim"] == "danceLeft" and not alternates:
            continue
        off = a.get("offsets", [0, 0])
        e = {"name": a["anim"], "prefix": a["name"], "offsets": [off[0] / scale, off[1] / scale],
             "frameRate": a.get("fps", 24), "looped": bool(a.get("loop"))}
        if a.get("indices"):
            e["frameIndices"] = a["indices"]
        if shifts is not None:
            # (flixel-animate draws each symbol from its own box's corner, as the port does, so the mod's
            # offsets stand as they are; shifting them by the boxes' difference made poses jump)
            e["animType"] = "symbol"
        anims.append(e)
    data = {
        "version": "1.0.0", "name": cid, "renderType": "animateatlas" if atlas else "sparrow",
        "assetPath": f"shared:{rel}", "scale": scale, "flipX": bool(c.get("flip_x")),
        "offsets": [gx, gy],
        "cameraOffsets": [focus_x - gx, focus_y - gy + (fh * scale / 2 if not atlas else 0)],
        "danceEvery": 1 if alternates else 2,
        "singTime": c.get("sing_duration", 4), "healthIcon": {"id": icon_of(c.get("healthicon", "face"))},
        "animations": anims, "holdStyle": "psych"}
    if c.get("no_antialiasing"):
        data["isPixel"] = True
    if player:
        data["death"] = {"cameraOffsets": [0, 0]}
    save(f"data/characters/{cid}.json", data)
    CHAR_DONE[cid] = c
    return cid


# ------------------------------------------------------------------ stage scripts
def hx_array(text, var):
    """the list literal assigned to `var` in a Haxe or Lua stage script, as Python dicts"""
    m = re.search(r"(?:var|local|final)\s+" + re.escape(var) + r"\b[^=]*=\s*", text)
    if not m:
        raise SystemExit(f"no {var} in the stage script")
    i = m.end()
    opener = text[i]
    depth, j = 0, i
    while True:
        ch = text[j]
        if ch in "[{":
            depth += 1
        elif ch in "]}":
            depth -= 1
            if depth == 0:
                break
        j += 1
    body = text[i:j + 1]
    body = re.sub(r"//[^\n]*|--[^\n]*", "", body)
    body = re.sub(r"getProperty\([^)]*\)\s*\+?\s*", "", body)
    if "=" in body and opener == "{":
        # Lua: { {k = v}, ... } -> [ {"k": v}, ... ]
        body = re.sub(r"(\w+)\s*=(?!=)", r'"\1":', body)
        body = "[" + body[1:-1] + "]"
    else:
        body = re.sub(r"(?<=[{,\s])(\w+)\s*:", r'"\1":', body)
    body = re.sub(r"\btrue\b", "True", body)
    body = re.sub(r"\bfalse\b", "False", body)
    body = re.sub(r"\bnull\b", "None", body)
    body = re.sub(r"\}\s*\n\s*\{", "},{", body)
    # simple sums inside lists (position: [-1050 + 250, -450])
    num = r"-?\d+(?:\.\d+)?"
    while True:
        b2 = re.sub(rf"(?<![\w.])({num})\s*([+\-*/])\s*(\d+(?:\.\d+)?)(?![\w.])",
                    lambda m: repr(eval(m.group(0))), body, count=1)
        if b2 == body:
            break
        body = b2
    return ast.literal_eval(body)


def atlas_sparrow(path, anims, max_frames=36, scale=1.0, budget=20_000_000):
    """an Animate atlas stage prop drawn as a Sparrow sheet: anims = [(name, symbol or label, fps, loop)].
    Each frame is drawn from the spritemaps (pieces placed by their matrices) and cut to its own box;
    frameX/frameY keep them in one shared box. Returns (rel, sparrow anim list, shared box x0, y0)."""
    arel, dst = copy_atlas(path)
    labels, _, symbols, box, spans, main = atlas_info(dst)
    sheets, pieces_of = {}, {}
    for fn in sorted(os.listdir(dst)):
        if fn.startswith("spritemap") and fn.endswith(".json"):
            img = Image.open(os.path.join(dst, fn[:-5] + ".png")).convert("RGBA")
            for sp in (x["SPRITE"] for x in load(os.path.join(dst, fn))["ATLAS"]["SPRITES"]):
                crop = img.crop((sp["x"], sp["y"], sp["x"] + sp["w"], sp["y"] + sp["h"]))
                if sp.get("rotated"):
                    crop = crop.rotate(90, expand=True)
                pieces_of[sp["name"]] = crop
    frames = []  # (name, image, x0, y0)
    out_anims = []
    for name, sym, fps, loop in anims:
        if sym in spans:
            tl, idxs = main, list(spans[sym])
        else:
            tl = symbols[sym]["TL"]
            idxs = list(range(max(1, B.timeline_length(tl))))
        step = max(1, math.ceil(len(idxs) / max_frames))
        idxs = idxs[::step]
        for k, i in enumerate(idxs):
            pcs = []
            B.flatten_timeline(tl, i, symbols, [scale, 0, 0, scale, 0, 0], 1.0, (1.0, 1.0, 1.0), pcs, set())
            x0 = y0 = math.inf
            x1 = y1 = -math.inf
            for pn, m, *_ in pcs:
                if pn not in pieces_of:
                    continue
                w, h = pieces_of[pn].size
                for px, py in ((0, 0), (w, 0), (0, h), (w, h)):
                    x, y = m[0] * px + m[2] * py + m[4], m[1] * px + m[3] * py + m[5]
                    x0, y0, x1, y1 = min(x0, x), min(y0, y), max(x1, x), max(y1, y)
            if x0 == math.inf:
                continue
            x0, y0 = math.floor(x0), math.floor(y0)
            canvas = Image.new("RGBA", (max(1, math.ceil(x1) - x0), max(1, math.ceil(y1) - y0)))
            for pn, m, a, *_ in pcs:
                pic = pieces_of.get(pn)
                if pic is None:
                    continue
                # inverse of [m0 m2 m4; m1 m3 m5] shifted by the box corner
                det = m[0] * m[3] - m[1] * m[2]
                if abs(det) < 1e-9:
                    continue
                ia, ib, ic, id_ = m[3] / det, -m[2] / det, -m[1] / det, m[0] / det
                tx, ty = m[4] - x0, m[5] - y0
                layer = pic.transform(canvas.size, Image.AFFINE,
                                      (ia, ib, -(ia * tx + ib * ty), ic, id_, -(ic * tx + id_ * ty)),
                                      resample=Image.BILINEAR)
                if a < 1:
                    layer.putalpha(layer.getchannel("A").point(lambda v, a=a: int(v * a)))
                canvas.alpha_composite(layer)
            bb = canvas.getbbox()
            if not bb:
                continue
            canvas = canvas.crop(bb)
            frames.append((f"{name}{k:04d}", canvas, x0 + bb[0], y0 + bb[1]))
            if sum(f[1].width * f[1].height for f in frames) > budget:
                shutil.rmtree(dst, ignore_errors=True)
                return None, "big", 0, 0
        out_anims.append({"name": name, "prefix": name, "fps": fps / step,
                          "loop": loop})
    if not frames:
        return None, [], 0, 0
    if sum(f[1].width * f[1].height for f in frames) > budget:
        return None, "big", 0, 0
    ux0 = min(f[2] for f in frames)
    uy0 = min(f[3] for f in frames)
    uw = max(f[2] + f[1].width for f in frames) - ux0
    uh = max(f[3] + f[1].height for f in frames) - uy0
    # shelf pack, 4096 wide at most
    width = min(4096, max(max(f[1].width for f in frames), int(math.sqrt(sum(f[1].width * f[1].height for f in frames)) * 1.2)))
    x = y = row = 0
    places = []
    for f in frames:
        w, h = f[1].size
        if x + w > width:
            x, y, row = 0, y + row + 2, 0
        places.append((x, y))
        x += w + 2
        row = max(row, h)
    sheet = Image.new("RGBA", (width, y + row))
    xml = ['<?xml version="1.0" encoding="utf-8"?>', '<TextureAtlas imagePath="sheet.png">']
    for (n, im, fx, fy), (px, py) in zip(frames, places):
        sheet.paste(im, (px, py))
        xml.append(f'<SubTexture name="{n}" x="{px}" y="{py}" width="{im.width}" height="{im.height}" '
                   f'frameX="{-(fx - ux0)}" frameY="{-(fy - uy0)}" frameWidth="{uw}" frameHeight="{uh}"/>')
    xml.append("</TextureAtlas>")
    rel = arel.rstrip("/") + "_sheet"
    os.makedirs(os.path.dirname(os.path.join(OUT, "images", rel)), exist_ok=True)
    sheet.save(os.path.join(OUT, "images", rel + ".png"))
    with open(os.path.join(OUT, "images", rel + ".xml"), "w", encoding="utf-8") as f:
        f.write("\n".join(xml))
    shutil.rmtree(dst, ignore_errors=True)
    return rel, out_anims, ux0, uy0


def make_prop(sp, z, prefix="p", flip=False, visible=None):
    """one picture of a stage script: { path, position | x/y, scale, scroll, animation, alpha... }"""
    path = sp.get("path")
    if sp.get("isAtlas"):
        # an Animate atlas prop (BackgroundSprite isAtlas): drawn as a Sparrow sheet
        anims = [(a["name"], a.get("prefix") or a["name"], a.get("fps", 24), bool(a.get("looped", a.get("loop", False))))
                 for a in sp.get("animation") or []]
        sc = sp.get("scale") or [1, 1]
        sx, sy = (sc[0], sc[1]) if isinstance(sc, list) else (sc, sc)
        r = 1.0
        rel, anims_out, ux0, uy0 = atlas_sparrow(path, anims)
        if anims_out == "big":
                # too big for Roblox (Hedge's hill): only its starting animation, fewer frames, half size
                keep = [a for a in anims if a[0] == (sp.get("start") or anims[-1][0])]
                r = 0.5
                rel, anims_out, ux0, uy0 = atlas_sparrow(path, keep, max_frames=12, scale=r)
        if not rel:
            return None
        ux0, uy0 = ux0 / r, uy0 / r
        sx, sy = sx / r * 1.0, sy / r * 1.0
        x, y = sp.get("position", [0, 0])[:2]
        scroll = sp.get("scroll") or [1, 1]
        start = sp.get("start") or anims_out[-1]["name"]
        px, py = x + ux0 * sx * r, y + uy0 * sy * r
        prop = {"name": sp.get("tag") or sp.get("name") or f"{prefix}{z}", "assetPath": rel,
                "position": [px, py], "scroll": scroll, "zIndex": z, "scale": [sx, sy],
                "animType": "sparrow", "startingAnimation": start,
                "animations": [{"name": a["name"], "prefix": a["prefix"], "frameRate": a["fps"], "looped": a["loop"]}
                               for a in anims_out]}
        if sp.get("alpha", 1) != 1 or visible is False:
            prop["alpha"] = 0 if visible is False else sp["alpha"]
        if flip or sp.get("flipX") is True:
            prop["flipX"] = True
        return prop
    animated = bool(sp.get("animation") or sp.get("animated"))
    rel, w, h = copy_image(path, sparrow=animated)
    if not rel:
        return None
    if "position" in sp or "x" in sp:
        x, y = sp.get("position", [sp.get("x", 0), sp.get("y", 0)])[:2]
    else:
        x, y = 0, 0
    sc = sp.get("scale")
    hitbox = True
    if isinstance(sc, list):
        sx, sy = sc[0], sc[1]
        # BackgroundSprite: scale.set alone (drawn scaled about its middle) unless the third value says
        # to update the hitbox; the port keeps the corner, so the corner moves in by the difference
        hitbox = len(sc) > 2 and bool(sc[2])
    else:
        s = sc if isinstance(sc, (int, float)) else 1
        sx, sy = sp.get("scaleX", s), sp.get("scaleY", s)
    if animated and not hitbox:
        fw, fh = first_frame(os.path.join(OUT, "images", rel + ".xml"), "")
    else:
        fw, fh = w, h
    tr = None if animated else trim_of(path)
    if tr:
        fw, fh = tr[2], tr[3]
    if not hitbox:
        x += fw * (1 - sx) / 2
        y += fh * (1 - sy) / 2
    if tr:
        # (the cut picture's corner inside the full one, and a picture made smaller drawn bigger)
        x += tr[0] * sx
        y += tr[1] * sy
        sx, sy = sx * tr[4], sy * tr[4]
    scroll = sp.get("scroll") or [sp.get("scrollX", 1), sp.get("scrollY", sp.get("scrollX", 1))]
    prop = {"name": sp.get("name") or f"{prefix}{z}", "assetPath": rel.replace("unoff/", "unoff/", 1),
            "position": [x, y], "scroll": scroll, "zIndex": z, "scale": [sx, sy],
            "animType": "sparrow", "animations": []}
    if animated:
        anims = sp.get("animation") or [{"name": sp.get("animName", "idle"),
                                         "prefix": sp.get("animPrefix") or sp.get("prefix") or "idle",
                                         "fps": sp.get("fps", 24), "loop": sp.get("loop", True)}]
        for a in anims:
            prop["animations"].append({"name": a["name"], "prefix": a.get("prefix") or a["name"],
                                       "frameRate": a.get("fps", 24),
                                       "looped": bool(a.get("loop", a.get("looped", True)))})
        prop["startingAnimation"] = prop["animations"][-1]["name"]
    alpha = sp.get("alpha", 1)
    if visible is False or (visible is None and sp.get("visible") is False):
        alpha = 0
    elif visible is True:
        alpha = 1  # (a picture a script fades in, built as it looks once shown)
    if alpha != 1:
        prop["alpha"] = alpha
    if flip or sp.get("flipX") is True:
        prop["flipX"] = True
    if sp.get("antialiasing") is False:
        prop["isPixel"] = True
    if sp.get("blend") == "multiply":
        prop["blend"] = "multiply"
    elif sp.get("blend") == "add":
        # Roblox can't add light: a white glow at the picture's brightness (build_assets' "addGlow"),
        # tinted by the sprite's colour
        prop["blend"] = "addGlow"
    col = sp.get("color")
    if isinstance(col, int):
        prop["color"] = "%06X" % (col & 0xFFFFFF)
    elif isinstance(col, str) and col.strip():
        prop["color"] = col.strip().lstrip("#")[-6:]
    return prop


def stage_file(sid, name, zoom, back, front, chars, girl_hidden=False):
    props = []
    for i, sp in enumerate(back):
        if sp:
            sp = dict(sp)
            sp["zIndex"] = 10 + i
            props.append(sp)
    for i, sp in enumerate(front):
        if sp:
            sp = dict(sp)
            sp["zIndex"] = 400 + i
            props.append(sp)
    c = {}
    for slot, (pos, z, extra) in chars.items():
        c[slot] = {"zIndex": z, "position": pos, "cameraOffsets": [0, 0], **extra}
    if girl_hidden:
        c["gf"]["alpha"] = 0
    save(f"data/stages/{sid}.json", {"version": "1.0.1", "name": name, "cameraZoom": zoom,
                                      "props": props, "characters": c})


def split_front(defs, **kw):
    back, front = [], []
    for sp in defs:
        p = make_prop(sp, 0, **kw)
        (front if sp.get("front") else back).append(p)
    return back, front


# ------------------------------------------------------------------ the songs
EASE_FIX = {"quadinout": "quadInOut"}


def ease_name(s):
    s = (s or "linear").strip()
    return s if s else "linear"


def nums(s):
    return [float(x) for x in re.findall(r"-?\d+(?:\.\d+)?", s or "")]


def convert_song(spec):
    key, sid, name = spec["key"], spec["id"], spec["name"]
    folder = key.replace("-", "_")
    chart = load(res(f"{MODKEY}/data/{folder}/{folder}.json"))
    chart = chart["song"] if isinstance(chart.get("song"), dict) else chart
    psych_events = []
    for t, evs in chart.get("events", []):
        for e in evs:
            psych_events.append((t, e[0], e[1], e[2] if len(e) > 2 else ""))
    evp = res(f"{MODKEY}/data/{folder}/events.json")
    if evp:
        ev = load(evp)
        ev = ev["song"] if isinstance(ev.get("song"), dict) else ev
        for t, evs in ev.get("events", []):
            for e in evs:
                psych_events.append((t, e[0], e[1], e[2] if len(e) > 2 else ""))
    # the same event twice at the same time (the chart and events.json both have some) counts once
    cs = load(res(f"{MODKEY}/data/{folder}/camerasettings.json"))
    # the camera lean of camerasettings.json first, so the chart's own Set Character Offset wins
    lean = [(0, "Set Character Offset", k, str(cs.get(f"Offsets{k.upper()}", 25))) for k in ("bf", "dad", "gf")]
    seen = set()
    uniq = []
    for e in lean + psych_events:
        if e not in seen:
            seen.add(e)
            uniq.append(e)
    psych_events = sorted(uniq, key=lambda e: e[0])
    if spec.get("rewrite"):
        out = []
        for t, n, a, b in psych_events:
            r = spec["rewrite"](t, n, a, b)
            out += [(t, *x) for x in r] if r is not None else [(t, n, a, b)]
        psych_events = out
    psych_events += spec.get("extra_events", [])
    psych_events.sort(key=lambda e: e[0])
    # Normal Lyrics names a line of the song's lyrics.json (its English words, ";" between them)
    lp = res(f"{MODKEY}/data/{folder}/lyrics.json")
    lines = (load(lp) or {}).get("en-US", {}) if lp else {}
    psych_events = [(t, n, lines.get(a.strip(), a) if n == "Normal Lyrics" else a, b) for t, n, a, b in psych_events]
    bpm = chart["bpm"]
    step_ms = 60000 / bpm / 4
    spots = {"bf": [cs["BFx"], cs["BFy"]], "dad": [cs["DADx"], cs["DADy"]], "gf": [cs["GFx"], cs["GFy"]],
             "middle": [cs["MiddleX"], cs["MiddleY"]]}
    middle = bool(cs.get("MiddleCamera"))
    # this engine's camera (GameplayCamera, built into the exe) starts at its own zoom, OGZoom on a
    # character and MiddleZoom on the middle spot, and the middle spot's cameracenter switches between
    # them. A plain Tween Camera Zoom sets defaultCamZoom, which the camera eases to (Psych's camZooming,
    # about a second); a tweened one (tweenCamZoom) zooms the camera and holds there until the next plain
    # one. (Checked on the videos: Cycles at 0:38 is still easing back from its 1.2 zoom, Too Slow at 2:40
    # sits on its plain 1.0 zoom.) Songs whose camerasettings.json says OverrideZoom keep the chart's
    # zooms as they come.
    own_zoom = not cs.get("OverrideZoom", False)
    # "AutoZoomBump": false (Gotta Go, Expulsion, Hijacked Transmission, Flash): the camera keeps its own
    # OGZoom/MiddleZoom and the chart's Tween Camera Zoom events don't move it. Gotta Go's video sits at
    # about 0.55 at song 0:10 (after the plain 0.65 at 0:09.6) and at 0:18 (inside the 0.9 tween)
    # (fix10: wrong. The whole-song check against the Gotta Go video shows the camera following every
    # Tween Camera Zoom: 0:40 and 1:01 sit at the 0.8 to 0.9 zooms, 2:23 inside the 0.85 tween, 0:20
    # and 2:02 back on 0.55. AutoZoomBump is only the beat bump, so the zoom events stay in.)
    zoom_events_off = False
    og_zoom, mid_zoom = float(cs.get("OGZoom", 0.7)), float(cs.get("MiddleZoom", cs.get("OGZoom", 0.7)))
    zoom_points = []  # (t, kind, zoom, duration in steps, ease): tween / release / middle

    events = []
    SLOT = {"bf": "boy", "boyfriend": "boy", "dad": "dad", "gf": "girl", "girlfriend": "girl",
            "0": "boy", "1": "dad", "2": "girl"}
    TARGET = {"boy": "boyfriend", "dad": "dad", "girl": "girlfriend"}
    camera_changes = []  # (t, kind, value): applied while walking the sections
    for t, ename, v1, v2 in psych_events:
        if ename == "Add Camera Zoom":
            events.append({"t": t, "e": "AddCameraZoom", "v": {"game": float(v1 or 0.015), "hud": float(v2 or 0.03)}})
        elif ename == "SetOGZoom":
            if own_zoom:
                zoom_points.append((t, "og", float(v1), 0, ""))
            else:
                events.append({"t": t, "e": "ZoomCamera", "v": {"zoom": float(v1), "ease": "INSTANT", "mode": "direct"}})
        elif ename == "Tween Camera Zoom":
            parts = [p.strip() for p in v1.split(",")]
            p2 = [p.strip() for p in v2.split(",")]
            zoom = float(parts[0])
            secs = float(p2[0]) if p2 and p2[0] else 0
            tween = len(parts) > 1 and parts[1] != ""
            if own_zoom:
                if tween:
                    zoom_points.append((t, "tween", zoom, max(secs, 0.001) * 1000 / step_ms,
                                        ease_name(p2[1] if len(p2) > 1 else "")))
                else:
                    zoom_points.append((t, "plain", zoom, 0, ""))
            elif tween and secs > 0.01:
                events.append({"t": t, "e": "ZoomCamera", "v": {"zoom": zoom, "duration": secs * 1000 / step_ms,
                                                                "ease": ease_name(p2[1] if len(p2) > 1 else ""),
                                                                "mode": "direct"}})
            else:
                events.append({"t": t, "e": "ZoomCamera", "v": {"zoom": zoom, "ease": "INSTANT", "mode": "direct"}})
        elif ename == "Change Scroll Speed":
            secs = float(v2 or 0)
            events.append({"t": t, "e": "ScrollSpeed", "v": {"scroll": float(v1 or 1), "absolute": False,
                                                             "durationSeconds": secs,
                                                             "ease": "INSTANT" if secs <= 0 else "linear",
                                                             "strumline": "both"}})
        elif ename == "Play Animation":
            slot = SLOT.get(v2.strip().lower(), "dad")
            events.append({"t": t, "e": "PlayAnimation", "v": {"target": TARGET[slot], "anim": v1, "force": True}})
        elif ename == "Change Character":
            slot = SLOT.get(v1.strip().lower(), "dad")
            cid = convert_char(v2, player=slot == "boy")
            events.append({"t": t, "e": "Change Character", "v": {"target": slot, "char": cid}})
        elif ename == "ChangeStage":
            events.append({"t": t, "e": "ChangeStage", "v": {"stageid": v1}})
        elif ename in ("cameracenter", "Set customCamera Position"):
            camera_changes.append((t, ename, v1, v2))
        elif ename == "Set Property" and v1 == "cameraSpeed":
            camera_changes.append((t, "speed", v1, v2))
        elif ename == "Set customCamera Zoom":
            # (fix10c: Fate's stage script sets MiddleZoom 0.3 in the covers room and 0.55 on the field;
            # the video's dodge part sits at the wide 0.3)
            if spec.get("custom_zoom"):
                camera_changes.append((t, "zoomset", v1, v2))
        else:
            events.append({"t": t, "e": "UnoffEvent", "v": {"name": ename, "v1": v1, "v2": v2}})

    notes = []
    t = 0.0
    time_changes = [{"t": 0, "bpm": bpm}]
    cur_bpm = bpm
    ci = 0
    camera_changes.sort(key=lambda e: e[0])
    last_focus = None
    # Psych's cameraSpeed starts at 1: the camera glides to each singer (fix10c: Hollow's video, which
    # has no cameraSpeed events, is caught mid-glide at 1:27 and 1:32). It only snaps inside the
    # cameraSpeed 10000-ish windows, and at the song's start.
    instant = False
    for sec in chart["notes"]:
        if sec.get("changeBPM") and sec.get("bpm") and sec["bpm"] != cur_bpm:
            cur_bpm = sec["bpm"]
            time_changes.append({"t": t, "bpm": cur_bpm})
        sec_end = t + (sec.get("sectionBeats") or 4) * 60000 / cur_bpm
        # camera changes inside this section move the camera when they happen
        who = "gf" if sec.get("gfSection") else ("bf" if sec.get("mustHitSection") else "dad")
        # (fix10c: each change takes effect when it happens, not from the start of its section: Fate's
        # cameracenter at 1:06.9 had moved the camera and zoomed out during the bite, 0.9 s early)
        groups = {t: []}
        while ci < len(camera_changes) and camera_changes[ci][0] < sec_end - 1:
            pt = max(camera_changes[ci][0], t)
            if pt - t < 1:
                pt = t
            groups.setdefault(pt, []).append(camera_changes[ci])
            ci += 1
        for pt in sorted(groups):
            for ct, kind, a, b in groups[pt]:
                if kind == "cameracenter":
                    middle = a.strip().lower() == "true"
                elif kind == "Set customCamera Position":
                    spots[a.strip().lower()] = nums(b)[:2]
                elif kind == "speed":
                    instant = float(b or 1) > 1000
                elif kind == "zoomset":
                    zoom_points.append((pt, "set" + a.strip().lower(), float(nums(b)[0]), 0, ""))
            spot = spots["middle"] if middle else spots[who]
            zoom_points.append((pt, "middle", middle, 0, ""))
            if (spot, middle) != last_focus or pt == 0:
                events.append({"t": pt, "e": "FocusCamera",
                               "v": {"char": -1, "x": spot[0], "y": spot[1],
                                     "ease": "INSTANT" if instant or pt <= 0 else "CLASSIC"}})
                last_focus = (spot, middle)
        events.append({"t": t, "e": "UnoffEvent", "v": {"name": "section", "v1": who, "v2": "middle" if middle else ""}})
        for n in sec["sectionNotes"]:
            d = int(n[1])
            if d < 0:
                continue
            lane = d % 4 + (0 if d < 4 else 4)
            e = {"t": n[0], "d": lane}
            if n[2]:
                e["l"] = n[2]
            kind = n[3] if len(n) > 3 and isinstance(n[3], str) else ""
            kmap = {"Static Note": "staticnote", "Phantom Note": "phantomnote", "Ring Note": "ringnote",
                    "Alt Animation": "Alt Animation", "No Animation": "noanim",
                    "FakeNote": "unoffblock", **spec.get("kinds", {})}
            k = kmap.get(kind)
            if k == "ringnote":
                # (ringstrum.lua puts every Ring Note on the player's ring receptor, the opponent's lanes too:
                # they're ignoreNote, so the opponent never takes them, and SPACE takes any of them)
                e["d"] = d % 4
            if k == "-":
                continue  # a note kind the song hides and never asks for (Hedge's Fake Note)
            if k == "":
                kind = ""  # plays as a plain note
            if k:
                e["k"] = k
            elif kind == "Hey!":
                events.append({"t": n[0], "e": "PlayAnimation", "v": {"target": "boyfriend" if d < 4 else "dad",
                                                                       "anim": "hey", "force": True}})
            elif kind:
                print("   note kind", kind)
            notes.append(e)
        t = sec_end
    if own_zoom:
        # the camera's zoom through the song (see own_zoom above)
        mid, cur, skipped_mid = None, None, 0
        # (fix10c: a tweened zoom holds the camera until the next plain one, and a middle-camera switch
        # in between doesn't move it: Fate's video at 3:48 sits on the 0.65 swoop zoom inside the middle
        # part, and at 3:57 on the 1.12 one after it)
        held = False
        back = 1000 / step_ms  # Psych's camZooming eases to defaultCamZoom in about a second
        for zt, kind, val, dur, ease in sorted(zoom_points, key=lambda z: (z[0], 0 if z[1].startswith("set") else (1 if z[1] == "middle" else 2))):
            target = None
            if kind == "middle":
                if val != mid:
                    mid = val
                    if not (held and spec.get("zoom_hold")):
                        target = (mid_zoom if mid else og_zoom, 0 if cur is None else back, "expoOut")
            elif kind == "setmiddlezoom":
                mid_zoom = val
                if mid and not (held and spec.get("zoom_hold")):
                    target = (val, back, "expoOut")
            elif kind == "setogzoom":
                og_zoom = val
                if mid is False:
                    target = (val, back, "expoOut")
            elif kind == "og":
                og_zoom = val
                if not mid:
                    target = (val, 0, "")
            elif kind in ("tween", "plain") and zoom_events_off:
                skipped_mid += 1
            elif kind == "tween":
                # doTweenZoom on camGame (and defaultCamZoom follows it): Too Slow's video is at 0.45 at
                # 1:10 (song 0:28), the 0:20.9 tween's value, with no plain zoom since the start's 0.6
                target = (val, dur, ease)
                held = True
            elif kind == "plain":
                target = (val, back, "expoOut")
                held = False
            if target:
                z, d, e = target
                if d <= 0.01:
                    events.append({"t": zt, "e": "ZoomCamera", "v": {"zoom": z, "ease": "INSTANT", "mode": "direct"}})
                else:
                    events.append({"t": zt, "e": "ZoomCamera", "v": {"zoom": z, "duration": d, "ease": e, "mode": "direct"}})
                cur = z
        if skipped_mid:
            print(f"   {skipped_mid} zoom events left out (AutoZoomBump off: the camera doesn't follow them)")
    if spec.get("post"):
        events = spec["post"](events)
    notes.sort(key=lambda e: (e["t"], e["d"]))
    events.sort(key=lambda e: e["t"])

    chars = spec["chars"]
    save(f"data/songs/{sid}/{sid}-chart.json", {
        "version": "2.0.0", "scrollSpeed": {"hard": chart.get("speed", 1)}, "events": events,
        "notes": {"hard": notes}, "generatedBy": "unoff_convert.py (from the Psych Engine chart)"})
    save(f"data/songs/{sid}/{sid}-metadata.json", {
        "version": "2.2.0", "songName": name, "artist": spec.get("artist", "Vs Sonic.exe Unofficial"),
        "charter": "Vs Sonic.exe Unofficial", "timeFormat": "ms", "timeChanges": time_changes,
        "playData": {"songVariations": [], "difficulties": ["hard"],
                     "characters": {"player": chars["boy"], "opponent": chars["dad"], "girlfriend": chars["girl"],
                                    "playerVocals": [chars["boy"]] if sid in SEPARATE_VOCALS else [],
                                    "opponentVocals": [chars["dad"]] if sid in SEPARATE_VOCALS else []},
                     "stage": spec["stage"], "noteStyle": "unoffexe", "ratings": {"hard": 0},
                     "previewStart": 0, "previewEnd": 15000}})
    sd = os.path.join(OUT, "songs", sid)
    os.makedirs(sd, exist_ok=True)
    src = os.path.join(SM, "songs", key)
    shutil.copyfile(os.path.join(src, "Inst.ogg"), os.path.join(sd, "Inst.ogg"))
    voices = [os.path.join(src, f) for f in ("Voices.ogg", "Voices-Player.ogg", "Voices-Opponent.ogg")
              if os.path.isfile(os.path.join(src, f))]
    if sid in SEPARATE_VOCALS:
        # the player's and the opponent's vocals as their own files, so a miss mutes only the player's
        # (the user asked for this song's music and vocals separate, 2026-12-31)
        for f, who in (("Voices.ogg", chars["boy"]), ("Voices-Player.ogg", chars["boy"]),
                       ("Voices-Opponent.ogg", chars["dad"])):
            if os.path.isfile(os.path.join(src, f)):
                shutil.copyfile(os.path.join(src, f), os.path.join(sd, f"Voices-{who}.ogg"))
        voices = []
    if voices:
        cmd = ["ffmpeg", "-v", "error", "-y"]
        for v in voices:
            cmd += ["-i", v]
        cmd += ["-filter_complex", f"amix=inputs={len(voices)}:duration=longest:normalize=0",
                "-c:a", "libvorbis", "-q:a", "5", os.path.join(sd, "Voices.ogg")]
        subprocess.run(cmd, check=True)
    print("ok", sid, "notes", len(notes), "events", len(events))


def stage_script(rel):
    p = res(rel)
    return open(p, encoding="utf-8-sig").read()


def positions(stage_json, chars, deltas=None):
    """the three character slots: Psych's group positions (the stage json), moved by deltas"""
    st = load(res(stage_json))
    deltas = deltas or {}
    out = {}
    for slot, key, z in (("bf", "boyfriend", 300), ("dad", "opponent", 200), ("gf", "girlfriend", 100)):
        p = list(st[key])
        d = deltas.get(slot)
        if d:
            p = [p[0] + d[0], p[1] + d[1]]
        out[slot] = [p, z, {}]
    return st, out


def set_position(cid_psych, x, y):
    """Psych's setPosition(x, y) on a character: its group position is x, y less the json's position"""
    c = char_json(cid_psych)
    pos = c.get("position", [0, 0])
    return [x - pos[0], y - pos[1]]


if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# ---- Too Slow: stages/tooslow.hx (the pictures and the flashback the tooSlowEvents flashBack event fades in)
hx = stage_script("story_mode/stages/tooslow.hx")
sprites, flash = hx_array(hx, "sprites"), hx_array(hx, "flashBackBG")
st, slots = positions("story_mode/stages/tooslow.json", None)
back, front = split_front(sprites)
stage_file("tooSlowUnoff", "Too Slow (Unofficial)", st["defaultZoom"], back, front, slots)
# the flashback: its pictures shown, the stage's own hidden (but Tails' eyes), the girl faded out
fb_back, fb_front = split_front(flash, visible=True)
eyes = [make_prop(sp, 0) for sp in sprites if sp.get("prefix") == "Símbolo 10 instancia"]
stage_file("tooSlowFlashbackUnoff", "Too Slow (Unofficial, flashback)", st["defaultZoom"], fb_back,
           fb_front + eyes, slots, girl_hidden=True)


def too_slow_events(t, n, v1, v2):
    if n == "tooSlowEvents" and v1 == "flashBack":
        return [("ChangeStage", "tooSlowFlashbackUnoff" if v2 == "" else "tooSlowUnoff", ""), (n, v1, v2)]
    return None


convert_char("bf", player=True)
# (Too Slow's Girl, sitting on the speakers, is left out: the user asked for her to be removed after Roblox's
# child-safety strike on another Girl picture)
# the scripts' VG (a white vignette they tint; the game's own copy is in its program, this one is the same)
script_pic("Park/vg", "vg", folder="CURSE")
script_pic("slow/dialogue", "slowdialogue", atlas=True)
script_pic("slow/lyricgod", "lyricgod", atlas=True)
convert_song({"key": "too-slow", "id": "too-slow-unofficial", "name": "Too Slow (Unofficial)", "stage": "tooSlowUnoff",
              "rewrite": too_slow_events, "chars": {"boy": "boy-unoff", "dad": convert_char("sonic.exe"), "girl": ""}})

# ---- You Can't Run: stages/you_cant_run.hx (generalBG + normalBG; PixelMode and CrystalMode swap the
# front part and move the characters)
hx = stage_script("story_mode/stages/you_cant_run.hx")
general, normal_, pixel, crystal = (hx_array(hx, n) for n in ("generalBG", "normalBG", "pixelBG", "crystalBG"))
st, slots = positions("story_mode/stages/you-cant-run.json".replace("-", "_"), None)
g_back, g_front = split_front(general)
n_back, n_front = split_front(normal_)
stage_file("youCantRunUnoff", "You Can't Run (Unofficial)", st["defaultZoom"], g_back + n_back, g_front + n_front, slots)
p_back, p_front = split_front(pixel, visible=True)
_, pslots = positions("story_mode/stages/you_cant_run.json", None, {"bf": (-780, -420), "dad": (-525, -450), "gf": (-105, -230)})
pslots["gf"][2]["scroll"] = [0.9, 0.9]
stage_file("youCantRunPixelUnoff", "You Can't Run (Unofficial, pixel)", 1, g_back + p_back, g_front + p_front, pslots)
c_back, c_front = split_front(crystal, visible=True)
for p in c_back + c_front:
    # CrystalMode: the glow in front is half see-through
    if p and p["name"] == "glow":
        p["alpha"] = 0.5
stage_file("youCantRunCrystalUnoff", "You Can't Run (Unofficial, crystal)", st["defaultZoom"], g_back + c_back,
           g_front + c_front, slots)


def ycr_events(t, n, v1, v2):
    if n == "ycrEvents" and v1 == "stageMode":
        if v2.startswith("PixelMode"):
            return [("ChangeStage", "youCantRunPixelUnoff", ""), ("Tween Camera Zoom", "1, true", "0.001, linear"),
                    ("Set customCamera Position", "bf", "900, 120"), ("Set customCamera Position", "dad", "600, 120"),
                    ("Set customCamera Position", "middle", "850, 110"), (n, v1, v2)]
        if v2.startswith("CrystalMode"):
            return [("ChangeStage", "youCantRunCrystalUnoff", ""), ("Tween Camera Zoom", "0.65, true", "0.001, linear"),
                    ("Set customCamera Position", "bf", "1200, 590"), ("Set customCamera Position", "dad", "650, 590"),
                    ("Set customCamera Position", "middle", "930, 530"), (n, v1, v2)]
    return None


# (onCreatePost: the camera starts 500 left and zoomed to 1.4)
convert_song({"key": "you-cant-run", "id": "you-cant-run-unofficial", "name": "You Can't Run (Unofficial)",
              "stage": "youCantRunUnoff", "rewrite": ycr_events,
              "extra_events": [(0, "Tweening Camera", "-500, 0", "0.001, linear"),
                               (0, "Tween Camera Zoom", "1.4, true", "0.001, linear")],
              "chars": {"boy": "boy-unoff", "dad": convert_char("sonic.exe 2"), "girl": convert_char("gf parada")}})

# ---- Triple Trouble: stages/triple_trouble.hx (each changeBG is a stage of its own here)
hx = stage_script("story_mode/stages/triple_trouble.hx")
normal_, xeno = hx_array(hx, "normal"), hx_array(hx, "xeno")
tt_tails, tt_knux, tt_egg = hx_array(hx, "tails"), hx_array(hx, "knux"), hx_array(hx, "egg")
st, slots = positions("story_mode/stages/triple_trouble.json", None)


def tt_defs(defs, extra=1.0, fire_div=1.0, fire=False, which="sprite"):
    """makeBackgroundAlt: every picture 1.2 times its scale (its hitbox updated), the xeno ones 1.25
    more and the fires smaller; which = sprite (the normal picture) or fire (the burning one, pathF)"""
    out = []
    for d in defs:
        d = dict(d)
        sc = d.get("scale") or [1, 1, True]
        k = 1.2 * extra / (fire_div if d.get("isFire") else 1)
        d["scale"] = [sc[0] * k, sc[1] * k, True]
        if d.get("isFire"):
            d["visible"] = fire
            if d.get("animation"):
                d["animation"] = [{"name": a["name"], "prefix": a["name"], "loop": a.get("looped", False)}
                                  for a in d["animation"]]
        elif which == "fire":
            if not d.get("pathF"):
                continue
            d["path"] = d["pathF"]
            d["visible"] = True
        else:
            d["visible"] = True
            if d.get("animation"):
                d["animation"] = [{"name": a["name"], "prefix": a["name"], "loop": a.get("looped", False)}
                                  for a in d["animation"]]
        if d.get("oushi"):
            d["visible"] = which == "sprite"
        out.append(d)
    return out


def tt_stage(sid, label, defs, flip=False, chars=None, girl=False):
    back, front = [], []
    for i, d in enumerate(defs):
        p = make_prop(d, 0, prefix=f"tt{i}_", flip=flip)
        if p and d.get("visible") is False:
            continue
        (front if d.get("front") else back).append(p)
    s = json.loads(json.dumps(slots))
    for slot, pos in (chars or {}).items():
        s[slot][0] = pos
    stage_file(sid, label, 0.6, back, front, s, girl_hidden=not girl)


tt_stage("tripleTroubleUnoff", "Triple Trouble (Unofficial)", tt_defs(normal_))
tt_stage("tripleTroubleXenoUnoff", "Triple Trouble (Unofficial, Xeno)", tt_defs(xeno, 1.25, 1.5),
         chars={"dad": set_position("BEAST", 350, 680), "bf": set_position("bf perspective", 1200, 950)})
kn = tt_defs(normal_)
for i, dx in ((1, 150), (2, 50), (4, 500), (6, 100)):
    kn[i]["position"] = [kn[i]["position"][0] + dx, kn[i]["position"][1]]
tt_stage("tripleTroubleKnuxUnoff", "Triple Trouble (Unofficial, Knuckles)", kn, flip=True,
         chars={"dad": set_position("knux", 1248, 900), "bf": set_position("bf", 110, 768)})
# (the Knuckles part destroys xeno[5], the red NewTitleMenuBG sky, so it never comes back: the Sonic.exe
# parts after it show the dark bg behind it, as the video does at 4:13)
xeno_nosky = [d for d in xeno if not d.get("oushi")]
# ttfirestart tweens the fires up into view (xeno[3], [6], [8], [12]) in 2 beats; they stay there
xeno_fires_up = []
for i, d in enumerate(xeno):
    d = dict(d)
    up = {3: -2700, 6: 250, 8: 400, 12: 300}.get(i)
    if up is not None:
        d["position"] = [d["position"][0], up]
    if not d.get("oushi"):
        xeno_fires_up.append(d)
tt_stage("tripleTroubleXeno2Unoff", "Triple Trouble (Unofficial, Xeno 2)", tt_defs(xeno_nosky, 1.25, 1.5), flip=True,
         chars={"dad": set_position("BEAST-RIGHT", 1435, 695), "bf": set_position("bf perspective", 130, 950)})
# ttfirestart in that part: the plain pictures go, their burning ones (still flipped) and the fires show
tt_stage("tripleTroubleXeno2FireUnoff", "Triple Trouble (Unofficial, Xeno 2 on fire)",
         tt_defs(xeno_fires_up, 1.25, 1.5, fire=True, which="fire"), flip=True,
         chars={"dad": set_position("BEAST-RIGHT", 1435, 695), "bf": set_position("bf perspective", 130, 950)})
tt_stage("tripleTroubleEggUnoff", "Triple Trouble (Unofficial, Eggman)", tt_defs(normal_, fire=True, which="fire"),
         chars={"dad": set_position("eggman", 315, 815), "bf": set_position("bf", 1045, 777)})
tt_stage("tripleTroubleXeno3Unoff", "Triple Trouble (Unofficial, Xeno 3)", tt_defs(xeno_fires_up, 1.25, 1.5, fire=True, which="fire"),
         chars={"dad": set_position("BEAST", 350, 680), "bf": set_position("bf perspective", 1200, 950)})
# the flashbacks (flashbackstt while the Tails, Knuckles or Eggman part is on): that part's own
# pictures in place of the normal ones (toggleFlashback), the characters where that part has them
tt_stage("tripleTroubleTailsFbUnoff", "Triple Trouble (Unofficial, Tails flashback)", tt_defs(tt_tails))
tt_stage("tripleTroubleKnuxFbUnoff", "Triple Trouble (Unofficial, Knuckles flashback)", tt_defs(tt_knux),
         chars={"dad": set_position("knux", 1248, 900), "bf": set_position("bf", 110, 768)})
tt_stage("tripleTroubleEggFbUnoff", "Triple Trouble (Unofficial, Eggman flashback)", tt_defs(tt_egg),
         chars={"dad": set_position("eggman", 315, 815), "bf": set_position("bf", 1045, 777)})
script_pic("overlay/fog", "ttfog")
# custom_events/TripleTStatic.lua: its own static (tt/Phase3Static, 4 times bigger on the HUD, 0.6 seen)
script_pic("tt/Phase3Static", "ttstatic", atlas=True)
TT_FLASHBACK = {"tails": "tripleTroubleTailsFbUnoff", "knux": "tripleTroubleKnuxFbUnoff", "egg": "tripleTroubleEggFbUnoff"}
TT_STATE = {"bg": "tails", "fb": False}
TT_PHASES = {"xeno": ("tripleTroubleXenoUnoff", "BEAST", "bf-perspective", ""),
             "knux": ("tripleTroubleKnuxUnoff", "knux", "bf", "-knux"),
             "xeno2": ("tripleTroubleXeno2Unoff", "BEAST-RIGHT", "bf-perspective", "-knux"),
             "egg": ("tripleTroubleEggUnoff", "eggman", "bf", ""),
             "xeno3": ("tripleTroubleXeno3Unoff", "BEAST", "bf-perspective", "")}


def tt_events(t, n, v1, v2):
    if n == "flashbackstt":
        TT_STATE["fb"] = not TT_STATE["fb"]
        if TT_STATE["fb"] and TT_STATE["bg"] in TT_FLASHBACK:
            return [("ChangeStage", TT_FLASHBACK[TT_STATE["bg"]], ""), (n, v1, v2)]
        return None
    if n == "tripletroublebgchange":
        TT_STATE["bg"] = v1
        if v1.startswith("xeno"):
            TT_STATE["fb"] = False  # (changeBG's own flashbackstt turns the flashback off)
    if n == "ttfirestart" and TT_STATE["bg"] == "xeno2" and not TT_STATE.get("fire"):
        TT_STATE["fire"] = True
        return [("ChangeStage", "tripleTroubleXeno2FireUnoff", ""), (n, v1, v2)]
    if n == "tripletroublebgchange" and v1 in TT_PHASES:
        sid, dad, bf, idle = TT_PHASES[v1]
        return [("ChangeStage", sid, ""), ("Change Character", "dad", dad), ("Change Character", "bf", bf),
                ("idleSuffix", "bf", idle), (n, v1, v2)]
    return None


convert_song({"key": "triple-trouble", "id": "triple-trouble-unofficial", "name": "Triple Trouble (Unofficial)",
              "stage": "tripleTroubleUnoff", "rewrite": tt_events,
              "chars": {"boy": "boy-unoff", "dad": convert_char("tails"), "girl": ""}})

def backdrop(name, path, y, sx, scroll, vx, alpha=1.0, front=False, x=-2000.0, spacing=0.0, sy=None,
             anim=None, frame_w=None):
    """an FlxBackdrop (a picture repeated sideways) moving at vx: copies side by side (spacing apart),
    named with their speed (__vx) so Unofficial.luau moves them and wraps them round; anim: the Sparrow
    prefix of an animated one (frame_w: its frames' width)"""
    rel, w, h = copy_image(path, sparrow=anim is not None)
    if frame_w:
        w = frame_w
    tr = None if anim else trim_of(path)
    step = w * sx + spacing
    if tr:
        # (the full picture's width is what repeats; the cut one sits at its corner, drawn bigger if smaller)
        step = tr[2] * sx + spacing
        x += tr[0] * sx
        y += tr[1] * (sy if sy is not None else sx)
        sx = sx * tr[4]
        if sy is not None:
            sy = sy * tr[4]
    out = []
    n = max(2, math.ceil(6000 / max(step, 1)) + 1)
    for i in range(n):
        p = {"name": f"{name}__vx{int(vx)}__{i}of{n}", "assetPath": rel, "position": [x + i * step, y],
             "scroll": [scroll, scroll], "scale": [sx, sy if sy is not None else sx], "animType": "sparrow",
             "animations": [{"name": "idle", "prefix": anim, "frameRate": 24, "looped": True}] if anim else []}
        if alpha != 1:
            p["alpha"] = alpha
        out.append(p)
    return out


# ---- Final Escape: stages/final_escape.hx. Every part's pictures are on the stage (the intro's shown, the
# others hidden), named by their part and their place in the script's lists (intro0-9, second0-12, third0-2,
# carnival0-3) so the script (UnofficialScripts.luau) can show them; the script makes the rest
hx = stage_script("story_mode/stages/final_escape.hx")
st, slots = positions("story_mode/stages/final_escape.json", None)
fe_back, fe_front = [], []
for _grp in ("bgIntro", "bgSecond", "bgThird", "bgCarnival"):
    _key = {"bgIntro": "intro", "bgSecond": "second", "bgThird": "third", "bgCarnival": "carnival"}[_grp]
    for _i, _d in enumerate(hx_array(hx, _grp)):
        if _d.get("animation"):
            _d["animation"] = [{"name": a["name"], "prefix": a.get("prefix") or a["name"], "fps": a.get("fps", 24),
                                "loop": a.get("looped", False)} for a in _d["animation"]]
        _to = fe_front if _d.get("front") else fe_back
        if _d.get("backdrop"):
            _sc = _d.get("scale") or [1, 1]
            _x, _y = _d.get("position", [0, 0])[:2]
            _vx = (_d["backdrop"][1] or [0, 0])[0]
            _bd = backdrop(f"{_key}{_i}", _d["path"], _y, _sc[0] if isinstance(_sc, list) else _sc,
                           (_d.get("scroll") or [1, 1])[0], _vx, _d.get("alpha", 1), x=_x - 2000)
            for _p in _bd:
                if _d.get("visible") is False:
                    _p["alpha"] = 0
                if (_d.get("flip") or [False, False])[1]:
                    _p["flipY"] = True
            _to += _bd
            continue
        _d = dict(_d, name=f"{_key}{_i}")
        _p = make_prop(_d, 0)
        if _p:
            _to.append(_p)
# the fourth and fifth floors (Sparrow, the lowest character group's place) and Xeno's ring
for _n, _path, _x, _y, _sc, _pre in (("floor4", "final/floor4", -1300, -900, 0.8, "floor4 idle"),
                                     ("floor5", "final/floor5fe", -2500, -1150, 1.5, "idle")):
    fe_back.append(make_prop({"name": _n, "path": _path, "position": [_x, _y], "scale": [_sc, _sc, True],
                              "animation": [{"name": "idle", "prefix": _pre, "loop": True}], "visible": False}, 0))
_ring = make_prop({"name": "xenoring", "path": "characters/FINAL-ESCAPE-HD", "position": [-442, -410],
                   "scale": [1.3, 1.3, True], "visible": False}, 0)
# (just behind the escape's floor, bgSecond[9], as the script inserts it)
fe_back.insert(next(i for i, q in enumerate(fe_back) if q["name"] == "second9"), _ring)
stage_file("finalEscapeUnoff", "Final Escape (Unofficial)", 0.8, fe_back, fe_front, slots, girl_hidden=True)
# every character the script changes to (its preloadCharacter list and the extra ones it makes)
for _c in ("xeno-fe2", "xeno-fe3", "xeno-handfe", "xeno-rightfinale", "xeno-fefinale", "xeno-fegrand", "xeno-fegrandlaugh"):
    convert_char(_c)
for _c in ("bf-fe2", "bf-fe3", "bf-fe4", "bf-ferunning", "bf-marionette", "bf-superfe", "bf-leftfinale",
           "bf-superfinale", "bf-fe2legs", "bf-fe2legsback", "bf-fe3legs", "bf-fe4back", "bf-fegrand", "bf-water"):
    convert_char(_c, player=True)
# the script's own pictures
for _src, _name, _atl in (("final/intro/eyes", "feeyes", False), ("characters/bfyeahfe", "febfyeah", True),
                          ("slow/simplejump", "fejumpscare", False), ("final/up", "feup", False),
                          ("final/down", "fedown", False), ("characters/bfdrowningfe", "fedrowning", True),
                          ("characters/xenorisaoscuridadaguaxdxdpng", "felaughxeno", True),
                          ("characters/bfsuperbg", "feaura", True), ("final/superpals", "fesuperpals", False),
                          ("final/bfsuper", "febfsuper", False), ("final/finale", "fefinalebox", False),
                          ("final/obstaclesfinal", "feobstacles", True), ("final/warning", "fewarning", False),
                          ("final/transition", "fetransition", False), ("characters/bffallingfe", "fefalling", False),
                          ("final/ringfinalescape", "fering", False), ("final/fade", "fefade", False),
                          ("final/flashbacks/1", "feflash1", False), ("final/flashbacks/2", "feflash2", False),
                          ("final/flashbacks/4", "feflash4", False),
                          ("final/hb/Flag-final-escape", "fehbflag", True), ("final/hb/chain", "fehbchain", False)):
    script_pic(_src, _name, atlas=_atl)
for _b in ("water", "electric", "fire"):
    script_pic("final/carnival/shields/" + _b, "feshield" + _b, atlas=True)
for _b in ("water", "electric", "fire", "rings", "super"):
    script_pic("final/carnival/balls/" + _b, "feball" + _b, atlas=True)
_snd = os.path.join(OUT, "sounds", "unoff")
os.makedirs(_snd, exist_ok=True)
for _src, _dst in (("warnin", "fewarnin"), ("hit", "fehit"), ("balls/water", "feballwater"), ("balls/electric", "feballelectric"),
                   ("balls/fire", "feballfire"), ("balls/rings", "feballrings"), ("balls/super", "feballsuper")):
    shutil.copyfile(os.path.join(SM, "sounds", _src + ".ogg"), os.path.join(_snd, _dst + ".ogg"))


def fe_events(t, n, v1, v2):
    """the script's changeCharacter calls and its camera spots (gameplayCam.settings) as the chart's
    own events, at the finalescapeEvent that does them"""
    if n != "finalescapeEvent":
        return None
    out = [(n, v1, v2)]
    ch = {"secondsection": ("xeno-fe2", "bf-fe2"), "thirdsection": ("xeno-fe3", "bf-fe3"),
          "backsecondsection": ("xeno-fe2", "bf-fe2"), "fourthsection": ("xeno-handfe", "bf-fe4"),
          "startfifthsection": (None, "bf-ferunning"), "grandxenopart": ("xeno-fegrand", "bf-marionette"),
          "superbf": ("xeno-fe2", "bf-superfe"), "sides": ("xeno-rightfinale", "bf-leftfinale"),
          "normal": ("xeno-fe2", "bf-superfe"), "finale": ("xeno-fefinale", "bf-superfinale")}.get(v1)
    if ch:
        if ch[0]:
            out.append(("Change Character", "dad", ch[0]))
        out.append(("Change Character", "bf", ch[1]))
    spots = {"secondsection": {"middle": "100, 0", "bf": "350, 200"},
             "thirdsection": {"dad": "0, 150", "bf": "0, 300"},
             "backsecondsection": {"bf": "250, 120", "dad": "0, 0"},
             "fourthsection": {"dad": "0, 0", "bf": "250, 200"},
             "adjustdadcam": {"dad": "150, 150"},
             "startfifthsection": {"middle": "-100, 450"},
             "fadewaterxd": {"middle": "0, 0"},
             "superbf": {"bf": "250, 120", "dad": "0, 0", "middle": "100, 0"}}.get(v1, {})
    for who, xy in spots.items():
        out.append(("Set customCamera Position", who, xy))
    if v1 == "startfifthsection":
        # (cam.MiddleZoom = 1: the running part is seen at 1, not at the 1.5 of the zoom into the dark;
        # the video shows the UP and DOWN signs and the whole Boy at 1:51)
        out.append(("SetOGZoom", "1", ""))
    return out


convert_song({"key": "final-escape", "id": "final-escape-unofficial", "name": "Final Escape (Unofficial)",
              "stage": "finalEscapeUnoff", "rewrite": fe_events,
              "chars": {"boy": convert_char("bf-intro", player=True), "dad": convert_char("xeno-intro"), "girl": ""}})

# ---- Yourself: stages/yourself.lua (the girl hidden until the second stage; the opponent, "mirror look2",
# copies the player's poses as his reflection until beat 191)
lua = stage_script("story_mode/stages/yourself.lua")
yn = hx_array(lua, "yourselfNormal")
yb = hx_array(lua, "yourselfBG2")
st, slots = positions("story_mode/stages/yourself.json", None)
b1, f1 = split_front(yn)
b2, f2 = split_front(yb)
stage_file("yourselfUnoff", "Yourself (Unofficial)", st["defaultZoom"], b1 + b2, f1 + f2, slots, girl_hidden=True)
# the stage script's pictures (the buddies behind the mirror, the spotlight) and its reflections in the
# glass (Character copies of "sillybg" and "mirror lookbg" that copy the opponent's poses)
for _n, _f in (("1", "1-og"), ("2", "3-damn"), ("3", "6-uh"), ("4", "4-small"), ("5", "5-horn"), ("6", "7-white"), ("7", "2-jacket")):
    script_pic("eye/yourself/buddies/" + _f, "yourbuddie" + _n)
script_pic("eye/spotlight", "yourspotlight")
convert_char("sillybg")
convert_char("mirror lookbg")
convert_song({"key": "yourself", "id": "yourself-unofficial", "name": "Yourself (Unofficial)", "stage": "yourselfUnoff",
              # (fix10: its events.json's Alt Idle Animation at 0:59 went through as an event nothing read)
              "rewrite": lambda t, n, v1, v2: [("idleSuffix", v1, v2)] if n == "Alt Idle Animation" else None,
              "chars": {"boy": "boy-unoff", "dad": convert_char("mirror look2"), "girl": convert_char("dark gf")}})
icon_of("minilook")

# ---- the week: in story mode and Freeplay (weeks/week_sonic_exe.json). Its title is the mod's name
# in the font other weeks' titles use (the mod's own menu picture isn't a week title)
def make_title():
    from PIL import ImageDraw, ImageFont
    font = ImageFont.truetype(os.path.join(HERE, "fonts", "SUPEB__.TTF"), 64)
    lines = []
    for t in ("SONIC.EXE", "UNOFFICIAL"):
        bb = font.getbbox(t, stroke_width=6)
        im = Image.new("RGBA", (bb[2] - bb[0] + 8, bb[3] - bb[1] + 8), (0, 0, 0, 0))
        ImageDraw.Draw(im).text((4 - bb[0], 4 - bb[1]), t, font=font, fill="white", stroke_width=6, stroke_fill="black")
        lines.append(im.crop(im.getchannel("A").getbbox()))
    w = max(i.width for i in lines)
    h = sum(i.height for i in lines) + 6
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    y = 0
    for i in lines:
        out.alpha_composite(i, ((w - i.width) // 2, y))
        y += i.height + 6
    k = 110 / out.height
    out = out.resize((round(out.width * k), round(out.height * k)), Image.LANCZOS)
    d = os.path.join(OUT, "images/storymenu/titles")
    os.makedirs(d, exist_ok=True)
    out.save(os.path.join(d, "unofficialstory.png"))


make_title()

save("data/levels/unofficialstory.json", {
    "version": "1.0.0", "name": "VS SONIC.EXE UNOFFICIAL", "visible": True,
    "songs": ["too-slow-unofficial", "you-cant-run-unofficial", "triple-trouble-unofficial",
              "final-escape-unofficial", "yourself-unofficial"],
    "background": "#000000", "titleAsset": "storymenu/titles/unofficialstory", "props": []})


# =================================================================== batch 2 (patch al)
# Cycles, Hellbent, Fate, Gotta Go (LORD X) and Godspeed (EXE). Each song's first stage and its main
# stage changes; the scripts' effects come later, checked against the user's videos.
use_folder("LORD X")


def lua_block(text, key):
    """the list under ['key'] = { ... } in a Lua table"""
    i = text.index(f"['{key}']")
    j = text.index("{", i)
    return hx_array("local blk = " + text[j:], "blk")


def prefix_anims(defs):
    for d in defs:
        if d.get("animation"):
            d["animation"] = [{"name": a["name"], "prefix": a.get("prefix") or a["name"],
                               "loop": a.get("looped", a.get("loop", False))} for a in d["animation"]]
    return defs


# ---- Cycles: stages/cycles_hill.lua (its picture list)
lua = stage_script("lord_x/stages/cycles_hill.lua")
st, slots = positions("lord_x/stages/cycles_hill.json", None)
b, f = split_front(hx_array(lua, "sprites"))
stage_file("cyclesUnoff", "Cycles (Unofficial)", st["defaultZoom"], b, f, slots, girl_hidden=True)
convert_song({"key": "cycles", "id": "cycles-unofficial", "name": "Cycles (Unofficial)", "stage": "cyclesUnoff",
              "chars": {"boy": "boy-unoff", "dad": convert_char("lordx"), "girl": ""}})

# ---- Hellbent: stages/hellbent.hx (bgDark; startwhite shows bgFirst and moves the fire walls up;
# changeBG shows bgHell with Lord X's second form; the looping video behind it isn't in yet)
hx = stage_script("lord_x/stages/hellbent.hx")
dark, first, hell = (prefix_anims(hx_array(hx, n)) for n in ("bgDark", "bgFirst", "bgHell"))
st, slots = positions("lord_x/stages/hellbent.json", None)
# the user's Hellbent video shows the guardians behind the throne 178 left and
# 110 higher than the script's numbers (lined up with the fire pillars, which match as written)
dark[0] = dict(dark[0], position=[dark[0]["position"][0] - 178, dark[0]["position"][1] - 110])
# (the throne picture's 557 lower is its cut: image_trims.json)
b, f = split_front(dark)
stage_file("hellbentUnoff", "Hellbent (Unofficial)", st["defaultZoom"], b, f, slots, girl_hidden=True)
fire = []
for d, dx in ((dark[2], 350), (dark[3], -350)):
    d = dict(d)
    d["position"] = [d["position"][0] + dx, d["position"][1] - 750]
    fire.append(d)
b2, f2 = split_front(first, visible=True)
fb, ff = split_front(fire)
stage_file("hellbentWhiteUnoff", "Hellbent (Unofficial, white)", 0.25, b2[:3] + fb + b2[3:], f2 + ff, slots,
           girl_hidden=True)
hb, hf = split_front(hell, visible=True)
hs = json.loads(json.dumps(slots))
hs["dad"][0] = set_position("hellbemnt", -700, 960)
hs["bf"][0] = set_position("bf-hellbent", 650, 1100)
# (the engine's camera handles changeBG itself: the user's video shows the zoom at about 0.7 until the
# chart's 0.35 tween)
stage_file("hellbentHellUnoff", "Hellbent (Unofficial, hell)", 0.7, hb, hf, hs, girl_hidden=True)


# the script's own pictures: the glowing eyes over Lord X's idle in the dark, and the white
# transformation face (trans) over everything; Cycles' eyes when the stage goes away
script_pic("characters/ojos", "hbeyes", atlas=True, folder="LORD X")
script_pic("characters/lordxtransition", "hbtrans", atlas=True, folder="LORD X")
script_pic("characters/ojos cycles", "cyeyes", folder="LORD X")


def hellbent_events(t, n, v1, v2):
    if n == "hellbentEvents" and v1 == "startwhite":
        # (camGame.zoom = 0.25 and cam.OGZoom = 0.25: the camera's own zoom from then on)
        return [("ChangeStage", "hellbentWhiteUnoff", ""), ("SetOGZoom", "0.25", ""), (n, v1, v2)]
    if n == "hellbentEvents" and v1 == "changeBG":
        return [("ChangeStage", "hellbentHellUnoff", ""), ("Change Character", "dad", "hellbemnt"),
                ("Change Character", "bf", "bf-hellbent"), ("videoLoop", "hellbebt-1", ""), ("charAlpha", "bf", "1"), (n, v1, v2)]
    return None


convert_song({"key": "hellbent", "id": "hellbent-unofficial", "name": "Hellbent (Unofficial)", "stage": "hellbentUnoff",
              "rewrite": hellbent_events, "extra_events": [(0, "charAlpha", "bf", "0")],
              "chars": {"boy": "boy-unoff", "dad": convert_char("hellbentintro"), "girl": ""}})

# ---- Fate: stages/fate.lua. Its intro plays on black until stageMode 1 (the covers room, Lord X
# rotting), 2 is the void, 3 the final ground.
lua = stage_script("lord_x/stages/fate.lua")
st, slots = positions("lord_x/stages/fate.json", None)
stage_file("fateUnoff", "Fate (Unofficial)", st["defaultZoom"], [], [], slots, girl_hidden=True)
bg1 = [dict(d, alpha=(0.2 if d["name"] == "nieblia" else 1)) for d in lua_block(lua, "BG1") if d["name"] != "redOverlay"]
b, f = split_front(bg1)
# fate.lua's stageMode moves the characters it has just changed: 1: dad y + 60, Boy (-210, +60 + 65);
# 2: fresh ones back on their spots; 3: Boy (-500, -620), dad (-500, -840). (fix10: left out before, so
# Boy stood about 150 to the right of the video's Boy at 1:23 and 1:51)
_, s1 = positions("lord_x/stages/fate.json", None, {"bf": [-210, 125], "dad": [0, 60]})
_, s3 = positions("lord_x/stages/fate.json", None, {"bf": [-500, -620], "dad": [-500, -840]})
stage_file("fate1Unoff", "Fate (Unofficial, 1)", st["defaultZoom"], b, f, s1)
stage_file("fate2Unoff", "Fate (Unofficial, 2)", st["defaultZoom"], [], [], slots, girl_hidden=True)
b, f = split_front([dict(d, alpha=1) for d in lua_block(lua, "BG2")])
stage_file("fate3Unoff", "Fate (Unofficial, 3)", st["defaultZoom"], b, f, s3, girl_hidden=True)
FATE = {"1": ("fate1Unoff", [("dad", "lord x podrido"), ("bf", "bf085")]),
        "2": ("fate2Unoff", [("bf", "bfo")]),
        "3": ("fate3Unoff", [("dad", "lord x p3largo"), ("bf", "bf-perspective-right")])}


def fate_events(t, n, v1, v2):
    if n == "fateEvents" and v1 == "songEvents" and v2.strip() == "killing myself":
        # (the screaming Lord X of the BSOD ending: one long animation, "jarona")
        return [("Change Character", "dad", "lord x p3scream"), (n, v1, v2)]
    if n == "fateEvents" and v1 == "stageMode" and v2.strip() in FATE:
        sid, swaps = FATE[v2.strip()]
        # (fate.lua's stageMode moves the camera's spots too: "Set customCamera Position")
        cams = {"1": [("bf", "2190, 1350"), ("dad", "1470, 1350")],
                "3": [("bf", "1620, 850"), ("dad", "870, 450"), ("middle", "1280, 740")]}.get(v2.strip(), [])
        zooms = {"1": [("MiddleZoom", "0.3")], "3": [("MiddleZoom", "0.55")]}.get(v2.strip(), [])
        return ([("ChangeStage", sid, "")] + [("Change Character", a, b) for a, b in swaps]
                + [("Set customCamera Position", a, b) for a, b in cams]
                + [("Set customCamera Zoom", a, b) for a, b in zooms] + [(n, v1, v2)])
    return None


# Fate's script pictures (stages/fate.lua, fate.hx, data/fate/getoutofmyhead.lua)
for _src, _name, _atl in [("characters/bf void", "bfvoid", True), ("characters/mordida", "mordida", True),
                          ("fate/illegalinstruction", "fateillegal", False), ("fate/spacebar", "spacebar", True),
                          ("fate/overlay", "fateoverlay", False), ("fate/fog", "fatefog", False),
                          ("fate/eas", "fateeas", False), ("fate/bluescreen", "bluescreen", False),
                          ("daSTAT", "dastat", True), ("fate/lets-begin/lets_pixel", "letspixel", False),
                          ("fate/lets-begin/lets_normal", "letsnormal", False),
                          ("fate/lets-begin/begin_pixel", "beginpixel", False),
                          ("fate/lets-begin/begin_normal", "beginnormal", False)]:
    script_pic(_src, _name, atlas=_atl)


def script_atlas(path, name, anims):
    """an Animate atlas a script shows, drawn as a Sparrow sheet into images/unoff/script/<name>"""
    rel, _a, _x, _y = atlas_sparrow(path, anims)
    if not rel:
        print("script atlas failed", path)
        return
    dst = os.path.join(OUT, "images", "unoff", "script", name)
    shutil.move(os.path.join(OUT, "images", rel + ".png"), dst + ".png")
    shutil.move(os.path.join(OUT, "images", rel + ".xml"), dst + ".xml")


# the dodge's sounds: the whip (the mod's), and a metronome tick (Psych's own, not in the mod's files: a
# short click made here)
_snd = os.path.join(OUT, "sounds", "unoff")
os.makedirs(_snd, exist_ok=True)
shutil.copyfile(os.path.join(SM, "sounds", "fatewhip.ogg"), os.path.join(_snd, "fatewhip.ogg"))
import subprocess  # noqa: E402
subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "lavfi", "-i",
                "sine=frequency=1800:duration=0.04", "-af", "afade=t=out:st=0:d=0.04,volume=0.8",
                "-c:a", "libvorbis", os.path.join(_snd, "metronome_tick.ogg")], check=True)
copy_atlas("fate/fate")  # (the rings of the exes, an Animate atlas: images/unoff/lordx/fate/fate)
convert_song({"key": "fate", "id": "fate-unofficial", "name": "Fate (Unofficial)", "stage": "fateUnoff",
              "rewrite": fate_events, "zoom_hold": True, "custom_zoom": True,
              "chars": {"boy": "boy-unoff", "dad": convert_char("lord x v1"), "girl": convert_char("lord x m")}})

# ---- Gotta Go: stages/gottago.hx (the moving sky and the giant ring; the player's character is hidden,
# the opponent's notes are off screen)
st, slots = positions("lord_x/stages/gottago.json", None)
# (ring.scale.set(0.65, 0.65) then ring.updateHitbox(): the corner stays at -1100, -310)
ring = make_prop({"name": "ring", "path": "gottago/ring", "position": [-1100, -310], "scale": [0.65, 0.65, True]}, 0)
stage_file("gottaGoUnoff", "Gotta Go (Unofficial)", st["defaultZoom"],
           backdrop("bg", "gottago/bg", -600, 0.9, 0.6, -1500) + [ring], [], slots, girl_hidden=True)
script_pic("gottago/gottagolyrics", "gottagolyrics", atlas=True)
script_pic("gottago/illegalinstruction", "illegalinstruction")
convert_song({"key": "gotta-go", "id": "gotta-go-unofficial", "name": "Gotta Go (Unofficial)", "stage": "gottaGoUnoff",
              "extra_events": [(0, "charAlpha", "bf", "0")],
              "chars": {"boy": "boy-unoff", "dad": convert_char("RedGlove"), "girl": ""}})

# ---- Godspeed: stages/god.lua (the running layers are backdrops moving left; the fires and totems
# come with its script)
use_folder("EXE")
st, slots = positions("exe/stages/god.json", None)
sky = make_prop({"name": "sky", "path": "god/son", "x": -2950, "y": -1200, "scaleX": 3.5, "scaleY": 3.5,
                 "scrollX": 0.05, "scrollY": 0.05}, 0)
grad = make_prop({"name": "grad", "path": "god/grad", "x": -1500, "y": -500, "scaleX": 5500, "scaleY": 2}, 0)
# (the fires: FIRE 2 backdrops 5 spacing apart, 1.5 x 3 big unless given; they rise when godEvents fireappear)
def god_fire(n, vx, y, scroll, sc=None):
    sx, sy = (sc, sc) if sc else (1.5, 3)
    return backdrop(f"fire{n}", "god/FIRE 2", y, sx, scroll, vx, x=0, spacing=-5, sy=sy, anim="fire", frame_w=631)


back = [sky] + backdrop("mount00", "god/mount1", -300, 2, 0.2, -2000) + god_fire(1, -2000, -1300 + 1200, 0.3, 5) \
    + backdrop("mount0", "god/mount1", -100, 1.5, 0.5, -3000) + backdrop("mount1", "god/mount1", -300, 1.5, 0.6, -4000) \
    + god_fire(2, -5000, -300 + 1200, 0.8) + backdrop("mount2", "god/mount2", 200, 1, 0.8, -5000) + [grad] \
    + god_fire(3, -6000, 0 + 1200, 1) \
    + backdrop("totema", "god/totems/totem1-2", -1000, 1.25, 0.9, -6000, x=-10000, spacing=12000) \
    + backdrop("totem2a", "god/totems/totem2-2", -1000, 1.25, 0.9, -6000, x=-2000, spacing=12000) \
    + backdrop("trees1", "god/1", 200, 1.3, 1, -6000, x=5000, spacing=12000) \
    + backdrop("floor1", "god/floor", 100, 0.9, 1, -6000)
# Knuckles flying beside Boyfriend (characters/k, under him)
knux = make_prop({"name": "metal", "path": "characters/k", "x": 2130, "y": 350,
                  "animation": [{"name": "idle", "prefix": "S\u00edmbolo 100", "fps": 24, "loop": True}]}, 0)
back = back + ([knux] if knux else [])
front = backdrop("totem", "god/totems/totem1-2", -3500, 3.5, 1, -8000, x=0, spacing=10000) \
    + backdrop("totem2", "god/totems/totem2-2", -3500, 3.5, 1, -8000, x=20000, spacing=10000) \
    + backdrop("trees2", "god/1", 280, 1.5, 1.2, -7500, x=10000, spacing=12000) \
    + backdrop("floor2", "god/floor", 180, 1.1, 1.2, -7500) + god_fire(4, -7500, 340 + 1200, 1.2) \
    + backdrop("trees3", "god/1", 360, 1.7, 1.4, -9000, x=15000, spacing=12000) \
    + backdrop("floor3", "god/floor", 260, 1.3, 1.4, -9000)
stage_file("godspeedUnoff", "Godspeed (Unofficial)", st["defaultZoom"], back, front, slots, girl_hidden=True)
# (stages/god.lua starts the "good speed" video over everything as the song is made)
# godEvents exeSpeak: a line of data/godspeed/exeSpeak.txt each time, none twice until all are used
# (the mod picks at random; here they're shuffled once, the same way every time)
_lines = [ln.strip().replace("$", "\n") for ln in open(res("exe/data/godspeed/exeSpeak.txt"), encoding="utf-8-sig").read().splitlines() if ln.strip()]
_order = sorted(range(len(_lines)), key=lambda i: (i * 7919) % 101)
_said = [0]


def god_events(t, n, v1, v2):
    if n == "Video Player":
        return []
    if n == "godEvents" and v1 in ("exeSpeak", "exeSpeakShort"):
        line = _lines[_order[_said[0] % len(_lines)]]
        _said[0] += 1
        return [(n, v1, line)]
    return None


convert_song({"key": "godspeed", "id": "godspeed-unofficial", "name": "Godspeed (Unofficial)", "stage": "godspeedUnoff", "rewrite": god_events,
              # (the chart's "Video Player" at the start does nothing in the mod: its folder has no such
              # event, and god.lua only loads the video; godEvents "cinematica" plays it, without sound)
              "chars": {"boy": convert_char("bfgf", player=True), "dad": convert_char("GOD"), "girl": ""}})

save("data/levels/unofficiallordx.json", {
    "version": "1.0.0", "name": "LORD X (UNOFFICIAL)", "visible": False,
    "songs": ["cycles-unofficial", "hellbent-unofficial", "fate-unofficial", "gotta-go-unofficial", "godspeed-unofficial"],
    "background": "#000000", "titleAsset": "storymenu/titles/unofficialstory", "props": []})



# ================================================================== batch 3 (patch am)
def bg_defs(defs, skip=()):
    """a BackgroundSprite list (Haxe) as (back, front) props: backdrop entries become moving copies,
    layer 'top' and front go in front"""
    back, front = [], []
    for i, sp in enumerate(defs):
        if not sp or sp.get("path") in skip:
            continue
        to = front if (sp.get("front") or sp.get("layer") == "top") else back
        if sp.get("backdrop"):
            sc = sp.get("scale") or [1, 1]
            sx = sc[0] if isinstance(sc, list) else sc
            sc_r = (sp.get("scroll") or [1, 1])[0]
            vx = (sp["backdrop"][1] or [0, 0])[0] if len(sp["backdrop"]) > 1 else 0
            x, y = sp.get("position", [0, 0])[:2]
            to += backdrop(f"bd{len(back) + len(front)}", sp["path"], y, sx, sc_r, vx, sp.get("alpha", 1), x=x - 2000)
            continue
        if not sp.get("name") and not sp.get("tag"):
            # (named by its picture, so a song script can find it: Faker's moon and sunshine)
            base = os.path.basename(sp["path"])
            names = {q.get("name") for q in back + front if q}
            sp = dict(sp, name=base if base not in names else f"{base}{i}")
        p = make_prop(sp, 0)
        if p:
            to.append(p)
    return back, front


def lua_defs(text, var, folder, default_scale=2):
    """a Lua stage's picture list ({name, path, x, y, scroll, scale, front}) as BackgroundSprite-like dicts"""
    out = []
    for e in hx_array(text, var):
        s = e.get("scale", default_scale)
        out.append({"name": e["name"], "path": folder + e["path"], "x": e.get("x", 0), "y": e.get("y", 0),
                    "scaleX": e.get("scaleX", s), "scaleY": e.get("scaleY", s),
                    "scrollX": e.get("scroll", 1), "scrollY": e.get("scroll", 1),
                    "front": e.get("front", False), "alpha": e.get("alpha", 1)})
    return out


def common_events(t, n, v1, v2):
    if n == "Alt Idle Animation":
        return [("idleSuffix", v1, v2)]
    if n == "attack":
        return [("Play Animation", "attack", "dad")]
    return None


use_folder("EXE")
# ---- Faker: stages/faker.hx (the sky, the backdrop clouds, the foreground and its glow)
hx = stage_script("exe/stages/faker.hx")
st, slots = positions("exe/stages/faker.json", None)
b, f = bg_defs(hx_array(hx, "faker"))
stage_file("fakerUnoff", "Faker (Unofficial)", st["defaultZoom"], b, f, slots)


def faker_events(t, n, v1, v2):
    if n == "transform":
        return [("singSuffix", "dad", "-final"), (n, v1, v2)]
    return common_events(t, n, v1, v2)


convert_song({"key": "faker", "id": "faker-unofficial", "name": "Faker (Unofficial)", "stage": "fakerUnoff",
              "rewrite": faker_events,
              "chars": {"boy": convert_char("bf-faker", player=True), "dad": convert_char("faker"),
                        "girl": convert_char("gf-faker")}})

# ---- Black Sun: stages/exe.lua (cambiarsolxd lowers the sun: a second stage)
lua = stage_script("exe/stages/exe.lua")
st, slots = positions("exe/stages/exe.json", None)
defs = lua_defs(lua, "exe", "black sun/")
b, f = split_front(defs)
stage_file("blackSunUnoff", "Black Sun (Unofficial)", 0.45, b, f, slots, girl_hidden=True)
b, f = split_front([dict(d, y=-1400) if d["name"] in ("6", "7") else d for d in defs])
stage_file("blackSun2Unoff", "Black Sun (Unofficial, 2)", 0.45, b, f, slots, girl_hidden=True)


def black_sun_events(t, n, v1, v2):
    if n == "cambiarsolxd":
        return [("ChangeStage", "blackSun2Unoff", ""), (n, v1, v2)]
    return common_events(t, n, v1, v2)


script_pic("black sun/tentacles", "tentacles", atlas=True)
convert_song({"key": "black-sun", "id": "black-sun-unofficial", "name": "Black Sun (Unofficial)", "stage": "blackSunUnoff",
              "rewrite": black_sun_events, "kinds": {"Sustain Animation": ""},
              # (no Girl at all: the user asked for her to be gone from Black Sun)
              "chars": {"boy": convert_char("bf-exe", player=True), "dad": convert_char("exe"), "girl": ""}})

# ---- Hedge and Manual Blast: stages/hog.hx (hogBG; Manual Blast's mbscorched switches to scorchedBG)
use_folder("HOG")
hx = stage_script("hog/stages/hog.hx")
st, slots = positions("hog/stages/hog.json", None)
# (the hill, Tails and Knuckles are Animate atlases the script draws whole, with all their animations)
HOG_ATLASES = ("bg/normal/hill", "characters/tailsatlas", "characters/knuxatlas")
b, f = bg_defs(hx_array(hx, "hogBG"), skip=HOG_ATLASES)
stage_file("hogUnoff", "Hedge (Unofficial)", st["defaultZoom"], b, f, slots)
b, f = bg_defs(hx_array(hx, "scorchedBG"))
stage_file("hogScorchedUnoff", "Manual Blast (Unofficial, scorched)", st["defaultZoom"], b, f, slots)
for _a in HOG_ATLASES:
    copy_atlas(_a)
for _src, _name in (("bg/normal/bgg", "hedgebgg"), ("bg/normal/fgg", "hedgefgg"), ("bg/evil/logo", "mblogo"),
                    ("bg/evil/illegalinstruction", "mbillegal")):
    script_pic(_src, _name)
HOG_KINDS = {"Fake Note": "unofffake", "Miss Note": "unoffoptional", "Glitch Note": "unoffglitch", "Red Ring": "unoffredring",
             "Yellow Ring": "unoffyellowring", "Glitch Anim": "unoffglitchanim"}
for nk, pic in (("unoffglitch", "glitch-note"), ("unoffredring", "red-ring"), ("unoffyellowring", "yellow-ring")):
    d = os.path.join(OUT, "images", "notekinds", nk)
    os.makedirs(d, exist_ok=True)
    to_png(os.path.join(SM, "images", "noteSkins", pic + ".webp"), os.path.join(d, pic + ".png"))
    shutil.copyfile(os.path.join(SM, "images", "noteSkins", pic + ".xml"), os.path.join(d, pic + ".xml"))
    save(f"data/notestyles/{nk}.json", {"version": "1.0.0", "name": nk, "fallback": "funkin",
                                        "assets": {"note": {"assetPath": f"notekinds/{nk}/{pic}", "scale": 0.7,
                                                            "animated": nk == "unoffglitch",
                                                            "data": {"left": {"prefix": "purple"}, "down": {"prefix": "blue"},
                                                                     "up": {"prefix": "green"}, "right": {"prefix": "red"}}}}})


def mb_events(t, n, v1, v2):
    if n == "sexxxxxx" and v1 == "mbscorched":
        return [("ChangeStage", "hogScorchedUnoff", ""), (n, v1, v2)]
    if n == "sexxxxxx" and v1 == "newcampositions":
        # (hog.hx moves the camera's spots: DAD 400,-200, BF 900,350, middle 600,150)
        return [("Set customCamera Position", "dad", "400, -200"), ("Set customCamera Position", "bf", "900, 350"),
                ("Set customCamera Position", "middle", "600, 150"), (n, v1, v2)]
    return common_events(t, n, v1, v2)


hog_chars = {"boy": convert_char("bfh", player=True), "dad": convert_char("hog"), "girl": convert_char("gfh")}
convert_song({"key": "hedge", "id": "hedge-unofficial", "name": "Hedge (Unofficial)", "stage": "hogUnoff",
              "rewrite": common_events, "kinds": HOG_KINDS, "chars": hog_chars})
convert_song({"key": "manual-blast", "id": "manual-blast-unofficial", "name": "Manual Blast (Unofficial)",
              "stage": "hogUnoff", "rewrite": mb_events, "kinds": HOG_KINDS, "chars": hog_chars})

def hollow_camera(events):
    """fix10c, from the Hollow video (video time = song time): from 1:10.4 until the dive at 1:26.4 the
    camera sits still on the middle spot at MiddleZoom (0.4, then the plain 0.5 at 1:18.9) while both
    sing; when the dive ends at 1:27.5 it eases back to OGZoom 0.6 and glides to each singer (Psych's
    camera follow, seen mid-pan at 1:27 and 1:32), so this song's focus moves aren't instant."""
    out = []
    for e in events:
        t, k, v = e["t"], e["e"], e.get("v")
        if k == "FocusCamera":
            v["ease"] = "INSTANT" if t <= 0 else "CLASSIC"
            if abs(t - 70400) < 2:
                v["x"], v["y"] = 1970, 1050
            elif 70400 < t < 86000:
                continue
        if k == "UnoffEvent" and v.get("name") == "section" and 70390 < t < 86390:
            v["v2"] = "middle"
        if k == "ZoomCamera" and abs(t - 70400) < 2:
            v["zoom"] = 0.4
        out.append(e)
    out.append({"t": 87466.6666666667, "e": "ZoomCamera",
                "v": {"zoom": 0.6, "duration": 15, "ease": "expoOut", "mode": "direct"}})
    return out


# ---- Hollow: stages/hollow.hx (False Sonic and the robot come in with its script)
use_folder("DEVOID")
hx = stage_script("devoid/stages/hollow.hx")
st, slots = positions("devoid/stages/hollow.json", None)
b, f = bg_defs(hx_array(hx, "bg"), skip=("hollow/FalseSonicBro", "hollow/falsebot"))
stage_file("hollowUnoff", "Hollow (Unofficial)", st["defaultZoom"], b, f, slots, girl_hidden=True)
for _i in range(1, 5):
    script_pic(f"hollow/renders/Intro-{_i}", f"hollowintro{_i}")
# the badniks, the robot and False Sonic (Animate atlases the script draws)
for _a in ("hollow/badnick", "hollow/falsebot", "hollow/FalseSonicBro"):
    copy_atlas(_a)
convert_song({"key": "hollow", "id": "hollow-unofficial", "name": "Hollow (Unofficial)", "stage": "hollowUnoff",
              "rewrite": common_events, "post": hollow_camera,
              "chars": {"boy": "boy-unoff", "dad": convert_char("devoid"), "girl": ""}})

save("data/levels/unofficialexe3.json", {
    "version": "1.0.0", "name": "SONIC.EXE (UNOFFICIAL)", "visible": False,
    "songs": ["faker-unofficial", "black-sun-unofficial", "hedge-unofficial", "manual-blast-unofficial", "hollow-unofficial"],
    "background": "#000000", "titleAsset": "storymenu/titles/unofficialstory", "props": []})
# each character's health bar colour (Psych's healthbar_colors), for Unofficial.luau's bar
save("unoff_barcolors.json", {cid: c.get("healthbar_colors") for cid, c in CHAR_DONE.items()
                              if isinstance(c, dict) and c.get("healthbar_colors")})
print("characters", sorted(CHAR_DONE))

# the mod's own pause menu (assets/exe/pause, from the game's 7z: not in contents): its pixel pictures,
# every song's mini Sonic(s) and the pause music; UnoffPause.luau lays them out
PAUSE_SRC = "/home/user/unoff_work/pause_x/unofficial-windows-hotfix4b/assets/exe"
if os.path.isdir(PAUSE_SRC):
    _pd = os.path.join(OUT, "images", "unoff", "script")
    for _p in ("continue", "restart", "options", "exit", "selected", "separator", "pauseText", "pauseText-normal"):
        to_png(os.path.join(PAUSE_SRC, "pause", _p + ".webp"), os.path.join(_pd, "pause_" + _p.replace("-", "_") + ".png"))
    _ported = ("too-slow", "you-cant-run", "triple-trouble", "final-escape", "yourself", "cycles", "hellbent", "fate",
               "gotta-go", "godspeed", "faker", "black-sun", "hedge", "manual-blast", "hollow")
    for _f in sorted(os.listdir(os.path.join(PAUSE_SRC, "pause", "mini-sonics"))):
        _n = _f[:-5]
        if re.sub(r"-\d+$", "", _n) in _ported:
            to_png(os.path.join(PAUSE_SRC, "pause", "mini-sonics", _f),
                   os.path.join(_pd, "pausemini_" + _n.replace("-", "_") + ".png"))
    shutil.copyfile(os.path.join(PAUSE_SRC, "music", "pause.ogg"), os.path.join(OUT, "sounds", "unoff", "unoffpausemusic.ogg"))
    # BOTPLAY for the menu (the user asked for Botplay in every custom pause menu, 2026-12-31): the mod has no
    # such word, so it's spelled in the menu's own 7 x 11 letters, cut from its words (O, T, P, A, N) and, for
    # the letters it never uses (B, L, Y), drawn in the same two colors and shadow; "BOTPLAY ON" while it's on
    _w = {k: Image.open(os.path.join(_pd, "pause_" + k + ".png")).convert("RGBA") for k in ("options", "restart")}
    def _cut(word, i):
        return _w[word].crop((i * 8, 0, i * 8 + 7, 11))
    _A, _B = (248, 253, 249, 255), (179, 178, 222, 255)
    def _draw(rows):
        im = Image.new("RGBA", (7, 11), (0, 0, 0, 0))
        for y, r in enumerate(rows):
            for x, ch in enumerate(r):
                if ch in "AB":
                    im.putpixel((x, y), _A if ch == "A" else _B)
        return im
    _glyph = {
        "O": _cut("options", 0), "P": _cut("options", 1), "T": _cut("options", 2), "N": _cut("options", 5),
        "A": _cut("restart", 4),
        "B": _draw(["AAAAAB.", "AAAAAAB", "AABBAAB", "AAB.AAB", "AAAAAB.", "AAAAAB.", "AABBAAB", "AAB.AAB",
                    "AAAAAAB", "AAAAAB.", "BBBBBB."]),
        "L": _draw(["AAB....", "AAB....", "AAB....", "AAB....", "AAB....", "AAB....", "AAB....", "AAB....",
                    "AAAAAAB", "AAAAAAB", "BBBBBBB"]),
        "Y": _draw(["AAB.AAB", "AAB.AAB", "AAB.AAB", "AABBAAB", "AAAAAAB", ".AAAAB.", "..AAB..", "..AAB..",
                    "..AAB..", "..AAB..", "..BBB.."]),
    }
    for _name, _text in (("pause_botplay", "BOTPLAY"), ("pause_botplay_on", "BOTPLAY ON")):
        _xs, _x = [], 0
        for _c in _text:
            if _c == " ":
                _x += 1
                continue
            _xs.append((_x, _glyph[_c]))
            _x += 8
        _im = Image.new("RGBA", (_x - 1, 11), (0, 0, 0, 0))
        for _x0, _g in _xs:
            _im.alpha_composite(_g, (_x0, 0))
        _im.save(os.path.join(_pd, _name + ".png"))

# ---- You Can't Run's Sonic-style pixel HUD (data/you-cant-run/sonichud.lua, beats 132 to 200): its
# pixelUI pictures packed in one sheet (a sparrow xml), so the score, time, misses and health figures
# are frames of one upload
_PUI = os.path.join(GAME, "contents", "STORY MODE", "images", "pixelUI")
if os.path.isdir(_PUI):
    _pieces = [("lscore", "score"), ("ltime", "time"), ("lmiss", "misses"), ("lmalt", "misses-alt"), ("lhealth", "health")]
    _imgs = [(n, Image.open(os.path.join(_PUI, f + ".webp")).convert("RGBA")) for n, f in _pieces]
    _nums = Image.open(os.path.join(_PUI, "numbers.webp")).convert("RGBA")
    for _i in range(13):
        _imgs.append((f"n{_i:02d}", _nums.crop((_i * 10, 0, _i * 10 + 10, 11))))
    _w = sum(im.width + 2 for _, im in _imgs)
    _h = max(im.height for _, im in _imgs)
    _sheet = Image.new("RGBA", (_w, _h), (0, 0, 0, 0))
    _xml, _x = ['<?xml version="1.0" encoding="utf-8"?>', '<TextureAtlas imagePath="ycrhud.png">'], 0
    for _n, _im in _imgs:
        _sheet.paste(_im, (_x, 0))
        _xml.append(f'\t<SubTexture name="{_n}0000" x="{_x}" y="0" width="{_im.width}" height="{_im.height}"/>')
        _x += _im.width + 2
    _xml.append("</TextureAtlas>")
    _pd = os.path.join(OUT, "images", "unoff", "script")
    os.makedirs(_pd, exist_ok=True)
    _sheet.save(os.path.join(_pd, "ycrhud.png"))
    open(os.path.join(_pd, "ycrhud.xml"), "w").write("\n".join(_xml) + "\n")
    print("ok ycr pixel hud sheet", _sheet.size)

# ---- Triple Trouble's own ring receptor, ring notes and counter (noteSkins/ring, tt/Counter): grey ring
# receptor, gold ring notes (Unofficial's, not Rerun's)
for _src, _dst in (("noteSkins/ring", "ttring"), ("tt/Counter", "ttcounter")):
    _p = os.path.join(GAME, "contents", "STORY MODE", "images", _src + ".webp")
    if os.path.isfile(_p):
        to_png(_p, os.path.join(OUT, "images", "unoff", "script", _dst + ".png"))
        _x = os.path.join(GAME, "contents", "STORY MODE", "images", _src + ".xml")
        if os.path.isfile(_x):
            _t = open(_x, encoding="utf-8-sig").read().replace('imagePath="ring.png"', 'imagePath="ttring.png"')
            open(os.path.join(OUT, "images", "unoff", "script", _dst + ".xml"), "w").write(_t)
