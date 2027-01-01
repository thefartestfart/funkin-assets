#!/usr/bin/env python3
"""
build_assets.py - turns a Funkin build's menu assets into Roblox-ready files.

Usage (on the PC that has the game):
    pip install pillow
    python tools/build_assets.py "C:\\Users\\you\\...\\funkin-windows-64bit"

Options:
    --no-song-audio          skip copying song audio
    --full                   redo every picture and sound (normally only new or changed ones are redone;
                             the record of what was made is .build_cache.json)
    --import-charts FOLDER   also import Psych Engine and Codename Engine songs from a mod folder
                             (their charts are kept as they are; the game converts them)

What it does:
  1. Finds every file listed in tools/menu_manifest.json inside the build
     (looks in mods/<any mod>/..., then assets/..., assets/preload/..., assets/shared/...).
  2. Spritesheets (PNG + Sparrow XML): cuts out each frame and repacks them onto
     pages no bigger than 1024 x 1024 (Roblox shrinks anything bigger), then writes
     src/shared/Atlases/<folder>/<name>.luau with each frame's position.
  3. Plain images: splits anything bigger than 1024 px into tiles and writes
     src/shared/Images/<name>.luau.
  4. Grid spritesheets (one picture cut into equal frames): same as 2.
  5. Adobe Animate texture atlases (a folder with Animation.json + spritemap): works out
     what is drawn on every frame and writes src/shared/Animate/<name>.luau.
  6. Copies the sounds and music, and turns text files (like introText.txt) into
     src/shared/Data/<name>.luau.
  6b. Story mode: reads every level in data/levels/*.json and every song's
     data/songs/<song>/<song>-metadata*.json, writes them to src/shared/Data/Levels and
     src/shared/Data/Songs, and converts the pictures each level uses (title, props,
     background) plus the story menu's arrows and difficulty pictures.
  7. Everything to upload ends up in  upload/images  and  upload/audio.
  8. Rewrites src/shared/AssetIds.luau with one line per uploaded file, keeping
     any IDs you already filled in.

After uploading each file to Roblox, put its ID in AssetIds.luau, like
    ["mainmenu_storymode_1"] = "rbxassetid://1234567890",
"""

import glob
import hashlib
import json
import copy
import math
import os
import re
import shutil
import sys
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from names import clean, clean_path, clean_text, drop_words  # noqa: E402  (renames erect, bf, gf, swear words...)

try:
    from PIL import Image, ImageChops
    # a sheet scaled back to full size can pass Pillow's default 179 million pixel guard
    Image.MAX_IMAGE_PIXELS = 400_000_000
except ImportError:
    sys.exit("This tool needs Pillow. Install it with:  pip install pillow")

MAX_PAGE = 1024  # Roblox's biggest image size
PADDING = 2      # empty pixels between frames so they don't bleed into each other
SLANT_BAKE = {"images/characters/skyManifest"}
# atlases whose masked layers are cut by their mask at build time (Roblox can't clip one picture by
# another). The cut pieces go on pages of their own after the old ones, so pages already uploaded stay
# the same. Xenophanes' laugh (You Can't Run) draws his mouth's red inside through a mask.
CLIP_BAKE = {"images/unoff/characters/atlasxeno"}
CLIP_BAKE_ON = {"on": False}  # atlases whose slanted pieces are baked (see build_animate)

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
SRC_SHARED = os.path.join(PROJECT, "src", "shared")
UPLOAD = os.path.join(PROJECT, "upload")


def key_for(rel):
    """images/mainmenu/storymode -> mainmenu_storymode (cleaned: images/characters/BOYFRIEND -> characters_BOYCLASSIC)"""
    parts = rel.replace("\\", "/").split("/")
    if parts[0] in ("images", "sounds", "music"):
        parts = parts[1:]
    return clean("_".join(parts))


# a V-Slice mod keeps the shared library's files in shared/ (and preload's in preload/)
MOD_LIBS = ("", "shared", "preload")


def find_in_build(build, rel, ext):
    """Return the path of rel+ext inside the build, preferring mods over base assets."""
    rel = rel.replace("\\", "/")
    found = []
    mods = os.path.join(build, "mods")
    if os.path.isdir(mods):
        for mod in sorted(os.listdir(mods)):
            for lib in MOD_LIBS:
                p = os.path.join(mods, mod, lib, rel + ext)
                if os.path.isfile(p):
                    found.append(p)
    for base in ("assets", os.path.join("assets", "preload"), os.path.join("assets", "shared"), ""):
        p = os.path.join(build, base, rel + ext)
        if os.path.isfile(p):
            found.append(p)
    if not found and os.path.isdir(mods):
        # mods are made on Windows, where Sh-BF.png answers for sh-bf: try the mod files whatever their case
        for mod in sorted(os.listdir(mods)):
            for lib in MOD_LIBS:
                p = _case_insensitive(os.path.join(mods, mod, lib), rel + ext)
                if p:
                    found.append(p)
    if not found:
        return None
    if len(found) > 1:
        print(f"   note: {rel}{ext} exists in more than one place, using {found[0]}")
    return found[0]


_LISTINGS = {}


def _case_insensitive(root, rel):
    """root/rel with each part of rel matched without regard to case, or None."""
    cur = root
    for part in rel.split("/"):
        if not os.path.isdir(cur):
            return None
        names = _LISTINGS.get(cur)
        if names is None:
            names = {n.lower(): n for n in os.listdir(cur)}
            _LISTINGS[cur] = names
        real = names.get(part.lower())
        if real is None:
            return None
        cur = os.path.join(cur, real)
    return cur if os.path.isfile(cur) else None


def lua_str(s):
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_module(rel_path_in_shared, text):
    """Writes a module under src/shared. Its path and everything in it are cleaned (names.py),
    except the first "-- Generated by ... from <your file>" line, which names your own file."""
    raw = os.path.join(SRC_SHARED, rel_path_in_shared)
    out = os.path.join(SRC_SHARED, clean_path(rel_path_in_shared))
    if raw != out and os.path.isfile(raw):
        os.remove(raw)  # the same module under its old name, from an earlier run
    first, sep, rest = text.partition("\n")
    if first.startswith("-- Generated by"):
        text = first + sep + clean_text(rest)
    else:
        text = clean_text(text)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write(text)
    return out


# ---------------------------------------------------------------- spritesheets

def parse_sparrow(xml_path):
    with open(xml_path, "rb") as f:
        data = f.read()
    data = data.lstrip(b"\xef\xbb\xbf").lstrip()  # some sheets start with a blank line
    decl = data.find(b"<?xml")
    if decl > 0:
        data = data[decl:]  # a comment or stray text before the declaration (some mod sheets have one)
    try:
        root = ET.fromstring(data)
    except ET.ParseError:
        # some font sheets have a bare & or < in a name="..." (flixel reads them anyway)
        def fix_attr(m):
            v = re.sub(rb"&(?!(amp|lt|gt|quot|apos|#\d+|#x[0-9a-fA-F]+);)", b"&amp;", m.group(2))
            return m.group(1) + v.replace(b"<", b"&lt;") + b'"'
        data = re.sub(rb'((?:name|imagePath)=")([^"]*)"', fix_attr, data)
        root = ET.fromstring(data)
    frames = []
    for st in root.iter("SubTexture"):
        a = st.attrib
        x, y = int(float(a["x"])), int(float(a["y"]))
        w, h = int(float(a["width"])), int(float(a["height"]))
        rotated = a.get("rotated", "false").lower() == "true"
        if "frameX" in a:
            fx, fy = int(float(a["frameX"])), int(float(a["frameY"]))
            fw, fh = int(float(a["frameWidth"])), int(float(a["frameHeight"]))
        else:
            fx, fy, fw, fh = 0, 0, (h if rotated else w), (w if rotated else h)
        frames.append(dict(name=a["name"], x=x, y=y, w=w, h=h, rotated=rotated, fx=fx, fy=fy, fw=fw, fh=fh))
    return frames


def shelf_pack(sizes, page_size):
    """sizes: list of (w, h). Returns list of (page, x, y) and number of pages. Simple shelf packer."""
    order = sorted(range(len(sizes)), key=lambda i: (-sizes[i][1], -sizes[i][0]))
    places = [None] * len(sizes)
    pages = []  # each page: dict(shelves=[(y, h, x_cursor)], y_cursor)
    for i in order:
        w, h = sizes[i]
        w += PADDING
        h += PADDING
        placed = False
        for pi, page in enumerate(pages):
            for si, (sy, sh, sx) in enumerate(page["shelves"]):
                if h <= sh and sx + w <= page_size:
                    places[i] = (pi, sx, sy)
                    page["shelves"][si] = (sy, sh, sx + w)
                    placed = True
                    break
            if placed:
                break
            if page["y"] + h <= page_size:
                places[i] = (pi, 0, page["y"])
                page["shelves"].append((page["y"], h, w))
                page["y"] += h
                placed = True
                break
        if not placed:
            pages.append({"shelves": [(0, h, w)], "y": h})
            places[i] = (len(pages) - 1, 0, 0)
    return places, len(pages)


def build_atlas(build, rel, ids_needed):
    png = find_in_build(build, rel, ".png")
    xml = find_in_build(build, rel, ".xml")
    if not png or not xml:
        print(f"!! MISSING spritesheet {rel}.png / .xml")
        return False
    return build_atlas_from(png, xml, rel, ids_needed)


def build_atlas_from(png, xml, rel, ids_needed):
    sheet = Image.open(png).convert("RGBA")
    frames = parse_sparrow(xml)
    if not frames:
        print(f"!! {rel}.xml has no frames")
        return False

    # cut out each unique frame (identical rectangles are stored once)
    unique = {}
    crops = []
    for fr in frames:
        k = (fr["x"], fr["y"], fr["w"], fr["h"], fr["rotated"])
        if k not in unique:
            img = sheet.crop((fr["x"], fr["y"], fr["x"] + fr["w"], fr["y"] + fr["h"]))
            if fr["rotated"]:
                # Sparrow stores rotated frames turned 90 degrees clockwise
                img = img.transpose(Image.Transpose.ROTATE_90)
            unique[k] = len(crops)
            crops.append(img)
        fr["crop"] = unique[k]

    frames_out = [dict(name=fr["name"], crop=fr["crop"], fx=fr["fx"], fy=fr["fy"], fw=fr["fw"], fh=fr["fh"],
                       ow=(fr["h"] if fr["rotated"] else fr["w"]), oh=(fr["w"] if fr["rotated"] else fr["h"])) for fr in frames]
    return write_packed_atlas(rel, crops, frames_out, ids_needed, f"{rel}.png + .xml")


def save_png(img, path):
    """Saves a picture for upload, but keeps the file already there when its pixels are the same,
    so a rebuild doesn't change the bytes of pictures that were already uploaded."""
    if os.path.isfile(path):
        try:
            old = Image.open(path)
            if old.size == img.size and old.convert("RGBA").tobytes() == img.convert("RGBA").tobytes():
                return
        except Exception:
            pass
    if img.width == 0 or img.height == 0:
        # a sheet with nothing on it (Sonic.exe Rerun's invisible girls): one clear pixel
        img = Image.new("RGBA", (1, 1), (0, 0, 0, 0))
    keep_old_upload(path)
    img.save(path)
    # remembered under the clean name too: upload files are renamed to it at the end of the run
    _SNAPSHOT["written"].add(os.path.join(os.path.dirname(os.path.abspath(path)), clean(os.path.basename(path))))


def save_pages(key, crops, places, page_count, ids_needed):
    page_imgs = []
    for p in range(page_count):
        used_w = max([places[i][1] + crops[i].width for i in range(len(crops)) if places[i][0] == p])
        used_h = max([places[i][2] + crops[i].height for i in range(len(crops)) if places[i][0] == p])
        page_imgs.append(Image.new("RGBA", (used_w, used_h), (0, 0, 0, 0)))
    for i, c in enumerate(crops):
        p, x, y = places[i]
        page_imgs[p].paste(c, (x, y))
    os.makedirs(os.path.join(UPLOAD, "images"), exist_ok=True)
    out = []
    for p, img in enumerate(page_imgs):
        pk = f"{key}_{p + 1}"
        save_png(img, os.path.join(UPLOAD, "images", pk + ".png"))
        out.append((pk, img.size))
        ids_needed["Images"].append(pk)
    return out


def write_packed_atlas(rel, crops, frames, ids_needed, what):
    """crops: unique frame pictures. frames: dicts with name, crop, fx, fy, fw, fh, ow, oh."""
    # shrink everything if one frame won't fit on a 1024 page
    biggest = max(max(c.size) for c in crops) + PADDING
    scale = 1.0
    if biggest > MAX_PAGE:
        scale = (MAX_PAGE - PADDING) / (biggest - PADDING)
        print(f"   note: {rel} has a frame bigger than {MAX_PAGE}px; scaling the sheet to {scale:.3f}x "
              f"(it is drawn at full size in game, just a bit softer)")
        crops = [c.resize((max(1, round(c.width * scale)), max(1, round(c.height * scale))), Image.LANCZOS) for c in crops]

    places, page_count = shelf_pack([c.size for c in crops], MAX_PAGE)
    page_keys = save_pages(key_for(rel), crops, places, page_count, ids_needed)

    lines = [
        f"-- Generated by tools/build_assets.py from {what}. Don't edit by hand; run the tool again.",
        "-- x, y, w, h: where the frame is on its page (page pixels)",
        "-- ox, oy, ow, oh: where it sits inside its full frame box, and its size (game pixels)",
        "-- fw, fh: the full frame box size (game pixels)",
        "return {",
        f"\tsource = {lua_str(rel)},",
        f"\tscale = {scale},",
        "\tpages = {",
    ]
    for pk, (w, h) in page_keys:
        lines.append(f"\t\t{{ key = {lua_str(pk)}, w = {w}, h = {h} }},")
    lines.append("\t},")
    lines.append("\tframes = {")
    for fr in frames:
        p, x, y = places[fr["crop"]]
        c = crops[fr["crop"]]
        lines.append(
            f"\t\t{{ name = {lua_str(fr['name'])}, page = {p + 1}, x = {x}, y = {y}, w = {c.width}, h = {c.height}, "
            f"ox = {-fr['fx']}, oy = {-fr['fy']}, ow = {fr['ow']}, oh = {fr['oh']}, fw = {fr['fw']}, fh = {fr['fh']} }},"
        )
    lines.append("\t},")
    lines.append("}")
    sub = rel.replace("\\", "/")
    if sub.startswith("images/"):
        sub = sub[len("images/"):]
    write_module(os.path.join("Atlases", *sub.split("/")) + ".luau", "\n".join(lines) + "\n")
    print(f"ok spritesheet {rel}: {len(frames)} frames, {len(crops)} unique, {page_count} page(s)")
    return True


# ---------------------------------------------------------------- plain images

def build_image(build, rel, ids_needed, img=None, source=None):
    """Cut a picture into upload tiles. img/source: a picture made here (rel is then its new name)."""
    if img is None:
        png = find_in_build(build, rel, ".png")
        if not png:
            print(f"!! MISSING image {rel}.png")
            return False
        img = Image.open(png).convert("RGBA")
    W, H = img.size
    cols = math.ceil(W / MAX_PAGE)
    rows = math.ceil(H / MAX_PAGE)
    tw = math.ceil(W / cols)
    th = math.ceil(H / rows)
    key = key_for(rel)
    os.makedirs(os.path.join(UPLOAD, "images"), exist_ok=True)
    tiles = []
    n = 0
    for r in range(rows):
        for c in range(cols):
            x0, y0 = c * tw, r * th
            x1, y1 = min(W, x0 + tw), min(H, y0 + th)
            n += 1
            tk = f"{key}_{n}"
            save_png(img.crop((x0, y0, x1, y1)), os.path.join(UPLOAD, "images", tk + ".png"))
            tiles.append((tk, x0, y0, x1 - x0, y1 - y0))
            ids_needed["Images"].append(tk)
    lines = [
        f"-- Generated by tools/build_assets.py from {source or rel + '.png'}. Don't edit by hand; run the tool again.",
        "return {",
        f"\tsource = {lua_str(rel)},",
        f"\twidth = {W},",
        f"\theight = {H},",
        "\ttiles = {",
    ]
    for tk, x, y, w, h in tiles:
        lines.append(f"\t\t{{ key = {lua_str(tk)}, x = {x}, y = {y}, w = {w}, h = {h} }},")
    lines.append("\t},")
    lines.append("}")
    sub = rel.replace("\\", "/")
    if sub.startswith("images/"):
        sub = sub[len("images/"):]
    write_module(os.path.join("Images", *sub.split("/")) + ".luau", "\n".join(lines) + "\n")
    print(f"ok image {rel}: {W}x{H}, {len(tiles)} tile(s)")
    return True


def _popup_image(build, rel, is_pixel, ids_needed):
    """A note style's rating or combo picture. A pixel style's file has "-pixel" at the end of its name
    (NoteStyle.buildJudgementSprite adds it), so that one is used when the plain one isn't there."""
    if is_pixel and not find_in_build(build, rel, ".png"):
        png = find_in_build(build, rel + "-pixel", ".png")
        if png:
            return build_image(build, rel, ids_needed, img=Image.open(png).convert("RGBA"),
                               source=os.path.relpath(png, build))
    return build_image(build, rel, ids_needed)


# ---------------------------------------------------------------- grid spritesheets

def build_grid(build, rel, frame_w, frame_h, ids_needed, png=None):
    """An image cut into equal frames, like flixel's loadGraphic(path, true, w, h).
    Frames are named "0", "1", ... left to right, top to bottom. png: the file, when it isn't at rel."""
    png = png or find_in_build(build, rel, ".png")
    if not png:
        print(f"!! MISSING image {rel}.png")
        return False
    img = Image.open(png).convert("RGBA")
    W, H = img.size
    fw = frame_w or W
    fh = frame_h or H
    crops = []
    for r in range(H // fh):
        for c in range(W // fw):
            crops.append(img.crop((c * fw, r * fh, c * fw + fw, r * fh + fh)))
    frames = [dict(name=str(i), crop=i, fx=0, fy=0, fw=fw, fh=fh, ow=fw, oh=fh) for i in range(len(crops))]
    return write_packed_atlas(rel, crops, frames, ids_needed, f"{rel}.png cut into {fw}x{fh} frames")


# ---------------------------------------------------------------- Adobe Animate texture atlases

LONG_KEYS = {
    "ANIMATION": "AN", "SYMBOL_DICTIONARY": "SD", "Symbols": "S", "TIMELINE": "TL", "LAYERS": "L",
    "Layer_name": "LN", "Layer_type": "LT", "Frames": "FR", "elements": "E", "SYMBOL_name": "SN",
    "SYMBOL_Instance": "SI", "ATLAS_SPRITE_instance": "ASI", "firstFrame": "FF", "symbolType": "ST",
    "loop": "LP", "color": "C", "Matrix": "MX", "name": "N", "index": "I", "duration": "DU",
    "mode": "M", "alphaMultiplier": "AM", "redMultiplier": "RM", "greenMultiplier": "GM",
    "blueMultiplier": "BM", "alphaOffset": "AO", "redOffset": "RO", "greenOffset": "GO", "blueOffset": "BO",
}


def shorten_keys(node):
    if isinstance(node, dict):
        out = {}
        for k, v in node.items():
            if k in ("Matrix3D", "M3D"):
                if isinstance(v, dict):
                    out["MX"] = [v["m00"], v["m01"], v["m10"], v["m11"], v["m30"], v["m31"]]
                else:
                    out["MX"] = [v[0], v[1], v[4], v[5], v[12], v[13]]
                continue
            if k == "Matrix" and isinstance(v, dict):
                out["MX"] = [v.get("a", 1), v.get("b", 0), v.get("c", 0), v.get("d", 1), v.get("tx", 0), v.get("ty", 0)]
                continue
            out[LONG_KEYS.get(k, k)] = shorten_keys(v)
        return out
    if isinstance(node, list):
        return [shorten_keys(v) for v in node]
    return node


def mat_mul(m, n):
    """m * n with matrices as [a, b, c, d, tx, ty] (x' = a x + c y + tx, y' = b x + d y + ty)."""
    a, b, c, d, tx, ty = m
    a2, b2, c2, d2, tx2, ty2 = n
    return [a * a2 + c * b2, b * a2 + d * b2, a * c2 + c * d2, b * c2 + d * d2,
            a * tx2 + c * ty2 + tx, b * tx2 + d * ty2 + ty]


# mods/<mod>/_merge folders: Polymod JSON patches applied to the file at the same path
MERGE_ROOTS = []


def apply_json_patch(data, ops):
    """Polymod/RFC 6902 style patch: add, replace and remove ops (paths like /ownedChars/-)."""
    for op in ops if isinstance(ops, list) else []:
        parts = [p.replace("~1", "/").replace("~0", "~") for p in op.get("path", "").split("/")[1:]]
        if not parts:
            continue
        target = data
        for key in parts[:-1]:
            target = target[int(key)] if isinstance(target, list) else target.setdefault(key, {})
        last = parts[-1]
        kind = op.get("op")
        if isinstance(target, list):
            if kind == "add":
                if last == "-":
                    target.append(op.get("value"))
                else:
                    target.insert(int(last), op.get("value"))
            elif kind == "replace":
                target[int(last)] = op.get("value")
            elif kind == "remove":
                del target[int(last)]
        else:
            if kind in ("add", "replace"):
                target[last] = op.get("value")
            elif kind == "remove":
                target.pop(last, None)
    return data


def load_json(path):
    with open(path, "rb") as f:
        data = json.loads(f.read().decode("utf-8-sig"))
    norm = path.replace("\\", "/")
    if "/_merge/" not in norm and "/data/" in norm:
        rel = "data/" + norm.split("/data/", 1)[1]
        for root in MERGE_ROOTS:
            mp = os.path.join(root, rel)
            if os.path.isfile(mp):
                with open(mp, "rb") as f:
                    data = apply_json_patch(data, json.loads(f.read().decode("utf-8-sig")))
    return data


def timeline_length(tl):
    n = 0
    for layer in tl.get("L", []):
        for fr in layer.get("FR", []):
            n = max(n, fr["I"] + fr["DU"])
    return n


# Roblox can't clip one picture by another's shape. For the atlases listed here the mask's shape is
# drawn as a solid fill and whatever it clipped (TV static) is left out, so no square of static shows.
MASK_AS_FILL_ATLASES = {"images/charSelect/lockedChill"}
MASK_AS_FILL = {"on": False}


# layers whose names start with these are left out while an atlas is built (set per character below)
HIDE_LAYER_PREFIXES = {"on": ()}
# monster.hxc: Week 2's Monster hides the Santa hat that his Week 5 self (monster-christmas) wears;
# both use the same atlas, so his is built again without those layers
CHARACTER_HIDE_LAYERS = {"monster": ("HAT",)}


def flatten_timeline(tl, index, symbols, matrix, alpha, rgb, out, warnings, tint_layers=None, tinted=False):
    """Appends (sprite_name, matrix, alpha, rgb, tinted) for everything drawn at frame `index`, bottom layer first.
    tinted: drawn inside a layer named in tint_layers (a script recolours those at run time)."""
    for layer in reversed(tl.get("L", [])):
        if HIDE_LAYER_PREFIXES["on"] and str(layer.get("LN") or "").startswith(HIDE_LAYER_PREFIXES["on"]):
            continue  # a layer the character's script hides (monster.hxc's HAT layers)
        layer_tinted = tinted or bool(tint_layers and layer.get("LN") in tint_layers)
        lt = layer.get("LT")
        if lt in ("Clp", "Clipper") and MASK_AS_FILL["on"]:
            pass  # the mask's own shape is drawn as a plain fill (see MASK_AS_FILL)
        elif lt in ("Clp", "Clipper", "Fld", "Folder"):
            continue
        clip_mask = None
        if "Clpb" in layer:
            if MASK_AS_FILL["on"]:
                continue
            mlayer = next((l for l in tl.get("L", []) if l.get("LN") == layer["Clpb"]), None)
            if CLIP_BAKE_ON["on"] and mlayer is not None:
                mcopy = {k: v for k, v in mlayer.items() if k != "LT"}
                clip_mask = []
                flatten_timeline({"L": [mcopy]}, index, symbols, matrix, 1.0, (1.0, 1.0, 1.0), clip_mask, warnings)
                clip_mask = tuple((n, tuple(round(v, 4) for v in m)) for n, m, *_ in clip_mask)
            else:
                warnings.add("masked layers are drawn without their mask")
        start_len = len(out)
        for fr in layer.get("FR", []):
            if not (fr["I"] <= index < fr["I"] + fr["DU"]):
                continue
            for el in fr.get("E", []):
                if "ASI" in el:
                    asi = el["ASI"]
                    out.append((asi["N"], mat_mul(matrix, asi.get("MX", [1, 0, 0, 1, 0, 0])), alpha, rgb, layer_tinted))
                elif "SI" in el:
                    si = el["SI"]
                    sym = symbols.get(si["SN"])
                    if sym is None:
                        warnings.add(f"symbol '{si['SN']}' is missing")
                        continue
                    length = max(1, timeline_length(sym.get("TL", {})))
                    st = si.get("ST", "G")
                    if st in ("MC", "movieclip", "B", "button"):
                        child = 0
                    else:
                        child = si.get("FF", 0) + (index - fr["I"])
                        lp = si.get("LP", "LP")
                        if lp in ("PO", "playonce"):
                            child = min(child, length - 1)
                        elif lp in ("SF", "singleframe"):
                            child = si.get("FF", 0)
                        else:
                            child %= length
                    a2, rgb2 = alpha, rgb
                    col = si.get("C")
                    if col:
                        mode = col.get("M")
                        if mode in ("CA", "Alpha"):
                            a2 = alpha * col.get("AM", 1)
                        elif mode in ("AD", "Advanced"):
                            a2 = alpha * col.get("AM", 1)
                            rgb2 = (rgb[0] * col.get("RM", 1), rgb[1] * col.get("GM", 1), rgb[2] * col.get("BM", 1))
                            if any(col.get(k, 0) for k in ("RO", "GO", "BO", "AO")):
                                warnings.add("colour offsets are ignored (Roblox can only tint darker)")
                        elif mode in ("CBRT", "Brightness"):
                            warnings.add("brightness effects are ignored")
                        elif mode in ("T", "Tint"):
                            warnings.add("tint effects are ignored")
                    if si.get("F"):
                        warnings.add("filters (blur, glow) are ignored")
                    flatten_timeline(sym.get("TL", {}), child, symbols, mat_mul(matrix, si.get("MX", [1, 0, 0, 1, 0, 0])),
                                     a2, rgb2, out, warnings, tint_layers, layer_tinted)
        if clip_mask is not None:
            for j in range(start_len, len(out)):
                out[j] = tuple(out[j][:5]) + (clip_mask,)


def bake_clips(out, sprites):
    """Replaces each run of masked pieces (tagged with their mask by flatten_timeline) by one picture:
    the pieces drawn and cut to the mask's shape, placed in atlas space."""
    res = []
    i = 0
    while i < len(out):
        e = out[i]
        if len(e) < 6:
            res.append(e)
            i += 1
            continue
        mask = e[5]
        j = i
        while j < len(out) and len(out[j]) >= 6 and out[j][5] == mask:
            j += 1
        group = out[i:j]
        i = j

        def corners(n, m):
            w, h = sprites[n].size
            for px, py in ((0, 0), (w, 0), (0, h), (w, h)):
                yield m[0] * px + m[2] * py + m[4], m[1] * px + m[3] * py + m[5]
        pts = [p for n, m in mask if n in sprites for p in corners(n, m)]
        if not pts:
            continue  # an empty mask shows nothing
        x0, y0 = math.floor(min(p[0] for p in pts)), math.floor(min(p[1] for p in pts))
        x1, y1 = math.ceil(max(p[0] for p in pts)), math.ceil(max(p[1] for p in pts))
        size = (max(1, x1 - x0), max(1, y1 - y0))

        def draw(n, m, canvas):
            det = m[0] * m[3] - m[1] * m[2]
            if abs(det) < 1e-9:
                return None
            ia, ib, ic, id_ = m[3] / det, -m[2] / det, -m[1] / det, m[0] / det
            tx, ty = m[4] - x0, m[5] - y0
            return sprites[n].transform(canvas.size, Image.Transform.AFFINE,
                                        (ia, ib, -(ia * tx + ib * ty), ic, id_, -(ic * tx + id_ * ty)),
                                        resample=Image.Resampling.BICUBIC)
        canvas = Image.new("RGBA", size, (0, 0, 0, 0))
        for n, m, alpha, rgb, *_ in group:
            if n not in sprites or alpha <= 0:
                continue
            layer = draw(n, m, canvas)
            if layer is None:
                continue
            if alpha < 1 or rgb != (1.0, 1.0, 1.0):
                r, g, b, a = layer.split()
                r = r.point(lambda v, k=rgb[0]: int(v * k))
                g = g.point(lambda v, k=rgb[1]: int(v * k))
                b = b.point(lambda v, k=rgb[2]: int(v * k))
                a = a.point(lambda v, k=alpha: int(v * k))
                layer = Image.merge("RGBA", (r, g, b, a))
            canvas.alpha_composite(layer)
        mcanvas = Image.new("L", size, 0)
        for n, m in mask:
            if n in sprites:
                layer = draw(n, m, canvas)
                if layer is not None:
                    mcanvas = ImageChops.lighter(mcanvas, layer.getchannel("A"))
        canvas.putalpha(ImageChops.multiply(canvas.getchannel("A"), mcanvas))
        bb = canvas.getbbox()
        if not bb:
            continue
        canvas = canvas.crop(bb)
        name = "clip#" + hashlib.sha1(canvas.tobytes() + repr(canvas.size).encode()).hexdigest()[:12]
        sprites.setdefault(name, canvas)
        res.append((name, [1, 0, 0, 1, x0 + bb[0], y0 + bb[1]], 1.0, (1.0, 1.0, 1.0), False))
    out[:] = res


def build_animate(build, rel, ids_needed, symbol_anims=None, element_scales=None, anim_path=None, tint_layers=None):
    MASK_AS_FILL["on"] = rel in MASK_AS_FILL_ATLASES
    CLIP_BAKE_ON["on"] = rel in CLIP_BAKE
    """element_scales: {symbol: (scale, offset)} does FunkinSprite.scaleElement(getFirstElement(symbol), scale, offset)
    at build time (the results screen's flash symbols are drawn tiny in the FLA and scaled up by script).
    anim_path: the Animation.json to use, when it isn't where rel says (a stage library's images folder).
    tint_layers: layer names whose pictures a script fills with one colour (Lock.hx's "color" layer). Those
    pictures get a white copy, and their pieces are marked with a 12th value of 1 so the game can tint them."""
    anim_path = anim_path or find_in_build(build, rel + "/Animation", ".json")
    if not anim_path:
        print(f"!! MISSING texture atlas {rel}/Animation.json")
        return False
    folder = os.path.dirname(anim_path)
    anim = shorten_keys(load_json(anim_path))
    try:
        stage_mx = anim["AN"]["STI"]["SI"]["MX"]
        if isinstance(stage_mx, dict):
            stage_mx = [stage_mx.get(k, 0) for k in ("a", "b", "c", "d", "tx", "ty")]
        stage_mx = [float(v) for v in stage_mx]
    except (KeyError, TypeError, ValueError):
        stage_mx = [1, 0, 0, 1, 0, 0]

    # the pictures: every spritemap*.json in the folder
    sprites = {}
    for fn in sorted(os.listdir(folder)):
        if not (fn.startswith("spritemap") and fn.endswith(".json")):
            continue
        sm = load_json(os.path.join(folder, fn))
        sheet = Image.open(os.path.join(folder, sm["meta"]["image"])).convert("RGBA")
        for entry in sm["ATLAS"]["SPRITES"]:
            sp = entry["SPRITE"]
            img = sheet.crop((sp["x"], sp["y"], sp["x"] + sp["w"], sp["y"] + sp["h"]))
            if sp.get("rotated"):
                img = img.transpose(Image.Transpose.ROTATE_90)
            sprites[sp["name"]] = img
    if not sprites:
        print(f"!! {rel} has no spritemap")
        return False

    symbols = {s["SN"]: s for s in anim.get("SD", {}).get("S", [])}
    # flixel-animate measures the sprite's box when the atlas loads, before a results script scales
    # its flash symbols up (PicoGreatResults.scaleFlashes), so the box is measured unscaled
    bounds_symbols = copy.deepcopy(symbols) if element_scales else symbols
    for sym_name, (scale, offset) in (element_scales or {}).items():
        sym = symbols.get(sym_name)
        if not sym:
            print(f"   note: {rel}: no symbol '{sym_name}' to scale")
            continue
        for layer in sym["TL"].get("L", []):
            fr = next((f for f in layer.get("FR", []) if f["I"] == 0 and f.get("E")), None)
            if fr:
                el = fr["E"][0]
                inst = el.get("ASI") or el.get("SI")
                m = list(inst.get("MX", [1, 0, 0, 1, 0, 0]))
                # elementMatrix.a/d += scale, then tx/ty -= positionOffset (the transformation point is 0, 0)
                m[0] += scale
                m[3] += scale
                m[4] -= offset
                m[5] -= offset
                inst["MX"] = m
                break
    main = anim["AN"]["TL"]
    total = timeline_length(main)
    fps = anim.get("MD", {}).get("FRT", 24)

    warnings = set()
    # groups of frames: the main timeline, then any symbols asked for by name (played like
    # flixel-animate's anim.play("symbol name")). Each group gets its own box.
    groups = [(None, main, total)]
    main_name = anim["AN"].get("SN")
    for sym_name in symbol_anims or []:
        if sym_name == main_name:
            # the atlas's own main symbol: the main timeline itself
            groups.append((sym_name, main, total))
        elif sym_name in symbols:
            groups.append((sym_name, symbols[sym_name]["TL"], timeline_length(symbols[sym_name]["TL"])))
        else:
            warnings.add(f"no symbol '{sym_name}'")
    raw_frames = []
    group_bounds = []
    for gname, gtl, glen in groups:
        g0 = len(raw_frames)
        for i in range(glen):
            out = []
            flatten_timeline(gtl, i, symbols, [1, 0, 0, 1, 0, 0], 1.0, (1.0, 1.0, 1.0), out, warnings, tint_layers)
            if CLIP_BAKE_ON["on"]:
                bake_clips(out, sprites)
            raw_frames.append(out)
        # whole bounds over every frame (what flixel-animate uses for the sprite's box)
        bx0 = by0 = math.inf
        bx1 = by1 = -math.inf
        measured = raw_frames[g0:]
        if bounds_symbols is not symbols:
            measured = []
            for i in range(glen):
                mo = []
                flatten_timeline(gtl, i, bounds_symbols, [1, 0, 0, 1, 0, 0], 1.0, (1.0, 1.0, 1.0), mo, set(), tint_layers)
                if CLIP_BAKE_ON["on"]:
                    bake_clips(mo, sprites)
                measured.append(mo)
        for out in measured:
            for name, m, *_ in out:
                img = sprites.get(name)
                if img is None:
                    warnings.add(f"picture '{name}' is missing from the spritemap")
                    continue
                w, h = img.size
                for px, py in ((0, 0), (w, 0), (0, h), (w, h)):
                    x = m[0] * px + m[2] * py + m[4]
                    y = m[1] * px + m[3] * py + m[5]
                    bx0, by0, bx1, by1 = min(bx0, x), min(by0, y), max(bx1, x), max(by1, y)
        if bx0 == math.inf:
            bx0 = by0 = bx1 = by1 = 0
        group_bounds.append((gname, g0, glen, bx0, by0, bx1, by1))
    _, _, _, bx0, by0, bx1, by1 = group_bounds[0]
    frame_shift = []
    for gname, g0, glen, gx0, gy0, _, _ in group_bounds:
        frame_shift += [(gx0, gy0)] * glen

    # setColorTransform(0, 0, 0, 1, r, g, b, 0) fills a picture with one colour; Roblox can only
    # multiply, so the tinted pieces use a white copy of their picture
    if tint_layers:
        for out in raw_frames:
            for i, (name, m, alpha, rgb, tinted) in enumerate(out):
                if tinted and name in sprites:
                    wname = name + "#white"
                    if wname not in sprites:
                        img = sprites[name]
                        white = Image.new("RGBA", img.size, (255, 255, 255, 0))
                        white.putalpha(img.split()[3])
                        sprites[wname] = white
                    out[i] = (wname, m, alpha, rgb, tinted)

    # Roblox can turn and stretch a picture but not slant it, so a piece drawn slanted (a skewed
    # matrix) came out at the wrong shape, its parts out of place (Sky (Manifest)). The slant is
    # baked into a copy of the picture instead, and the piece keeps only its turn and stretch, which
    # AnimateSprite draws exactly (it reads a matrix as turn + stretch along the piece's own axes).
    # Only for the atlases listed: a baked copy is made from the source picture, so it would skip any
    # censored page from tools/overrides; and these copies go on pages of their own after the old ones,
    # so the pages already uploaded (and the user's edits of them) keep the same content and names.
    skew_made = 0
    for out in (raw_frames if rel in SLANT_BAKE else []):
        for i, entry in enumerate(out):
            name, m = entry[0], entry[1]
            img = sprites.get(name)
            if img is None:
                continue
            a, b, c, d = m[0], m[1], m[2], m[3]
            sx_ = math.hypot(a, b)
            if sx_ < 1e-9:
                continue
            k = (a * c + b * d) / sx_  # the slant left over once the turn is taken out
            sy_ = (a * d - b * c) / sx_
            if abs(sy_) < 1e-9:
                continue
            hsh = k / sx_  # x moves by hsh for each pixel down the picture
            lc = math.hypot(c, d)
            if lc < 1e-9 or abs(k) / lc < 0.02:
                continue  # not slanted enough to see
            hsh = round(hsh, 2)
            if hsh == 0:
                continue
            vname = f"{name}#slant{hsh:+.2f}"
            W0, H0 = img.size
            ox = -hsh * H0 if hsh < 0 else 0.0
            if vname not in sprites:
                nw = int(math.ceil(W0 + abs(hsh) * H0))
                # output (u, v) shows source (u - hsh*v - ox, v)
                sprites[vname] = img.transform((nw, H0), Image.Transform.AFFINE,
                                               (1, -hsh, -ox, 0, 1, 0), resample=Image.Resampling.BICUBIC)
                skew_made += 1
            cs, sn = a / sx_, b / sx_
            qa, qb, qc, qd = cs * sx_, sn * sx_, -sn * sy_, cs * sy_
            tx, ty = m[4] - qa * ox, m[5] - qb * ox
            out[i] = (vname, [qa, qb, qc, qd, tx, ty], *entry[2:])
    if skew_made:
        print(f"   note: {rel}: {skew_made} slanted piece(s) baked into their own pictures (Roblox can't slant)")

    # cut every picture into tiles that fit on a Roblox image
    limit = MAX_PAGE - PADDING
    crops = []
    sprite_tiles = {}
    for name, img in sprites.items():
        W, H = img.size
        cols, rows = math.ceil(W / limit), math.ceil(H / limit)
        tw, th = math.ceil(W / cols), math.ceil(H / rows)
        tiles = []
        for r in range(rows):
            for c in range(cols):
                x0, y0 = c * tw, r * th
                x1, y1 = min(W, x0 + tw), min(H, y0 + th)
                tiles.append((len(crops), x0, y0, x1 - x0, y1 - y0))
                crops.append(img.crop((x0, y0, x1, y1)))
        sprite_tiles[name] = tiles

    first_slant = next((sprite_tiles[n][0][0] for n in sprite_tiles if "#slant" in n or n.startswith("clip#")), len(crops))
    places, page_count = shelf_pack([c.size for c in crops[:first_slant]], MAX_PAGE)
    if first_slant < len(crops):
        more, more_count = shelf_pack([c.size for c in crops[first_slant:]], MAX_PAGE)
        places = list(places) + [(pg + page_count, x, y) for pg, x, y in more]
        page_count += more_count
    key = key_for(rel)
    page_keys = save_pages(key, crops, places, page_count, ids_needed)

    def r4(v):
        v = round(v, 4)
        return int(v) if v == int(v) else v

    unique = {}
    frame_lists = []
    sequence = []
    for fi, out in enumerate(raw_frames):
        cmds = []
        sx0, sy0 = frame_shift[fi]
        for name, m, alpha, rgb, tinted in out:
            if name not in sprite_tiles or alpha <= 0:
                continue
            for ci, x0, y0, w, h in sprite_tiles[name]:
                tm = mat_mul(m, [1, 0, 0, 1, x0, y0])
                tm[4] -= sx0
                tm[5] -= sy0
                cmd = (ci, *[r4(v) for v in tm], r4(alpha), *[r4(v) for v in rgb])
                cmds.append(cmd + (1,) if tinted else cmd)
        k = tuple(cmds)
        if k not in unique:
            unique[k] = len(frame_lists)
            frame_lists.append(cmds)
        sequence.append(unique[k] + 1)

    labels = []
    for layer in main.get("L", []):
        for fr in layer.get("FR", []):
            if fr.get("N"):
                labels.append((fr["N"], fr["I"], fr["DU"]))
    for gname, g0, glen, gx0, gy0, gx1, gy1 in group_bounds[1:]:
        labels.append((gname, g0, glen))

    lines = [
        f"-- Generated by tools/build_assets.py from the Adobe Animate texture atlas {rel}. Don't edit by hand; run the tool again.",
        "-- tiles: where each piece of picture is on its page (page pixels)",
        "-- frames: what to draw on each distinct frame, bottom first:",
        "--   { tile, a, b, c, d, tx, ty, alpha, red, green, blue [, 1 = filled with the sprite's layerTint] }",
        "--   (matrix from the tile's corner, relative to bounds)",
        "-- timeline: which entry of `frames` each frame of the main timeline shows",
        "return {",
        f"\tsource = {lua_str(rel)},",
        f"\tfps = {fps},",
        f"\tbounds = {{ x = {r4(bx0)}, y = {r4(by0)}, w = {r4(bx1 - bx0)}, h = {r4(by1 - by0)} }},",
        # the main symbol's place on the Animate stage (applyStageMatrix / useAnimatePosition)
        f"\tstage = {{ x = {r4(stage_mx[4])}, y = {r4(stage_mx[5])} }},",
        "\tpages = {",
    ]
    for pk, (w, h) in page_keys:
        lines.append(f"\t\t{{ key = {lua_str(pk)}, w = {w}, h = {h} }},")
    lines.append("\t},")
    lines.append("\ttiles = {")
    crop_origin = {}
    for name, tiles in sprite_tiles.items():
        for ci, x0, y0, _, _ in tiles:
            crop_origin[ci] = (x0, y0)
    for i, c in enumerate(crops):
        p, x, y = places[i]
        sx, sy = crop_origin.get(i, (0, 0))
        lines.append(f"\t\t{{ page = {p + 1}, x = {x}, y = {y}, w = {c.width}, h = {c.height}, sx = {sx}, sy = {sy} }},")
    lines.append("\t},")
    lines.append("\t-- sprites: which tiles each named picture was cut into (for AnimateSprite:replaceSprite)")
    lines.append("\tsprites = {")
    for name, tiles in sprite_tiles.items():
        lines.append(f"\t\t[{lua_str(name)}] = {{ " + ", ".join(str(t[0] + 1) for t in tiles) + " },")
    lines.append("\t},")
    lines.append("\tframes = {")
    for cmds in frame_lists:
        parts = ["{ " + ", ".join(str(v) for v in (cmd[0] + 1, *cmd[1:])) + " }" for cmd in cmds]
        lines.append("\t\t{ " + ", ".join(parts) + " },")
    lines.append("\t},")
    lines.append("\ttimeline = { " + ", ".join(str(v) for v in sequence) + " },")
    lines.append("\tlabels = {")
    for n, i, du in labels:
        lines.append(f"\t\t{{ name = {lua_str(n)}, start = {i}, length = {du} }},")
    lines.append("\t},")
    lines.append("}")
    sub = rel.replace("\\", "/")
    if sub.startswith("images/"):
        sub = sub[len("images/"):]
    write_module(os.path.join("Animate", *sub.split("/")) + ".luau", "\n".join(lines) + "\n")
    print(f"ok texture atlas {rel}: {total} frames ({len(frame_lists)} different), {len(crops)} picture piece(s), "
          f"{page_count} page(s)")
    for w in sorted(warnings):
        print(f"   note: {rel}: {w}")
    return True


# ---------------------------------------------------------------- text files

def build_text(build, rel, ids_needed):
    path = None
    for ext in (".txt", ".json", ""):
        path = find_in_build(build, rel, ext)
        if path:
            break
    if not path:
        print(f"!! MISSING text file {rel}.txt")
        return False
    with open(path, "rb") as f:
        text = f.read().decode("utf-8-sig").replace("\r\n", "\n").replace("\r", "\n")
    text = drop_words(text)  # takes words like "penis" out of on-screen text
    level = 0
    while ("]" + "=" * level + "]") in text:
        level += 1
    eq = "=" * level
    sub = rel.replace("\\", "/")
    if sub.startswith("data/"):
        sub = sub[len("data/"):]
    write_module(os.path.join("Data", *sub.split("/")) + ".luau",
                 f"-- Generated by tools/build_assets.py from {rel}. Don't edit by hand; run the tool again.\n"
                 f"return [{eq}[\n{text}]{eq}]\n")
    print(f"ok text {rel}")
    return True


# ---------------------------------------------------------------- data as Luau tables

LUA_KEY = re.compile(r"^[A-Za-z_][A-Za-z0-9_]*$")
LUA_RESERVED = {"and", "break", "do", "else", "elseif", "end", "false", "for", "function", "if", "in",
                "local", "nil", "not", "or", "repeat", "return", "then", "true", "until", "while", "continue"}


def to_luau(value, indent=0):
    """JSON value -> Luau table literal (arrays become 1-based lists, null becomes nil)."""
    pad = "\t" * (indent + 1)
    end_pad = "\t" * indent
    if value is None:
        return "nil"
    if value is True:
        return "true"
    if value is False:
        return "false"
    if isinstance(value, (int, float)):
        if isinstance(value, float) and (value != value or value in (float("inf"), float("-inf"))):
            return "0"
        return repr(value)
    if isinstance(value, str):
        return lua_str(value).replace("\n", "\\n").replace("\r", "")
    if isinstance(value, list):
        if not value:
            return "{}"
        items = [to_luau(v, indent + 1) for v in value]
        if all(not isinstance(v, (dict, list)) for v in value) and sum(len(i) for i in items) < 100:
            return "{ " + ", ".join(items) + " }"
        return "{\n" + "".join(f"{pad}{i},\n" for i in items) + end_pad + "}"
    if isinstance(value, dict):
        if not value:
            return "{}"
        lines = []
        for k, v in value.items():
            if v is None:
                continue
            key = k if (LUA_KEY.match(k) and k not in LUA_RESERVED) else "[" + lua_str(k) + "]"
            lines.append(f"{pad}{key} = {to_luau(v, indent + 1)},\n")
        return "{\n" + "".join(lines) + end_pad + "}"
    return lua_str(str(value))


def mod_difficulty_pictures(build):
    """freeplay/freeplay<diff> for every difficulty a mod's song has that has a picture."""
    diffs = set()
    for meta in glob.glob(os.path.join(build, "mods", "*", "data", "songs", "*", "*-metadata*.json")):
        try:
            diffs.update(load_json(meta).get("playData", {}).get("difficulties", []) or [])
        except Exception:
            pass
    out = []
    for d in sorted(diffs - {"easy", "normal", "hard", "erect", "nightmare"}):
        rel = "freeplay/freeplay" + d
        if find_in_build(build, "images/" + rel, ".png"):
            out.append(rel)
    return out


def list_in_build(build, rel_dir):
    """All files in a folder of the build, mods first. Returns {file name: path} (mods win)."""
    rel_dir = rel_dir.replace("\\", "/")
    out = {}
    roots = []
    mods = os.path.join(build, "mods")
    if os.path.isdir(mods):
        roots += [os.path.join(mods, m, lib) for m in sorted(os.listdir(mods)) for lib in MOD_LIBS]
    roots += [os.path.join(build, b) for b in ("assets", os.path.join("assets", "preload"),
                                               os.path.join("assets", "shared"), "")]
    for root in roots:
        d = os.path.join(root, rel_dir)
        if os.path.isdir(d):
            for name in sorted(os.listdir(d)):
                out.setdefault(name, os.path.join(d, name))
    return out


SHADE_BLENDS = ("overlay", "multiply", "addGlow")
# phillyStreetsErect.hxc: grey1 is drawn with ADD, grey2 with MULTIPLY
SCRIPT_BLENDS = {
    "phillyStreetsErect": {"grey1": "addGlow", "grey2": "multiply"},
    "phillyStreetsHarder": {"grey1": "addGlow", "grey2": "multiply"},
}
# script pictures drawn with ADD (limoRideErect.hxc, phillyStreetsErect.hxc mist): a glow is built beside them
ADD_GLOW_PICTURES = ("mistMid", "mistBack")
SHADE_DOWN = 5  # the shade is smooth, so it's kept at a fifth of the size; Play/Stage scales it back up


def make_shade(png, blend):
    """A picture drawn with "overlay" or "multiply", turned into what normal drawing can do:
    black where it darkens (multiply by 2*l, or by l), white where overlay lightens, at that strength."""
    img = Image.open(png).convert("RGBA")
    w, h = max(1, round(img.width / SHADE_DOWN)), max(1, round(img.height / SHADE_DOWN))
    img = img.resize((w, h), Image.LANCZOS)
    out = Image.new("RGBA", (w, h))
    src = img.load()
    dst = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = src[x, y]
            lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255
            if blend == "multiply":
                dst[x, y] = (0, 0, 0, round(a * (1 - lum)))
            elif blend == "addGlow":
                # adding a grey lightens by about its brightness: white at that strength
                dst[x, y] = (255, 255, 255, round(a * lum))
            elif lum < 0.5:
                dst[x, y] = (0, 0, 0, round(a * (1 - 2 * lum)))
            else:
                dst[x, y] = (255, 255, 255, round(a * (2 * lum - 1)))
    return out


def build_picture(build, rel, ids_needed, done):
    """A level picture: a spritesheet if it has an .xml next to it, otherwise a plain image."""
    if rel in done:
        return done[rel]
    if find_in_build(build, "images/" + rel, ".xml"):
        ok = build_atlas(build, "images/" + rel, ids_needed)
    else:
        ok = build_image(build, "images/" + rel, ids_needed)
    done[rel] = ok
    return ok


def build_album_art(build, rel, ids_needed, done):
    """An album cover: drawn in place of one picture of the album roll, so it has to be one upload;
    a cover bigger than that (Rerun's Drop and Roll, Kapi's expansion) is shrunk to fit."""
    if rel in done:
        return done[rel]
    png = find_in_build(build, "images/" + rel, ".png")
    if png and not find_in_build(build, "images/" + rel, ".xml"):
        img = Image.open(png).convert("RGBA")
        if max(img.size) > MAX_PAGE:
            k = MAX_PAGE / max(img.size)
            img = img.resize((max(1, round(img.width * k)), max(1, round(img.height * k))), Image.LANCZOS)
            done[rel] = build_image(build, "images/" + rel, ids_needed, img=img, source=os.path.relpath(png, build))
            return done[rel]
    return build_picture(build, rel, ids_needed, done)


# song names the game shows instead of the mod's own (Week 4's M.I.L.F reads Mom)
SONG_NAME_OVERRIDES = {"M.I.L.F": "Mom"}


def build_story(build, ids_needed):
    """Story mode data: levels, song metadata, and the pictures they use."""
    ok = True
    done = {}

    # songs first (levels need their names and difficulties)
    song_dirs = list_in_build(build, "data/songs")
    songs_written = 0
    for song_id, folder in song_dirs.items():
        if not os.path.isdir(folder):
            continue
        variations = {}
        for name in sorted(os.listdir(folder)):
            m = re.match(re.escape(song_id) + r"-metadata(?:-([\w-]+))?\.json$", name)
            if m:
                try:
                    variations[m.group(1) or "default"] = load_json(os.path.join(folder, name))
                except ValueError as e:
                    print(f"!! could not read {name}: {e}")
        # song names shown in the game, changed on request (the song's id stays, so charts and sounds load)
        for meta in variations.values():
            if isinstance(meta, dict) and meta.get("songName") in SONG_NAME_OVERRIDES:
                meta["songName"] = SONG_NAME_OVERRIDES[meta["songName"]]
        if variations:
            write_module(os.path.join("Data", "Songs", song_id + ".luau"),
                         f"-- Generated by tools/build_assets.py from data/songs/{song_id}. Don't edit by hand.\n"
                         f"-- One entry per variation (default, erect, ...), each the song's metadata file.\n"
                         f"return {to_luau(variations)}\n")
            songs_written += 1
    print(f"ok {songs_written} song metadata files")

    levels = {n[:-5]: p for n, p in list_in_build(build, "data/levels").items() if n.endswith(".json")}
    if not levels:
        print("!! MISSING data/levels/*.json (no story mode levels found)")
        ok = False
    for level_id, path in levels.items():
        try:
            data = load_json(path)
        except ValueError as e:
            print(f"!! could not read level {level_id}: {e}")
            ok = False
            continue
        write_module(os.path.join("Data", "Levels", level_id + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/levels/{level_id}.json. Don't edit by hand.\n"
                     f"return {to_luau(data)}\n")
        if data.get("titleAsset"):
            ok &= build_picture(build, data["titleAsset"], ids_needed, done)
        bg = data.get("background", "#F9CF51")
        if bg and not bg.startswith("#"):
            ok &= build_picture(build, bg, ids_needed, done)
        for prop in data.get("props", []):
            if prop.get("assetPath"):
                if prop.get("animations"):
                    if prop["assetPath"] not in done:
                        done[prop["assetPath"]] = build_atlas(build, "images/" + prop["assetPath"], ids_needed)
                    ok &= done[prop["assetPath"]]
                else:
                    ok &= build_picture(build, prop["assetPath"], ids_needed, done)
        print(f"ok level {level_id}: {data.get('name')}")

    # menu pieces
    ok &= build_atlas(build, "images/storymenu/ui/arrows", ids_needed)
    for diff in ("easy", "normal", "hard"):
        ok &= build_picture(build, "storymenu/difficulties/" + diff, ids_needed, done)
    return ok


def build_freeplay_bg(build, bg_rel, ids_needed, done):
    """The song backdrop. Its AngleMask cut is made later, by apply_angle_masks."""
    return build_picture(build, bg_rel, ids_needed, done)


def build_freeplay(build, ids_needed):
    """Freeplay: the DJ, the capsules, the album roll and the bits around them."""
    ok = True
    done = {}

    # data: albums, the freeplay style and the player (DJ) settings
    albums = {n[:-5]: p for n, p in list_in_build(build, "data/ui/freeplay/albums").items() if n.endswith(".json")}
    for album_id, path in albums.items():
        data = load_json(path)
        write_module(os.path.join("Data", "Albums", album_id + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/ui/freeplay/albums/{album_id}.json. Don't edit by hand.\n"
                     f"return {to_luau(data)}\n")
        if data.get("albumArtAsset"):
            ok &= build_album_art(build, data["albumArtAsset"], ids_needed, done)
        if data.get("albumTitleAsset"):
            ok &= build_picture(build, data["albumTitleAsset"], ids_needed, done)
    print(f"ok {len(albums)} albums")

    styles = {}
    for name, sp in sorted(list_in_build(build, "data/ui/freeplay/styles").items()):
        if not name.endswith(".json"):
            continue
        styles[name[:-5]] = load_json(sp)
        write_module(os.path.join("Data", "FreeplayStyles", name[:-5] + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/ui/freeplay/styles/{name}. Don't edit by hand.\n"
                     f"return {to_luau(styles[name[:-5]])}\n")
    style = styles.get("bf", {})
    player_path = find_in_build(build, "data/players/bf", ".json")
    player = load_json(player_path) if player_path else {}
    owned = {}
    for name, p in list_in_build(build, "data/players").items():
        if name.endswith(".json"):
            owned[name[:-5]] = load_json(p).get("ownedChars", [])
    player["allOwnedChars"] = owned
    write_module(os.path.join("Data", "Players", "bf.luau"),
                 "-- Generated by tools/build_assets.py from data/players/*.json. Don't edit by hand.\n"
                 "-- allOwnedChars: every playable character's ownedChars (freeplay hides songs owned by someone else)\n"
                 f"return {to_luau(player)}\n")

    for rel in ("freeplay/pinkBack", "freeplay/cardGlow", "freeplay/confirmGlow", "freeplay/confirmGlow2",
                "freeplay/glowingText", "freeplay/freeplayCapsule/bpmtext", "freeplay/freeplayCapsule/difficultytext",
                "freeplay/clearBox", "freeplay/seperator", "freeplay/miniArrow", "freeplay/beatglow",
                "freeplay/freeplayeasy", "freeplay/freeplaynormal", "freeplay/freeplayhard", "freeplay/freeplayerect",
                "freeplay/freeplaynightmare"):
        ok &= build_picture(build, rel, ids_needed, done)
    # difficulty names that mods add (Corruption's "extras" and "old"): freeplay/freeplay<diff>
    for rel in mod_difficulty_pictures(build):
        ok &= build_picture(build, rel, ids_needed, done)
    style_atlases = []
    for st in (styles or {"bf": style}).values():
        for rel in (st.get("capsuleAsset", "freeplay/freeplayCapsule/capsule/freeplayCapsule"),
                    st.get("selectorAsset", "freeplay/freeplaySelector/freeplaySelector"),
                    st.get("numbersAsset", "digital_numbers")):
            if rel not in style_atlases:
                style_atlases.append(rel)
    for rel in (*style_atlases,
                "freeplay/freeplayCapsule/bignumbers", "freeplay/freeplayCapsule/smallnumbers",
                "freeplay/freeplayCapsule/new", "freeplay/highscore", "freeplay/favHeart", "freeplay/dotPulse",
                "fonts/freeplay-clear"):
        ok &= build_atlas(build, "images/" + rel, ids_needed)
    # the orange strip on the backing card is cut to pinkBack's shape in the original
    # (FlxSpriteUtil.alphaMaskFlxSprite, top-left corners lined up); Roblox can't mask, so cut it here
    pink_path = find_in_build(build, "images/freeplay/pinkBack", ".png")
    if pink_path:
        import tempfile
        pink = Image.open(pink_path).convert("RGBA")
        gen_root = tempfile.mkdtemp(prefix="funkin_gen_")
        os.makedirs(os.path.join(gen_root, "images", "freeplay"))
        bar = Image.new("RGBA", (pink.width, 75), (0xFE, 0xDA, 0x00, 255))
        bar.putalpha(pink.crop((0, 0, pink.width, 75)).split()[3])
        bar.save(os.path.join(gen_root, "images", "freeplay", "orangeBackShit.png"))
        ok &= build_image(gen_root, "images/freeplay/orangeBackShit", ids_needed)
        shutil.rmtree(gen_root, ignore_errors=True)
    # the song backdrop goes through the AngleMask shader in the original: everything left of a
    # line from its top-left corner to (90, bottom) is cut away. Roblox has no shaders, so cut it here.
    for st in (styles or {"bf": style}).values():
        ok &= build_freeplay_bg(build, st.get("bgAsset", "freeplay/freeplayBGweek1-bf"), ids_needed, done)
    icons = [n[:-4] for n in list_in_build(build, "images/freeplay/icons") if n.endswith(".png")]
    for name in icons:
        ok &= build_picture(build, "freeplay/icons/" + name, ids_needed, done)
    write_module(os.path.join("Data", "FreeplayIcons.luau"),
                 "-- Generated by tools/build_assets.py: the pixel icons found in images/freeplay/icons.\n"
                 "return { " + ", ".join(lua_str(n) for n in icons) + " }\n")
    djs = []
    for name, pp in sorted(list_in_build(build, "data/players").items()):
        if name.endswith(".json"):
            dj = (load_json(pp).get("freeplayDJ") or {}).get("assetPath")
            if dj and dj not in djs:
                djs.append(dj)
                ok &= build_animate(build, "images/" + dj, ids_needed)
    # the pico backing card (scripts/players/backcards/backcard-pico.hxc)
    if find_in_build(build, "images/freeplay/backingCards/pico/lowerLoop", ".png"):
        for rel in ("freeplay/backingCards/pico/lowerLoop", "freeplay/backingCards/pico/middleLoop",
                    "freeplay/backingCards/pico/blueBar", "freeplay/backingCards/pico/glow"):
            ok &= build_picture(build, rel, ids_needed, done)
        ok &= build_atlas(build, "images/freeplay/backingCards/pico/topLoop", ids_needed)
        ok &= build_animate(build, "images/freeplay/backingCards/pico/pico-confirm", ids_needed,
                            element_scales={n: (2, 100) for n in ("backplate flat blue", "pink back", "black flash",
                                                                  "white flash", "blue flash", "blue flash 2",
                                                                  "pink flash")})
    for rel in ("freeplay/albumRoll/freeplayAlbum", "freeplay/sortedLetters",
                "freeplay/backing-text-yeah", "freeplay/freeplayStars"):
        letters = None
        if rel.endswith("sortedLetters"):
            letters = [x + " move" for x in ("#", "fav", "ALL", "AB", "CD", "EH", "IL", "MN", "OR", "S", "T", "UZ")]
        ok &= build_animate(build, "images/" + rel, ids_needed, letters)
    for name, rel in (("freeplayRandom", "music/freeplayRandom/freeplayRandom"), ("fav", "sounds/fav"),
                      ("unfav", "sounds/unfav")):
        ok &= copy_audio(build, rel, name, ids_needed)
    ok &= build_freeplay_ranks(build, ids_needed, done)
    return ok


RANK_SOUNDS = ("rankinbad", "rankinnormal", "rankinperfect", "loss", "good", "great", "excellent", "perfect")


def build_freeplay_ranks(build, ids_needed, done):
    """The rank badges on the capsules (SongMenuItem.FreeplayRank), the gold sparkle, and what the
    rank slam after a new best uses (FreeplayState.rankAnimStart): sparks, the vignette, the sounds."""
    ok = True
    for rel in ("freeplay/rankbadges", "freeplay/sparkle", "freeplay/sparks", "freeplay/sparksadd"):
        ok &= build_atlas(build, "images/" + rel, ids_needed)
    ok &= build_picture(build, "freeplay/rankVignette", ids_needed, done)
    for name in RANK_SOUNDS:
        ok &= copy_audio(build, "sounds/ranks/" + name, "ranks_" + name, ids_needed)
    return ok


def build_charselect(build, ids_needed):
    """Character select (funkin.ui.charSelect): its stage, the characters' "chill" atlases, the
    lock, cursor and nametag pictures, the icon bop data, its sounds and its music."""
    ok = True
    done = {}
    girls = set()
    for rel in ("charSelect/charSelectBG", "charSelect/curtains", "charSelect/charLight",
                "charSelect/foregroundBlur", "charSelect/chooseDipshit", "charSelect/charSelector",
                "charSelect/lockedNametag", "freeplay/transitionGradient"):
        ok &= build_picture(build, rel, ids_needed, done)
    for rel in ("dipshitBlur", "dipshitBacking", "charSelectorConfirm", "charSelectorDenied"):
        ok &= build_atlas(build, "images/charSelect/" + rel, ids_needed)
    for rel in ("crowd", "charSelectStage", "charSelectSpeakers", "barThing", "lockedChill"):
        ok &= build_animate(build, "images/charSelect/" + rel, ids_needed)
    ok &= build_animate(build, "images/charSelect/lock", ids_needed, tint_layers=("color",))
    # each player's chill atlas, nametag and girl
    players = []
    for name, pp in sorted(list_in_build(build, "data/players").items()):
        if not name.endswith(".json"):
            continue
        pid = name[:-5]
        cs = load_json(pp).get("charSelect")
        if not cs:
            continue
        players.append(pid)
        ok &= build_animate(build, f"images/charSelect/{pid}Chill", ids_needed)
        # Nametag.switchChar: bf's picture is boyfriendNametag
        ok &= build_picture(build, "charSelect/" + ("boyfriend" if pid == "bf" else pid) + "Nametag", ids_needed, done)
        gf = (cs.get("gf") or {}).get("assetPath")
        if gf and gf not in girls:
            girls.add(gf)
            ok &= build_animate(build, "images/" + gf, ids_needed)
    # FramesJSFLParser reads the 5th number of each line as both scales
    bop = find_in_build(build, "images/charSelect/iconBopInfo/iconBopInfo", ".txt")
    scales = []
    if bop:
        with open(bop, encoding="utf-8") as f:
            for line in f.read().split("\n"):
                parts = line.split(" ")
                try:
                    scales.append(float(parts[4]) if len(parts) > 4 else 1.0)
                except ValueError:
                    pass
    write_module(os.path.join("Data", "CharSelect.luau"),
                 "-- Generated by tools/build_assets.py from images/charSelect/iconBopInfo. Don't edit by hand.\n"
                 "return {\n"
                 "\t-- the players that have a place on the grid\n"
                 "\tplayers = { " + ", ".join(lua_str(p) for p in players) + " },\n"
                 "\t-- iconBopInfo: the scale of the icon on each frame of its bop (24 fps)\n"
                 "\tbopScales = { " + ", ".join(str(round(v, 4)) for v in scales) + " },\n"
                 "}\n")
    for name in ("CS_select", "CS_unlock", "CS_locked", "CS_confirm", "CS_Lights"):
        ok &= copy_audio(build, "sounds/" + name, name, ids_needed)
    ok &= copy_audio(build, "sounds/static loop", "CS_staticLoop", ids_needed)
    ok &= copy_audio(build, "music/stayFunky/stayFunky", "stayFunky", ids_needed)
    return ok


def build_credits(build, ids_needed):
    """The credits list. The original game builds it in (assets/exclude/data/credits.json in
    FunkinCrew/Funkin.assets at the v0.8.7 commit), so a copy sits in tools/credits.json."""
    path = find_in_build(build, "data/credits", ".json") or os.path.join(HERE, "credits.json")
    if not os.path.isfile(path):
        print("!! MISSING credits.json")
        return False
    data = load_json(path)
    write_module(os.path.join("Data", "Credits.luau"),
                 f"-- Generated by tools/build_assets.py from {os.path.basename(path)}. Don't edit by hand.\n"
                 "return " + to_luau(data) + "\n")
    print(f"ok credits: {len(data.get('entries', []))} entries")
    return True


# ---------------------------------------------------------------- audio

def hsv_shader(img, hue, sat, val):
    """The HSVShader (shaders/hsv.frag) baked into a picture, since Roblox has no shaders."""
    import numpy as np
    a = np.asarray(img.convert("RGBA")).astype(np.float64) / 255.0
    r, g, b, alpha = a[..., 0], a[..., 1], a[..., 2], a[..., 3]
    # rgb2hsv, same formula as the shader
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    d = mx - mn
    e = 1.0e-10
    h = np.zeros_like(mx)
    rm = (mx == r)
    gm = (mx == g) & ~rm
    bm = ~rm & ~gm
    h[rm] = np.mod((g - b)[rm] / (6.0 * d[rm] + e), 1.0)
    h[gm] = (1.0 / 3.0 + (b - r)[gm] / (6.0 * d[gm] + e))
    h[bm] = (2.0 / 3.0 + (r - g)[bm] / (6.0 * d[bm] + e))
    s = d / (mx + e)
    v = mx
    h = h * hue
    s = s * sat
    v = v * val * (hue * 0.5 + 0.5)
    # hsv2rgb
    def chan(k):
        p = np.abs(np.mod(h + k, 1.0) * 6.0 - 3.0)
        return v * (1.0 + (np.clip(p - 1.0, 0.0, 1.0) - 1.0) * s)
    out = np.stack([chan(1.0), chan(2.0 / 3.0), chan(1.0 / 3.0), alpha], axis=-1)
    out = np.clip(out, 0.0, 1.0)
    return Image.fromarray((out * 255.0 + 0.5).astype(np.uint8), "RGBA")


def build_options(build, ids_needed):
    """The options menu: its tinted background, checkboxes, the small font and the lag adjustment bits."""
    ok = True
    png = find_in_build(build, "images/menuBG", ".png")
    if png:
        img = hsv_shader(Image.open(png), -0.6, 0.9, 3.6)
        ok &= build_image(build, "images/menuBGOptions", ids_needed, img=img,
                          source="images/menuBG.png with HSVShader(-0.6, 0.9, 3.6)")
    else:
        print("!! MISSING image images/menuBG.png")
        ok = False
    for rel in ("images/checkboxThingie", "images/fonts/default"):
        ok &= build_atlas(build, rel, ids_needed)
    for rel in ("images/latencyArrow", "images/latencyReceptor"):
        ok &= build_image(build, rel, ids_needed)
    ok &= copy_audio(build, "music/offsetsLoop/offsetsLoop", "offsetsLoop", ids_needed)
    ok &= copy_audio(build, "music/offsetsLoop/drumsLoop", "drumsLoop", ids_needed)
    return ok


def find_lib(build, lib, rel, ext):
    """Like Paths with a library: assets/<lib>/<rel> first, then the usual places."""
    if lib:
        p = os.path.join(build, "assets", lib, rel + ext)
        if os.path.isfile(p):
            return p
    return find_in_build(build, rel, ext)


def write_chart_modules(song_id, variation, chart):
    """One ModuleScript per difficulty that returns the chart as raw JSON text, so a big
    chart doesn't hit Roblox's limits on table constants. The game decodes it with JSONDecode."""
    count = 0
    for diff, notes in (chart.get("notes") or {}).items():
        speeds = chart.get("scrollSpeed") or {}
        speed = speeds.get(diff, speeds.get("default", 1.0)) if isinstance(speeds, dict) else speeds
        one = {"version": chart.get("version"), "scrollSpeed": speed, "notes": notes,
               "events": chart.get("events") or []}
        text = json.dumps(one, separators=(",", ":"), ensure_ascii=False)
        level = 2
        while ("]" + "=" * level + "]") in text:
            level += 1
        eq = "=" * level
        write_module(os.path.join("Data", "Charts", song_id, variation, diff + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/songs/{song_id}. Don't edit by hand.\n"
                     f"-- The {diff} chart ({variation}) as raw JSON: scrollSpeed, notes and events.\n"
                     f"return [{eq}[{text}]{eq}]\n")
        count += 1
    return count


# Sparrow sheets that stage and song scripts load by hand (not listed in the stage JSON)
# stress.hxc / TankmanSpriteGroup.hxc: the tankmen running across the battlefield
STAGE_SCRIPT_SPRITES = {
    "tankmanBattlefield": [("week7", "tankmanKilled1")],
    "tankmanBattlefieldHarder": [("week7", "tankmanKilled1")],
    "tankmanBattlefieldErect": [("week7", "tankmanKilled1")],
    # Vs Hijinx (mods/hijinx/scripts/stages/hijinx.hxc): the HA / PU! / YEA! speech bubbles
    "hijinx": [("shared", "backgrounds/hiStage/txt_HA"), ("shared", "backgrounds/hiStage/txt_PU"),
               ("shared", "backgrounds/hiStage/txt_YEA")],
    # Vs Whitty (mods/whitty/scripts/songs/ballistic.hxc): the Xplode bomb timer on the HUD and the smoke
    # left where the boy and girl stood. A third value says what kind of picture it is (default sparrow).
    "whittyAlleyBallistic": [("shared", "whitty/xplodeTimer/fuseBurn"), ("shared", "whitty/xplodeTimer/fuse", "image"),
                             ("shared", "whitty/xplodeTimer/bombGraphic", "animate"),
                             ("shared", "characters/bfBallisticSmoke", "animate"),
                             ("shared", "characters/gfBallisticSmoke", "animate")],
    # Vs Whitty (mods/whitty/scripts/songs/overhead-pico.hxc): Whitty's rage meter, Pico's fourth-wall bit
    # and the gunfight scene, and the "funny effect" overlay
    "whittyAlleyErect": [("shared", "whitty/erect/rageMeter/rageHearts", "animate"),
                         ("shared", "whitty/erect/rageMeter/rageMeter", "image"),
                         ("shared", "whitty/erect/rageMeter/redStuff", "image"),
                         ("shared", "characters/pico-whitty/PicoFourthWall", "animate"),
                         ("shared", "characters/pico-whitty/PicoGunfight", "animate"),
                         ("shared", "whitty/erect/diagonalStage", "image"),
                         ("shared", "whitty/thefunnyeffect")],
    # the Arby's mod (Execution, Lord X): data/execution/Cut.lua's intro (the drawn hand, the feet,
    # the face, the eye and the EXECUTION logo); Play/Arbys.luau draws them
    "arbysLordX": [("shared", "arbys/stage/cut/first"), ("shared", "arbys/stage/cut/second"),
                   ("shared", "arbys/stage/cut/third"), ("shared", "arbys/stage/cut/eye", "image"),
                   ("shared", "arbys/logo", "image")],
    # Sonic Party Hard: its HUD (the bar with Sonic's face, the arrows' striped panel), fakeout.lua's
    # picture and the Jumpscare card; Play/SonicPartyHard.luau draws them
    "sonicPartyHard": [("shared", "sph/hud/healthBG", "image"), ("shared", "sph/sonic/fondo_flechas", "image"),
                       ("shared", "sph/sonic/rip", "image"), ("shared", "sph/sonic/end"),
                       # its own pause menu (Play/SphPause.luau)
                       ("shared", "sph/pause/pauseBG", "image"), ("shared", "sph/pause/pauseText", "image"),
                       ("shared", "sph/pause/sonic")],
}
# Vs Kapi (mods/kapi/scripts/modules/DpzKapiKapiModule.hxc): the traffic light countdown on every Kapi stage,
# and dpz_pyoro.hxc's city pictures behind Pyoro
KAPI_STAGES = ("dpz_kapiArcade", "dpz_kapiArcadeClosed", "dpz_kapiArcadeNew", "dpz_kapiArcadeReallyClosed",
               "dpz_kapiArcadeSunset", "dpz_kapiGNWZone", "dpz_unknown")
for _kid in KAPI_STAGES:
    STAGE_SCRIPT_SPRITES[_kid] = [("shared", "dpz/kapi/notestyle/kapicountdown")]
# DpzKapiKapiDeathModule.hxc: Meowgen, Scratch Post and Pyoro's game over is the arcade machine's broken heart
for _kid in ("dpz_kapiArcadeNew",):
    STAGE_SCRIPT_SPRITES[_kid] = STAGE_SCRIPT_SPRITES[_kid] + [("shared", "dpz/kapi/stage/deathNew", "animate")]
# Dissonance (Remake) (stages/whiteAcropolis.lua, a Psych Engine script): the sky, the scrolling ruins,
# the snow and the arrows' glow, all drawn by Play/Dissonance.luau
STAGE_SCRIPT_SPRITES["whiteAcropolis"] = [("shared", "dissonance/" + p, "image") for p in (
    "stages/whiteAcropolis/sky", "stages/whiteAcropolis/background4", "stages/whiteAcropolis/optimized_background3",
    "stages/whiteAcropolis/optimized_background1-2", "stages/whiteAcropolis/optimized_background1-1",
    "stages/whiteAcropolis/optimized_ground", "snow1", "snow2", "snow3", "snow4", "arrowAura")]

# Sky Reborn (mods/sky/scripts/stages/theShift*.hxc and its character scripts), drawn by Play/Sky.luau:
# the candy shower and its glow, the floating hearts, the dark stage's patterns, the Manifest lasers,
# the scrolling MANIFEST column, the moving smoke, Nene's rocket, Sky's scream beam and the red border
def _sky(*names, kind="image"):
    return [("shared", "shift/" + n, kind) for n in names]
SKY_CANDY = _sky(*("candy/" + c for c in ("boyfriendHeart", "jollyRancher", "lollipop", "packofSkittles",
                                          "popTart", "xoxoHeart", "taco")), "lollipopGradient", "tacoGradient",
                 "candyStick")
SKY_DARK = _sky("erect/angerManaged", "erect/purpleSadnessShader", "fx/angryVignette") + \
    [("shared", "skyweek/skyScreamingFX")]
SKY_MANIFEST = _sky("manifest/delusionRay", "manifest/manifestWall", "manifest/giygas", "manifest/manifestRocket",
                    "fx/waterFlying", "manifest/soloCup", kind="sparrow")
for _sid, _list in (("theShift", SKY_CANDY), ("theShiftErect", SKY_CANDY + _sky("erect/seamlessHearts")),
                    ("theShiftDark", SKY_DARK), ("theShiftDarkErect", SKY_DARK),
                    ("theShiftManifest", SKY_MANIFEST), ("theShiftManifestErect", SKY_MANIFEST),
                    ("theShiftScenecore", _sky("erect/seamlessHearts"))):
    STAGE_SCRIPT_SPRITES[_sid] = _list
    STAGE_SCRIPT_SPRITES[_sid.replace("Erect", "Harder")] = _list

# sounds that stage and song scripts play by hand: stage id -> [(sound name in the game, path)]
WHITTY_CAR_SOUNDS = [(f"whitty_carPass{i}", f"sounds/whitty/carPass{i}") for i in range(4)]
WHITTY_MISS_SOUNDS = [(f"whitty_Badnoise{i}", f"sounds/whitty/Badnoise{i}") for i in range(1, 4)]
# VS Sonic.exe Rerun (mods/rerun: modules/EXEhud.hxc, songs/*.hxc, stages/*.hxc, events/*.hxc), drawn by
# Play/Rerun.luau: the Rerun score panel and the health bars, Twisted's intro, Fiddle Riddle's Sunky bar,
# Powerjack's emerald bar and smoke, Enterprise's Majin bar and backgrounds, Hide and Seek's scream and hand,
# the Sunky clouds, the picture and transition events
RERUN_SCRIPT_SPRITES = [("shared", p, "image") for p in (
    "rerunUI/ui", "hudnew1", "hudnew2", "hudnew3", "rerunUI/healthbar/twisted/Black",
    "rerunUI/healthbar/twisted/Red", "rerunUI/healthbar/twisted/HealthBar", "Showimage/text1", "twistedfront",
    "stages/enterprise/bg", "stages/enterprise/barra1", "stages/enterprise/blue", "stages/enterprise/black",
    "stages/sunky/cloud1", "stages/sunky/cloud2", "stages/sunky/cloud3", "stages/sunky/cloud4", "transition",
    "stages/powerjack/comic/transition", "stages/powerjack/comic/comic", "stages/powerjack/comic/comic1",
    "stages/powerjack/comic/comic2", "stages/powerjack/comic/comic3", "stages/Third Party/particle",
    "stages/Third Party/Piracy_Error") + tuple(f"stages/Third Party/text/{t}" for t in (
    "piracy", "is", "a", "crime", "please", "return", "this", "cart", "ridge"))] + \
    [("shared", p) for p in (
        "rerunUI/Numbers", "Healthbar_assets", "hud/piracy", "intro", "Healthbar_sunky", "hud/HP_Bar",
        "hud/HP_Emerald", "hud/HP_Icon", "stages/powerjack/smoke", "stages/powerjack/Pissaura", "stuff/hud/zalgoBarAnimated",
        "tutorial", "scramblesunky", "bgs/neshill/daSTAT",
        "stages/enterprise/bg2", "bubble", "H", "hand", "scrimbo-sm-transition")]
RERUN_STAGES = ("diablo", "hide and seek start", "last-chance-pixel", "nes", "piracy", "powerjack", "rerun",
                "smoke", "sunky", "twisted", "woods")
for _rid in RERUN_STAGES:
    STAGE_SCRIPT_SPRITES[_rid] = RERUN_SCRIPT_SPRITES

# Pictures that character scripts (scripts/characters/*.hxc) load by hand, built with the character.
# nene.hxc and the Nenes made from it: the A-Bot speaker under her (body, eyes, music bars, back panel)
_ABOT = [("shared", "characters/abot/abotSystem", "animate"), ("shared", "characters/abot/systemEyes", "animate"),
         ("shared", "characters/abot/aBotViz"), ("shared", "characters/abot/stereoBG", "image")]
CHARACTER_SCRIPT_SPRITES = {
    "nene": _ABOT,
    "nene-christmas": _ABOT,
    "dpz_kapi_nene": _ABOT,  # Vs Kapi: dpz_kapi_nene.hxc is a NeneBaseCharacter
    "nene-dark": _ABOT + [("shared", "characters/abot/dark/abotSystem", "animate")],
    "nene-tankmen": _ABOT + [("shared", "characters/Nene_comboHeart")],
    # otis-speaker.hxc (Stress Pico mix): Otis on the A-Bot, with his muzzle flashes
    "otis-speaker": _ABOT + [("shared", "characters/otis/muzzle-flashes/otis_flashes")],
    # nene-pixel.hxc: the pixel A-Bot, drawn 6 times bigger
    "nene-pixel": [("shared", "characters/abotPixel/abotHead"), ("shared", "characters/abotPixel/aBotPixelBody"),
                   ("shared", "characters/abotPixel/aBotPixelSpeaker"), ("shared", "characters/abotPixel/aBotPixelBack", "image"),
                   ("shared", "characters/abotPixel/aBotVizPixel")],
}


def build_script_sprite(build, entry, ids_needed, done, where):
    """One (library, path[, kind]) entry of STAGE_SCRIPT_SPRITES or CHARACTER_SCRIPT_SPRITES."""
    plib, asset = entry[0], entry[1]
    kind = entry[2] if len(entry) > 2 else "sparrow"
    rel = f"images/{plib}/{asset}"
    if rel in done:
        return True
    if kind == "animate":
        anim_path = find_lib(build, plib, "images/" + asset + "/Animation", ".json")
        if not anim_path:
            print(f"!! MISSING script texture atlas images/{asset}/Animation.json ({where})")
            done[rel] = False
            return False
        done[rel] = build_animate(build, rel, ids_needed, anim_path=anim_path)
        return done[rel]
    if kind == "grid":
        png = find_lib(build, plib, "images/" + asset, ".png")
        if not png:
            print(f"!! MISSING script picture images/{asset}.png ({where})")
            done[rel] = False
            return False
        done[rel] = build_grid(build, rel, entry[3], entry[4], ids_needed, png=png)
        return done[rel]
    png = find_lib(build, plib, "images/" + asset, ".png")
    if kind == "image":
        if not png:
            print(f"!! MISSING script picture images/{asset}.png ({where})")
            done[rel] = False
            return False
        img = Image.open(png).convert("RGBA")
        done[rel] = build_image(build, rel, ids_needed, img=img, source=os.path.relpath(png, build))
        return done[rel]
    xml = find_lib(build, plib, "images/" + asset, ".xml")
    if not png or not xml:
        print(f"!! MISSING script sprite images/{asset}.png / .xml ({where})")
        done[rel] = False
        return False
    done[rel] = build_atlas_from(png, xml, rel, ids_needed)
    return done[rel]


STAGE_SCRIPT_SOUNDS = {
    "whittyAlley": WHITTY_MISS_SOUNDS,
    "whittyAlleyErect": WHITTY_CAR_SOUNDS + WHITTY_MISS_SOUNDS + [
        ("whitty_whittyTweak", "sounds/whitty/whittyTweak"), ("whitty_picoGunFire", "sounds/whitty/picoGunFire"),
        ("whitty_whittyStabbed", "sounds/whitty/whittyStabbed")],
    "whittyAlleyBallistic": [("whitty_bombTicks", "sounds/whitty/bombTicks"),
                             ("whitty_whittyBlowsUp", "sounds/whitty/whittyBlowsUp")],
}
# the base game's stage scripts: spookyMansion.hxc's thunder, phillyTrain.hxc's train, limoRide.hxc's passing car
for _sid in ("spookyMansion", "spookyMansionErect", "spookyMansionHarder"):
    STAGE_SCRIPT_SOUNDS[_sid] = [("thunder_1", "week2/sounds/thunder_1"), ("thunder_2", "week2/sounds/thunder_2")]
for _sid in ("phillyTrain", "phillyTrainErect", "phillyTrainHarder"):
    STAGE_SCRIPT_SOUNDS[_sid] = [("train_passes", "week3/sounds/train_passes")]
for _sid in ("limoRide", "limoRideErect", "limoRideHarder"):
    STAGE_SCRIPT_SOUNDS[_sid] = [("carPass0", "week4/sounds/carPass0"), ("carPass1", "week4/sounds/carPass1")]
# limoRideErect.hxc: the mist rolling past the limo
for _sid in ("limoRideErect", "limoRideHarder"):
    STAGE_SCRIPT_SPRITES[_sid] = STAGE_SCRIPT_SPRITES.get(_sid, []) + [
        ("week4", "limo/erect/mistMid", "image"), ("week4", "limo/erect/mistBack", "image")]
# Weekend 1 (phillyStreets.hxc, phillyStreetsErect.hxc, songs/2hot.hxc, pico-playable.hxc): the scrolling sky,
# the Harder mist, Darnell's spray cans and their explosions, Pico's bullet casing, and their sounds
W1_SPRITES = [("weekend1", "spraycanAtlas", "animate"), ("weekend1", "SpraypaintExplosion"),
              ("weekend1", "spraypaintExplosionEZ"), ("weekend1", "PicoBullet")]
# the game over music and blue-balled sounds that the character scripts pick
# (GameOverSubState.musicSuffix / blueBallSuffix: Pico, the pixel ones, Blazin's gut punch)
GAMEOVER_SOUNDS = {}
for _suf in ("-pico", "-pixel", "-pixel-pico"):
    GAMEOVER_SOUNDS["gameOver" + _suf] = "music/gameplay/gameover/gameOver" + _suf
    GAMEOVER_SOUNDS["gameOverEnd" + _suf] = "music/gameplay/gameover/gameOverEnd" + _suf
for _suf in ("-pico", "-pixel", "-pixel-pico"):
    GAMEOVER_SOUNDS["fnf_loss_sfx" + _suf] = "sounds/gameplay/gameover/fnf_loss_sfx" + _suf
# Vs Tricky's boy (bftricky.hxc, bfhell.hxc): musicSuffix "Trickster", blueBallSuffix "-sign"
GAMEOVER_SOUNDS["gameOverTrickster"] = "music/gameplay/gameover/gameOverTrickster"
GAMEOVER_SOUNDS["gameOverEndTrickster"] = "music/gameplay/gameover/gameOverEndTrickster"
GAMEOVER_SOUNDS["fnf_loss_sfx-sign"] = "sounds/gameplay/gameover/fnf_loss_sfx-sign"
# Vs Whitty: pico-whitty.hxc's haymaker death (blueBallSuffix "-pico-haymaker", and its own loop and retry sounds)
GAMEOVER_SOUNDS["fnf_loss_sfx-pico-haymaker"] = "sounds/gameplay/gameover/fnf_loss_sfx-pico-haymaker"
GAMEOVER_SOUNDS["whitty_haymakerFried"] = "sounds/gameplay/gameover/whittyHaymaker/fried"
GAMEOVER_SOUNDS["whitty_haymakerFriedRetry"] = "sounds/gameplay/gameover/whittyHaymaker/friedretry"
# VS Sonic.exe 2.5: starvedtails.hxc (Fight or Flight) and sonicprey.hxc (Prey)
for _suf, _loss in (("Starved", "-starved"), ("Prey", "-prey")):
    GAMEOVER_SOUNDS["gameOver" + _suf] = "music/gameplay/gameover/gameOver" + _suf
    GAMEOVER_SOUNDS["gameOverEnd" + _suf] = "music/gameplay/gameover/gameOverEnd" + _suf
    GAMEOVER_SOUNDS["fnf_loss_sfx" + _loss] = "sounds/gameplay/gameover/fnf_loss_sfx" + _loss
GAMEOVER_SOUNDS["fnf_loss_sfx-pico-gutpunch"] = "weekend1/sounds/gameplay/gameover/fnf_loss_sfx-pico-gutpunch"
GAMEOVER_SOUNDS["fnf_loss_sfx-pico-and-nene"] = "week7/sounds/gameplay/gameover/fnf_loss_sfx-pico-and-nene"
# 2hot: dying to the can
GAMEOVER_SOUNDS["fnf_loss_sfx-pico-explode"] = "weekend1/sounds/gameplay/gameover/fnf_loss_sfx-pico-explode"
GAMEOVER_SOUNDS["gameOverStart-pico-explode"] = "weekend1/music/gameplay/gameover/gameOverStart-pico-explode"
# Miku mod (Kade Engine, rebuilt from its PlayState and GameOverSubstate), drawn by Play/Miku.luau: the
# "Perfect" popup, the song title cards, and in the expo the cheering and the "Awww" when you miss;
# Miku's own game over sounds when she is the one playing
for _sid in ("mikuExpo", "mikuExpoVoca", "mikuConcert", "mikuStage", "mikuTutorial"):
    STAGE_SCRIPT_SPRITES[_sid] = [("shared", "miku/stage/chance/Perfect"), ("shared", "miku/stage/Songs/songstart")]
for _sid in ("mikuExpo", "mikuExpoVoca"):
    STAGE_SCRIPT_SOUNDS[_sid] = [("miku_Crowd", "sounds/miku/Crowd"), ("miku_Awww", "sounds/miku/Awww")]
GAMEOVER_SOUNDS["gameOver-miku"] = "music/miku/gameOver-miku"
GAMEOVER_SOUNDS["gameOverEnd-miku"] = "music/miku/gameOverEnd-miku"
GAMEOVER_SOUNDS["fnf_loss_sfx-miku"] = "sounds/miku/fnf_loss_sfx-miku"
STAGE_SCRIPT_SOUNDS["phillyBlazin"] = [(f"w1_Lightning{i}", f"weekend1/sounds/Lightning{i}") for i in range(1, 4)]
STAGE_SCRIPT_SOUNDS["__gameover"] = list(GAMEOVER_SOUNDS.items())
# Sonic Party Hard's Play Sound events
STAGE_SCRIPT_SOUNDS["sonicPartyHard"] = [("sph_jump", "sounds/sph/jump"), ("sph_badnik", "sounds/sph/badnik")]
# pico-playable.hxc's game over: Nene tossing her knife
STAGE_SCRIPT_SPRITES["__gameover"] = [("shared", "characters/NeneKnifeToss"),
                                     # pico-whitty.hxc createDeathSprites
                                     ("shared", "characters/nene-whitty/neneStandingKnifeToss")]

# Smoke 'Em Out Struggle (mods/garcello/scripts/stages/strangeAlley*.hxc), drawn by Play/Garcello.luau: the mist the
# rainy alley adds and the storm's thunder (its rain is Blazin's picture)
for _sid in ("strangeAlleyErectRain", "strangeAlleyHarderRain"):
    STAGE_SCRIPT_SPRITES[_sid] = [("shared", "stages/erect/mistMid", "image"), ("shared", "stages/erect/mistBack", "image")]
for _sid in ("strangeAlleyErectStorming", "strangeAlleyHarderStorming"):
    STAGE_SCRIPT_SOUNDS[_sid] = [("gar_thunder_1", "sounds/thunder_1"), ("gar_thunder_2", "sounds/thunder_2")]
# Vs Tricky (mods/tricky/scripts), drawn by Play/Tricky.luau: the static and its sound (StaticTextHandler), the
# fire and death notes' sounds, and on Expurgation's stage the clones, Tricky's entrance, the floor spikes, the
# wall over the notes, the signs and the health gremlin
for _sid in ("nevada", "nevadaM", "nevadaSpook", "auditorHell"):
    STAGE_SCRIPT_SPRITES[_sid] = [("shared", "bgs/TrickyStatic")]
    STAGE_SCRIPT_SOUNDS[_sid] = [("tricky_staticSound", "sounds/staticSound"),
                                 ("tricky_burnSound", "sounds/burnSound"), ("tricky_death", "sounds/death")]
STAGE_SCRIPT_SPRITES["auditorHell"] = STAGE_SCRIPT_SPRITES["auditorHell"] + [
    ("shared", "bgs/expurgation/Clone"), ("shared", "bgs/expurgation/EXENTER"), ("shared", "bgs/expurgation/FloorSpikes"),
    ("shared", "bgs/expurgation/lolz", "image"), ("shared", "mechanics/Sign_Post_Mechanic"), ("shared", "mechanics/HP GREMLIN")]
STAGE_SCRIPT_SOUNDS["auditorHell"] = STAGE_SCRIPT_SOUNDS["auditorHell"] + [
    ("tricky_Trickyspawn", "sounds/expurgation/Trickyspawn"), ("tricky_TrickyGlitch", "sounds/expurgation/TrickyGlitch"),
    ("tricky_GremlinWoosh", "sounds/expurgation/GremlinWoosh")]

# Vs Sonic.exe 2.5 (mods/sonicexe/scripts), drawn by Play/SonicExe.luau: the Genesis HUD, the song title cards,
# the static, glitch and jumpscares (EXEScripts), the static notes' flash, and each stage's own pieces
EXE_STAGES = ("hill", "hillAct2", "hillAct3", "hillX", "hillXMAS", "zone", "zoneAct2", "eggLab", "emeraldChamber",
              "majinForest", "dancefloor", "dancefloorOG", "marbleZone", "spotlight", "spotlightX", "darkness",
              "stardustSpeedway", "launchbase", "finalZoneErect")
EXE_SONGS = ("too-slow", "you-cant-run", "triple-trouble", "endless", "endless-og", "cycles", "execution", "faker",
             "black-sun", "relax", "round-a-bout", "spike-trap", "prey", "fight-or-flight", "slaybells", "substantial")
EXE_COMMON = [("shared", "events/daSTAT"), ("shared", "events/P3_Stat"), ("shared", "events/jumpscares/sonicJUMPSCARE"),
              ("shared", "notekinds/staticnote/hitStatic"), ("shared", "sonicHUD/healthbar-light", "image")] + [
    ("shared", "events/jumpscares/" + _n, "image") for _n in ("Sonic", "Tails", "Knuckles", "Eggman",
                                                               "SHADOWTHEFREAKINGHEDGEHOG")] + [
    ("shared", "sonicHUD/sonic1/" + _n, "image") for _n in ("misses", "time", "score", "colon", "health")] + [
    ("shared", "sonicHUD/sonic1/numbers", "grid", 7, 11), ("shared", "songIntros/encore", "image")]
EXE_SOUNDS = [("exe_" + _n, "sounds/" + _n) for _n in (
    "staticBUZZ", "sppok", "datOneSound", "jumpscare25", "TailsScreamLOL", "KnucklesScreamLOL", "EggmanScreamLOL",
    "vboom", "flatBONK", "hitStatic1", "Ring")]
EXE_EXTRA = {
    "hillAct2": [("shared", "RedVG", "image")],
    "majinForest": [("shared", "BlueVG", "image")] + [("shared", "events/majin-count/" + _n, "image")
                                                       for _n in ("three", "two", "one", "gofun")],
    "dancefloor": [("shared", "events/sunky/sunker")] + [("shared", "events/sunky/" + _n, "image")
                                                          for _n in ("cereal", "sunkyMunch", "sunkage")],
    "dancefloorOG": [("shared", "events/sunky/SpingeBinge", "image")],
    "emeraldChamber": [("shared", "events/spacebar_icon")],
    "stardustSpeedway": [("shared", "characters/running_sonic_sheet"), ("shared", "characters/Furnace_sheet"),
                         ("shared", "stages/stardustSpeedway/extra/furnace_gotcha", "image")],
    "launchbase": [("shared", "statix"), ("shared", "events/fatalpopups/error_popups"),
                   ("shared", "sonicHUD/sonic3/healthbar", "image"), ("shared", "sonicHUD/sonic3/numbers", "grid", 7, 11)] + [
        ("shared", "sonicHUD/sonic3/" + _n, "image") for _n in ("misses", "time", "score", "colon")],
    "hillAct3": [("shared", "notekinds/ringnote/Counter", "image")],  # EXERingMechanic.hxc's ring counter
    "eggLab": [("shared", "events/fearbar/fearbar", "image"), ("shared", "events/fearbar/fearbarBG", "image")],
    "finalZoneErect": [("shared", "events/xenoAnims/getaway"), ("shared", "characters/hisleg"),
                       ("shared", "characters/hisleg3"), ("shared", "RedderVG", "image"),
                       ("shared", "songIntros/circle-default", "image"), ("shared", "songIntros/text-default", "image")],
}
EXE_EXTRA_SOUNDS = {
    "emeraldChamber": [("exe_" + _n, "sounds/" + _n) for _n in ("robot", "sonic", "PowerUp", "beam")],
}
for _sid in EXE_STAGES:
    STAGE_SCRIPT_SPRITES[_sid] = EXE_COMMON + EXE_EXTRA.get(_sid, []) + [
        ("shared", f"songIntros/{_song}/{_part}", "image") for _song in EXE_SONGS for _part in ("circle", "text")] + [
        ("shared", "songIntros/milk/circle", "image"), ("shared", "songIntros/milk-og/circle", "image")]
    STAGE_SCRIPT_SOUNDS[_sid] = EXE_SOUNDS + EXE_EXTRA_SOUNDS.get(_sid, [])

W1_SOUNDS = [("w1_Gun_Prep", "weekend1/sounds/Gun_Prep"), ("w1_Pico_Bonk", "weekend1/sounds/Pico_Bonk")] + [
    (f"w1_shot{i}", f"weekend1/sounds/shot{i}") for i in range(1, 5)]
STAGE_SCRIPT_SPRITES["phillyStreets"] = [("weekend1", "phillyStreets/phillySkybox", "image")] + W1_SPRITES
for _sid in ("phillyStreetsErect", "phillyStreetsHarder"):
    STAGE_SCRIPT_SPRITES[_sid] = [("weekend1", "phillyStreets/erect/phillySkybox", "image"),
                                  ("weekend1", "phillyStreets/erect/mistMid", "image"),
                                  ("weekend1", "phillyStreets/erect/mistBack", "image")] + W1_SPRITES
for _sid in ("phillyStreets", "phillyStreetsErect", "phillyStreetsHarder"):
    STAGE_SCRIPT_SOUNDS[_sid] = W1_SOUNDS
SKY_SOUNDS = [("sky_boyHawk", "sounds/boyfriendHawk"), ("sky_tomatoSplat", "sounds/tomatoSplat"),
              ("sky_picoRaspberry", "sounds/picoRaspberry")]
for _sid in ("theShift", "theShiftErect", "theShiftDark", "theShiftDarkErect", "theShiftManifest",
             "theShiftManifestErect", "theShiftScenecore"):
    STAGE_SCRIPT_SOUNDS[_sid] = SKY_SOUNDS
    STAGE_SCRIPT_SOUNDS[_sid.replace("Erect", "Harder")] = SKY_SOUNDS
# the Pico mix's cup throw (theShiftManifestErect.hxc picoCupCutscene, the water outcome)
SKY_CUP_SOUNDS = [("sky_" + n, "sounds/manifestCutscene/" + n) for n in (
    "runYoPockets", "waterThrow", "waterSplat", "demonAngry", "skyYell", "flexatone", "cupHittinTheGround")]
for _sid in ("theShiftManifestErect", "theShiftManifestHarder"):
    STAGE_SCRIPT_SOUNDS[_sid] = SKY_SOUNDS + SKY_CUP_SOUNDS
for _kid in KAPI_STAGES:
    STAGE_SCRIPT_SOUNDS[_kid] = [("kapi_startSong", "sounds/gameplay/countdown/kapi/startSong")]
for _kid in ("dpz_kapiArcadeNew",):
    STAGE_SCRIPT_SOUNDS[_kid] = STAGE_SCRIPT_SOUNDS[_kid] + [
        ("kapi_gameOver", "music/gameplay/gameover/gameOver-newKapi"),
        ("kapi_gameOverEnd", "music/gameplay/gameover/gameOverEnd-newKapi"),
        ("kapi_fnf_loss_sfx", "sounds/gameplay/gameover/fnf_loss_sfx-newKapi")]


NOTE_DIRS = ("left", "down", "up", "right")
COVER_COLORS = ("Purple", "Blue", "Green", "Red")


def _style_path(asset_path):
    """A note style's assetPath as the game names the picture ("default:" means the base game's)."""
    if not asset_path:
        return None
    return asset_path.split(":", 1)[1] if ":" in asset_path else asset_path


def build_mod_notestyles(build, ids_needed):
    """Note styles that mods add (data/notestyles/<id>.json, other than funkin and pixel), written to
    Data/NoteStyles.luau for NoteStyles.luau to read. Anything a style leaves out comes from funkin."""
    ok = True
    styles = {}
    for name, path in sorted(list_in_build(build, "data/notestyles").items()):
        sid = name[:-5] if name.endswith(".json") else None
        if not sid or sid in ("funkin", "pixel"):
            continue
        try:
            d = load_json(path)
        except ValueError as e:
            print(f"!! could not read note style {name}: {e}")
            ok = False
            continue
        a = d.get("assets") or {}
        out = {"id": clean(sid), "fallback": d.get("fallback") or "funkin"}

        def atlas(rel):
            nonlocal ok
            lib = rel.split(":", 1)[0] if rel and ":" in rel else None
            rel = _style_path(rel)  # "shared:x" names a library; the files are found without it
            if rel and lib and lib not in ("shared", "default", "preload") and not find_in_build(build, "images/" + rel, ".png"):
                rel = lib + "/" + rel  # only in a week library (like week6:pixelNoteHoldCover): built under that name
                if rel not in done:
                    done.add(rel)
                    png = find_lib(build, lib, "images/" + rel.split("/", 1)[1], ".png")
                    xml = find_lib(build, lib, "images/" + rel.split("/", 1)[1], ".xml")
                    if png and xml:
                        ok &= build_atlas_from(png, xml, "images/" + rel, ids_needed)
                    else:
                        print(f"!! MISSING spritesheet images/{rel}.png / .xml")
                        ok = False
                return rel
            if rel and rel not in done:
                done.add(rel)
                ok &= build_atlas(build, "images/" + rel, ids_needed)
            return rel
        done = set()

        note = a.get("note")
        if note and note.get("assetPath"):
            nd = note.get("data") or {}
            out["note"] = {"atlas": atlas(note["assetPath"]), "scale": note.get("scale", 1),
                           "pixel": bool(note.get("isPixel")),
                           "animated": bool(note.get("animated")),
                           "prefixes": [(nd.get(dr) or {}).get("prefix", "note" + dr.capitalize()) for dr in NOTE_DIRS]}
        strum = a.get("noteStrumline")
        if strum and strum.get("assetPath"):
            sd = strum.get("data") or {}
            def pre(dr, kind):
                return (sd.get(dr + kind) or {}).get("prefix", kind.lower() + dr.capitalize() + "0")
            out["strum"] = {"atlas": atlas(strum["assetPath"]), "scale": strum.get("scale", 1),
                            "offsets": strum.get("offsets") or [0, 0],
                            "static": [pre(dr, "Static") for dr in NOTE_DIRS],
                            "press": [pre(dr, "Press") for dr in NOTE_DIRS],
                            "confirm": [pre(dr, "Confirm") for dr in NOTE_DIRS]}
        hold = a.get("holdNote")
        if hold and hold.get("assetPath"):
            grid = _style_path(hold["assetPath"])
            rel = "images/" + grid
            png = find_in_build(build, rel, ".png")
            hlib = hold["assetPath"].split(":", 1)[0] if ":" in hold["assetPath"] else None
            if not png and hlib and hlib not in ("shared", "default", "preload"):
                # only in a week library (like week6:weeb/pixelUI/arrowEndsNew): built under that name
                png = find_lib(build, hlib, rel, ".png")
                if png:
                    grid = hlib + "/" + grid
                    rel = "images/" + grid
            if png:
                W, H = Image.open(png).size
                ok &= build_grid(build, rel, W // 8, H, ids_needed, png=png)
                pixel = bool(hold.get("isPixel"))
                out["hold"] = {"grid": grid, "scale": hold.get("scale", 1), "frameW": W // 8, "frameH": H,
                               "endOffset": hold.get("endOffset", 1 if pixel else 0.5),
                               "bottomClip": hold.get("bottomClip", 1 if pixel else 0.9),
                               "offsets": hold.get("offsets") or [0, 0]}
                if "alpha" in hold:  # (a Psych mod's holds are 60% see-through)
                    out["hold"]["alpha"] = hold["alpha"]
            else:
                print(f"!! MISSING hold note picture {rel}.png")
                ok = False
        splash = a.get("noteSplash")
        if splash and splash.get("assetPath"):
            sd = splash.get("data") or {}
            out["splash"] = {"atlas": atlas(splash["assetPath"]), "scale": splash.get("scale", 1),
                             "alpha": splash.get("alpha", 1), "offsets": splash.get("offsets") or [0, 0],
                             "fps": sd.get("framerateDefault", 24), "fpsVariance": sd.get("framerateVariance", 2),
                             "enabled": sd.get("enabled", True),
                             "prefixes": [[x.get("prefix", "") for x in (sd.get(dr + "Splashes") or [])] for dr in NOTE_DIRS]}
        cover = a.get("holdNoteCover")
        if cover:
            cd = cover.get("data") or {}
            atlases, start, hold_, fin = [], [], [], []
            for dr in NOTE_DIRS:
                e = cd.get(dr) or {}
                atlases.append(atlas(e.get("assetPath") or cover.get("assetPath") or None) or "")
                start.append((e.get("start") or {}).get("prefix", ""))
                hold_.append((e.get("hold") or {}).get("prefix", ""))
                fin.append((e.get("end") or {}).get("prefix", ""))
            if all(atlases):
                out["cover"] = {"atlases": atlases, "scale": cover.get("scale", 1),
                                "alpha": cover.get("alpha", 1), "enabled": cd.get("enabled", True),
                                "offsets": cover.get("offsets") or [0, 0],
                                "start": start, "hold": hold_, "finish": fin}
            elif cd.get("enabled") is False or "alpha" in cover:
                out["cover"] = {"enabled": cd.get("enabled", True), "alpha": cover.get("alpha", 1)}

        # countdown: sounds always; pictures only when they're big enough to see
        sounds = []
        pics = {}
        for i, (key, pic) in enumerate((("countdownThree", None), ("countdownTwo", "ready"),
                                        ("countdownOne", "set"), ("countdownGo", "go"))):
            e = a.get(key) or {}
            audio = _style_path((e.get("data") or {}).get("audioPath"))
            if audio:
                snd = "notestyle_" + clean(audio.replace("/", "_"))
                ok &= copy_audio(build, "sounds/" + audio, snd, ids_needed)
                sounds.append(snd)
            else:
                sounds.append("")
            if pic and e.get("assetPath") and (e.get("scale") or 1) >= 0.01:
                cpath = _style_path(e["assetPath"])
                cpng = find_in_build(build, "images/" + cpath, ".png")
                # a fully see-through picture (Sonic.exe's invisibleReady) hides that count
                # (and a missing one shows nothing in the game either)
                if cpng and Image.open(cpng).convert("RGBA").getextrema()[3][1] > 0:
                    pics[pic] = cpath
        out["countdown"] = {"sounds": sounds, "hidden": not pics}
        if pics:
            first = next(iter(pics.values()))
            out["countdown"]["path"] = first[: first.rfind("/") + 1]
            out["countdown"]["scale"] = (a.get("countdownGo") or {}).get("scale", 1)
            # each picture by its own name (Sonic.exe's saturn: tails_2, tails_1, tails_go)
            out["countdown"]["pics"] = pics
            for cpath in sorted(set(pics.values())):
                ok &= build_image(build, "images/" + cpath, ids_needed)

        def popup_dir(keys, suffix):
            paths = [_style_path((a.get(k) or {}).get("assetPath")) for k in keys]
            if not all(paths):
                return None
            base = paths[0][: paths[0].rfind("/") + 1]
            return base if all(p.startswith(base) for p in paths) else None
        # a style can hide the rating and combo pop-ups by giving them scale 0 or alpha 0 (Sonic.exe Rerun)
        js = a.get("judgementSick") or {}
        if js and ((js.get("scale") is not None and js["scale"] <= 0.01) or js.get("alpha") == 0):
            out["popupsHidden"] = True
        jd = popup_dir(("judgementSick", "judgementGood", "judgementBad", "judgementShit"), "")
        if jd:
            out["judgement"] = {"path": jd, "scale": (a.get("judgementSick") or {}).get("scale", 1)}
            for r in ("sick", "good", "bad", "shit"):
                ok &= _popup_image(build, "images/" + jd + r, js.get("isPixel"), ids_needed)
        cd_ = popup_dir([f"comboNumber{i}" for i in range(10)], "")
        if cd_:
            out["combo"] = {"path": cd_ + "num", "scale": (a.get("comboNumber0") or {}).get("scale", 1)}
            for i in range(10):
                ok &= _popup_image(build, f"images/{cd_}num{i}", (a.get("comboNumber0") or {}).get("isPixel"), ids_needed)
        styles[clean(sid)] = out
    write_module(os.path.join("Data", "NoteStyles.luau"),
                 "-- Generated by tools/build_assets.py from mods' data/notestyles. Don't edit by hand.\n"
                 f"return {to_luau(styles)}\n")
    print(f"ok {len(styles)} mod note style(s)")
    return ok


def scan_chart_events(chart, stages_used, event_images, event_sounds):
    """Stages a chart switches to (ChangeStage) and the pictures and sounds its events show and play."""
    for e in chart.get("events") or []:
        kind, v = e.get("e"), e.get("v")
        if not isinstance(v, dict):
            continue
        if kind == "ChangeStage" and v.get("stageid"):
            stages_used.add(str(v["stageid"]))
        elif kind == "ShowImageEvent" and v.get("image"):
            event_images.add(str(v["image"]))
        elif kind == "extra-events-playSoundEvent" and v.get("audioName"):
            event_sounds.add(str(v["audioName"]))
    # note kinds that play their own sounds (Corruption's CorruptNote and BulletNote)
    kinds = set()
    for notes in (chart.get("notes") or {}).values():
        for n in notes if isinstance(notes, list) else []:
            if isinstance(n, dict) and n.get("k"):
                kinds.add(n["k"])
    if "corrupt" in kinds:
        event_sounds.update(("corrupt1", "corrupt2", "corrupt3"))
    if "bullet" in kinds:
        event_sounds.update(("hankshoot", "gunshotPierce"))


# EXEhud.hxc colours the Rerun score and multiplier with shaders: colour = tint * the picture's red.
# Roblox has no shaders, so each tint is a picture of its own: shared/rerunUI/Numbers<Name>.
RERUN_NUMBER_TINTS = {"Yellow": (1.0, 0.878, 0.4), "Blue": (0.063, 0.165, 0.42), "Purple": (0.72, 0.1, 1.0),
                      "White": (1.0, 1.0, 1.0)}


def build_rerun_number_tints(build, ids_needed):
    png = find_in_build(build, "images/rerunUI/Numbers", ".png")
    xml = find_in_build(build, "images/rerunUI/Numbers", ".xml")
    if not (png and xml):
        return True  # Sonic.exe Rerun isn't in this build
    ok = True
    gen = os.path.join(PROJECT, ".gen", "rerun")
    os.makedirs(gen, exist_ok=True)
    src = Image.open(png).convert("RGBA")
    r, _, _, a = src.split()
    for name, (tr, tg, tb) in RERUN_NUMBER_TINTS.items():
        img = Image.merge("RGBA", (r.point(lambda v: round(v * tr)), r.point(lambda v: round(v * tg)),
                                   r.point(lambda v: round(v * tb)), a))
        out = os.path.join(gen, f"Numbers{name}.png")
        # written only when it changes, so the build's record of what it made stays valid
        old = Image.open(out).convert("RGBA").tobytes() if os.path.isfile(out) else None
        if old != img.tobytes():
            img.save(out)
        xml_out = os.path.join(gen, f"Numbers{name}.xml")
        if not os.path.isfile(xml_out) or open(xml_out, "rb").read() != open(xml, "rb").read():
            shutil.copyfile(xml, xml_out)
        ok &= build_atlas_from(out, xml_out, f"images/shared/rerunUI/Numbers{name}", ids_needed)
    return ok


def build_gameplay(build, ids_needed, song_audio=True):
    """Gameplay: the note skin, the HUD, popups, countdown, icons, stages, charts and song audio."""
    ok = True
    for rel in ("images/notes", "images/noteStrumline", "images/noteSplashes",
                "images/holdCoverPurple", "images/holdCoverBlue", "images/holdCoverGreen", "images/holdCoverRed"):
        ok &= build_atlas(build, rel, ids_needed)
    # 8 columns: hold body + end cap for purple, blue, green, red
    ok &= build_grid(build, "images/NOTE_hold_assets", 52, 87, ids_needed)
    # the pixel note style (data/notestyles/pixel.json, week 6): arrows, splashes and hold covers
    for asset in ("weeb/pixelUI/arrows-pixels", "pixelNoteSplash", "pixelNoteHoldCover"):
        png = find_lib(build, "week6", "images/" + asset, ".png")
        xml = find_lib(build, "week6", "images/" + asset, ".xml")
        if png and xml:
            ok &= build_atlas_from(png, xml, "images/week6/" + asset, ids_needed)
        else:
            print(f"!! MISSING pixel note picture week6:{asset}")
            ok = False
    # the pixel hold trail: 8 columns, each as wide as the picture / 8
    png = find_lib(build, "week6", "images/weeb/pixelUI/arrowEndsNew", ".png")
    if png:
        W, H = Image.open(png).size
        ok &= build_grid(build, "images/week6/weeb/pixelUI/arrowEndsNew", W // 8, H, ids_needed, png=png)
    else:
        print("!! MISSING pixel note picture week6:weeb/pixelUI/arrowEndsNew")
        ok = False
    ok &= build_mod_notestyles(build, ids_needed)
    ok &= build_rerun_number_tints(build, ids_needed)
    pics = ["images/healthBar", "images/funkay"]  # funkay: the loading screen picture
    for style in ("funkin", "pixel"):
        pics += [f"images/ui/countdown/{style}/{n}" for n in ("ready", "set", "go")]
        pics += [f"images/ui/popup/{style}/{n}" for n in ("sick", "good", "bad", "shit", "combo")]
        pics += [f"images/ui/popup/{style}/num{i}" for i in range(10)]
    for rel in pics:
        ok &= build_image(build, rel, ids_needed)

    # health icons: every icons/icon-*.png, cut into square frames (normal, losing, winning)
    icons = list_in_build(build, "images/icons")
    for name in sorted(icons):
        if name.endswith(".png"):
            size = Image.open(icons[name]).size[1]
            ok &= build_grid(build, "images/icons/" + name[:-4], size, size, ids_needed)
    char_icons = {}
    for name, path in sorted(list_in_build(build, "data/characters").items()):
        if name.endswith(".json"):
            try:
                d = load_json(path)
            except ValueError:
                continue
            h = d.get("healthIcon") or {}
            char_icons[name[:-5]] = {"id": h.get("id") or name[:-5], "isPixel": bool(h.get("isPixel")),
                                     "flipX": bool(h.get("flipX")), "name": d.get("name") or name[:-5]}
    write_module(os.path.join("Data", "Characters.luau"),
                 "-- Generated by tools/build_assets.py from data/characters. Don't edit by hand.\n"
                 "-- Each character's health icon (and display name).\n"
                 f"return {to_luau(char_icons)}\n")

    sounds = {
        "missnote1": "sounds/missnote1", "missnote2": "sounds/missnote2", "missnote3": "sounds/missnote3",
        "introTHREE": "sounds/gameplay/countdown/funkin/introTHREE",
        "introTWO": "sounds/gameplay/countdown/funkin/introTWO",
        "introONE": "sounds/gameplay/countdown/funkin/introONE",
        "introGO": "sounds/gameplay/countdown/funkin/introGO",
        "pixel_introTHREE": "sounds/gameplay/countdown/pixel/introTHREE",
        "pixel_introTWO": "sounds/gameplay/countdown/pixel/introTWO",
        "pixel_introONE": "sounds/gameplay/countdown/pixel/introONE",
        "pixel_introGO": "sounds/gameplay/countdown/pixel/introGO",
        "breakfast": "music/breakfast/breakfast",
        "gameOver": "music/gameplay/gameover/gameOver",
        "gameOverEnd": "music/gameplay/gameover/gameOverEnd",
        "fnf_loss_sfx": "sounds/gameplay/gameover/fnf_loss_sfx",
    }
    sounds.update(GAMEOVER_SOUNDS)
    for name, rel in sounds.items():
        ok &= copy_audio(build, rel, name, ids_needed)

    # charts: data/songs/<id>/<id>-chart[-variation].json -> Data/Charts/<id>/<variation>/<difficulty>
    stages_used = set()
    event_images, event_sounds = set(), set()
    charts = 0
    for song_id, folder in list_in_build(build, "data/songs").items():
        if not os.path.isdir(folder):
            continue
        for name in sorted(os.listdir(folder)):
            m = re.match(re.escape(song_id) + r"-chart(?:-([\w-]+))?\.json$", name)
            if m:
                try:
                    chart_json = load_json(os.path.join(folder, name))
                    charts += write_chart_modules(song_id, m.group(1) or "default", chart_json)
                    scan_chart_events(chart_json, stages_used, event_images, event_sounds)
                except ValueError as e:
                    print(f"!! could not read {name}: {e}")
                    ok = False
            m = re.match(re.escape(song_id) + r"-metadata(?:-([\w-]+))?\.json$", name)
            if m:
                try:
                    st = (load_json(os.path.join(folder, name)).get("playData") or {}).get("stage")
                    if st:
                        stages_used.add(st)
                except ValueError:
                    pass
        if song_audio:
            audio_dir = None
            bases = ["assets/songs", "assets/preload/songs", "songs"]
            if os.path.isdir(os.path.join(build, "mods")):
                bases = [f"mods/{m}/songs" for m in sorted(os.listdir(os.path.join(build, "mods")))] + bases
            for base in bases:
                if os.path.isdir(os.path.join(build, base, song_id)):
                    audio_dir = os.path.join(build, base, song_id)
                    break
            if audio_dir:
                for f in sorted(os.listdir(audio_dir)):
                    base, ext = os.path.splitext(f)
                    if ext.lower() in (".ogg", ".mp3", ".wav") and (base.startswith("Inst") or base.startswith("Voices")):
                        key = f"songs_{song_id}_{base}"
                        os.makedirs(os.path.join(UPLOAD, "audio"), exist_ok=True)
                        shutil.copyfile(os.path.join(audio_dir, f), os.path.join(UPLOAD, "audio", key + ext))
                        ids_needed["Sounds"].append(key)
    print(f"ok {charts} chart modules")
    # pictures and sounds that chart events show and play (Corruption's ShowImageEvent and playSound)
    for asset in sorted(event_images):
        rel = "images/shared/" + asset
        png = find_lib(build, "shared", "images/" + asset, ".png")
        if not png:
            # Sonic.exe Rerun's own ShowImageEvent keeps its pictures in images/Showimage
            png = find_lib(build, "shared", "images/Showimage/" + asset, ".png")
            if png:
                rel = "images/shared/Showimage/" + asset
        if not png:
            print(f"!! MISSING event picture images/{asset}.png")
            ok = False
            continue
        img = Image.open(png).convert("RGBA")
        ok &= build_image(build, rel, ids_needed, img=img, source=os.path.relpath(png, build))
    for snd in sorted(event_sounds):
        name = "event_" + snd
        if name not in ids_needed["Sounds"]:
            ok &= copy_audio(build, "sounds/" + snd, name, ids_needed)
    if song_audio:
        # the Pico mixes, Winter Horrorland and Monster play as one mixed file each
        from merge_song_audio import load_metadata, merge_songs
        added, removed = merge_songs(os.path.join(UPLOAD, "audio"), load_metadata(build))
        gone = set(removed)
        ids_needed["Sounds"][:] = [k for k in ids_needed["Sounds"] if k not in gone] + added
        if added:
            print(f"ok {len(added)} songs mixed into one file each ({len(removed)} separate files removed)")
    if not song_audio:
        print("   note: song audio skipped (--no-song-audio); songs play with a silent clock until it's added")

    # stages: the data for every stage, and the pictures of the ones songs use
    done = {}
    for name, path in sorted(list_in_build(build, "data/stages").items()):
        if not name.endswith(".json"):
            continue
        stage_id = name[:-5]
        try:
            data = load_json(path)
        except ValueError as e:
            print(f"!! could not read stage {stage_id}: {e}")
            continue
        # some stage editors write junk here (Vs Hijinx: "Generated By: Nova Stage Editor v2.1.0");
        # the game treats an unknown library as the default one, so do the same
        if not re.fullmatch(r"[A-Za-z0-9_-]+", str(data.get("directory") or "shared")):
            data["directory"] = "shared"
        if stage_id not in stages_used:
            continue  # no song uses it, so its pictures aren't built either
        # a prop with no picture at all can't be built in the game either (it skips it)
        data["props"] = [p for p in data.get("props", []) if p.get("assetPath")]
        # blends a stage's script sets on its props (not in the .json); Play/Stage draws them as shades
        for prop in data.get("props", []):
            blend = SCRIPT_BLENDS.get(stage_id, {}).get(prop.get("name"))
            if blend:
                prop["blend"] = blend
        write_module(os.path.join("Data", "Stages", stage_id + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/stages/{name}. Don't edit by hand.\n"
                     f"return {to_luau(data)}\n")
        lib = data.get("directory") or "shared"
        for prop in data.get("props", []):
            asset = prop.get("assetPath") or ""
            plib = lib
            if ":" in asset:
                plib, asset = asset.split(":", 1)
            # named <library>/<path> so two weeks' "erect/bg" don't clash; the game looks it up the same way
            rel = f"images/{plib}/{asset}"
            shade_key = rel + ("Glow" if prop.get("blend") == "addGlow" else "Shade")
            if prop.get("blend") in SHADE_BLENDS and not prop.get("animations"):
                if not asset or asset.startswith("#") or shade_key in done:
                    continue
            elif not asset or asset.startswith("#") or rel in done:
                continue
            kind = prop.get("animType") or "sparrow"
            if kind == "animateatlas":
                anim_path = find_lib(build, plib, "images/" + asset + "/Animation", ".json")
                if not anim_path:
                    print(f"!! MISSING stage texture atlas images/{asset}/Animation.json ({stage_id})")
                    done[rel] = False
                    ok = False
                    continue
                # animations played by symbol name (flixel-animate's addBySymbol), like the Harder
                # Christmas mall's front crowd ("BOPPERS_EXPORT", the atlas's own main symbol)
                prop_symbols = sorted({a["prefix"] for a in prop.get("animations", [])
                                       if a.get("animType") == "symbol" and a.get("prefix")})
                done[rel] = build_animate(build, rel, ids_needed, symbol_anims=prop_symbols, anim_path=anim_path)
                ok &= done[rel]
                continue
            if kind == "grid":
                png = find_lib(build, plib, "images/" + asset, ".png")
                if not png:
                    print(f"!! MISSING script picture images/{asset}.png ({stage_id})")
                    done[rel] = False
                    ok = False
                    continue
                done[rel] = build_grid(build, rel, entry[3], entry[4], ids_needed, png=png)
                ok &= done[rel]
                continue
            if kind == "packer":
                png = find_lib(build, plib, "images/" + asset, ".png")
                txt = find_lib(build, plib, "images/" + asset, ".txt")
                done[rel] = build_packer(build, rel, ids_needed, png=png, txt=txt)
                ok &= done[rel]
                continue
            png = find_lib(build, plib, "images/" + asset, ".png")
            xml = find_lib(build, plib, "images/" + asset, ".xml")
            if not png:
                print(f"!! MISSING stage picture images/{asset}.png ({stage_id})")
                done[rel] = False
                ok = False
                continue
            if xml and prop.get("animations"):
                done[rel] = build_atlas_from(png, xml, rel, ids_needed)
            elif prop.get("blend") in SHADE_BLENDS and not prop.get("animations"):
                # Roblox can't blend "overlay" or "multiply": Play/Stage draws a black (and white) shade instead
                suffix = "Glow" if prop["blend"] == "addGlow" else "Shade"
                done[rel + suffix] = build_image(build, rel + suffix, ids_needed, img=make_shade(png, prop["blend"]),
                                                 source=os.path.relpath(png, build))
            else:
                img = Image.open(png).convert("RGBA")
                done[rel] = build_image(build, rel, ids_needed, img=img, source=os.path.relpath(png, build))
        # sprites the stage's and songs' scripts add (scripts/stages, scripts/songs); the game's Play/Scripts uses them
        # (the game over's own sprites ride along with the main stage, which is always built)
        extra = STAGE_SCRIPT_SPRITES["__gameover"] if stage_id == "mainStage" else []
        for entry in STAGE_SCRIPT_SPRITES.get(stage_id, []) + extra:
            plib, asset = entry[0], entry[1]
            kind = entry[2] if len(entry) > 2 else "sparrow"
            rel = f"images/{plib}/{asset}"
            if rel in done:
                continue
            if kind == "animate":
                anim_path = find_lib(build, plib, "images/" + asset + "/Animation", ".json")
                if not anim_path:
                    print(f"!! MISSING script texture atlas images/{asset}/Animation.json ({stage_id})")
                    done[rel] = False
                    ok = False
                    continue
                done[rel] = build_animate(build, rel, ids_needed, anim_path=anim_path)
                ok &= done[rel]
                continue
            if kind == "grid":
                png = find_lib(build, plib, "images/" + asset, ".png")
                if not png:
                    print(f"!! MISSING script picture images/{asset}.png ({stage_id})")
                    done[rel] = False
                    ok = False
                    continue
                done[rel] = build_grid(build, rel, entry[3], entry[4], ids_needed, png=png)
                ok &= done[rel]
                continue
            if kind == "image":
                png = find_lib(build, plib, "images/" + asset, ".png")
                if not png:
                    print(f"!! MISSING script picture images/{asset}.png ({stage_id})")
                    done[rel] = False
                    ok = False
                    continue
                img = Image.open(png).convert("RGBA")
                done[rel] = build_image(build, rel, ids_needed, img=img, source=os.path.relpath(png, build))
                ok &= done[rel]
                if asset.split("/")[-1] in ADD_GLOW_PICTURES:
                    # a mist the script draws with ADD: its glow is what Play/BaseStages draws
                    build_image(build, rel + "Glow", ids_needed, img=make_shade(png, "addGlow"),
                                source=os.path.relpath(png, build))
                continue
            png = find_lib(build, plib, "images/" + asset, ".png")
            xml = find_lib(build, plib, "images/" + asset, ".xml")
            if not png or not xml:
                print(f"!! MISSING script sprite images/{asset}.png / .xml ({stage_id})")
                done[rel] = False
                ok = False
                continue
            done[rel] = build_atlas_from(png, xml, rel, ids_needed)
            ok &= done[rel]
        for name, srel in STAGE_SCRIPT_SOUNDS.get(stage_id, []):
            if name not in ids_needed["Sounds"]:
                ok &= copy_audio(build, srel, name, ids_needed)
        print(f"ok stage {stage_id}")
    return ok


def parse_packer(txt_path):
    """Sparrow's older cousin (flixel's FlxAtlasFrames.fromSpriteSheetPacker): lines of "name = x y w h"."""
    frames = []
    with open(txt_path, "rb") as f:
        for line in f.read().decode("utf-8-sig").splitlines():
            if "=" not in line:
                continue
            name, rest = line.split("=", 1)
            nums = rest.split()
            if len(nums) < 4:
                continue
            x, y, w, h = (int(float(v)) for v in nums[:4])
            frames.append(dict(name=name.strip(), x=x, y=y, w=w, h=h, fx=0, fy=0, fw=w, fh=h, rotated=False))
    return frames


def build_packer(build, rel, ids_needed, png=None, txt=None):
    png = png or find_in_build(build, rel, ".png")
    txt = txt or find_in_build(build, rel, ".txt")
    if not png or not txt:
        print(f"!! MISSING packer sheet {rel}.png / .txt")
        return False
    sheet = Image.open(png).convert("RGBA")
    frames = parse_packer(txt)
    crops = [sheet.crop((fr["x"], fr["y"], fr["x"] + fr["w"], fr["y"] + fr["h"])) for fr in frames]
    out = [dict(name=fr["name"], crop=i, fx=0, fy=0, fw=fr["w"], fh=fr["h"], ow=fr["w"], oh=fr["h"])
           for i, fr in enumerate(frames)]
    return write_packed_atlas(rel, crops, out, ids_needed, f"{rel}.png + .txt")


def character_asset(asset):
    """'shared:characters/bf' -> 'images/characters/bf' (the library folder is searched anyway)."""
    if ":" in asset:
        asset = asset.split(":", 1)[1]
    return "images/" + asset


# texture atlases that mods' characters only use in cutscenes (Vs Whitty's talking, intros and the
# Pico haymaker death); they wait until cutscenes are ported, so they aren't built or uploaded yet
CUTSCENE_ATLAS_WORDS = ("cutscene", "lofightintro", "ballisticintro", "picohaymaker")


# Corruption's download lacks these characters' art (characters/soul/erect): each is drawn as the closest
# character the mod or the base game does have
CHARACTER_STAND_INS = {
    "bferect": "bf", "bfdepress": "bf", "bferectworried": "bf", "bferectguitar": "bf",
    "soulerect": "bfsoul", "soulerectanim": "bfsoul", "soulerectguitar": "bfsoul",
}


def character_art_exists(build, rel):
    """A spritesheet (rel.png) or a texture atlas folder (rel/Animation.json)."""
    return bool(find_in_build(build, rel, ".png") or find_in_build(build, rel + "/Animation", ".json"))


def build_characters(build, ids_needed, only=None):
    """Every character's data (Data/CharacterData/<id>) and its spritesheets or texture atlases:
    sparrow and multisparrow -> Atlases, animateatlas and multianimateatlas -> Animate, packer -> Atlases."""
    ok = True
    done = {}
    script_done = {}
    count = 0
    for name, path in sorted(list_in_build(build, "data/characters").items()):
        if not name.endswith(".json"):
            continue
        char_id = name[:-5]
        if only and char_id not in only:
            continue
        try:
            data = load_json(path)
        except ValueError as e:
            print(f"!! could not read character {char_id}: {e}")
            ok = False
            continue
        if char_id == "none":
            # "none" is how a song says "nobody in this slot" (Vs Hijinx has no girl); the game never
            # draws it, so only its data is kept and its blank picture isn't uploaded
            write_module(os.path.join("Data", "CharacterData", char_id + ".luau"),
                         f"-- Generated by tools/build_assets.py from data/characters/{name}. Don't edit by hand.\n"
                         f"return {to_luau(data)}\n")
            continue
        if char_id in CHARACTER_STAND_INS and not character_art_exists(build, character_asset(data.get("assetPath") or "")):
            # the mod's own download lacks this character's art: draw it as a close stand-in instead
            stand_in = CHARACTER_STAND_INS[char_id]
            print(f"   note: {char_id}: its art isn't in the mod, drawn as {stand_in} instead")
            data = load_json(list_in_build(build, "data/characters")[stand_in + ".json"])
        render = data.get("renderType") or "sparrow"
        main = character_asset(data.get("assetPath") or "")
        animate = render in ("animateatlas", "multianimateatlas")
        # which file each animation draws from, and what kind it is
        wanted = {}  # rel -> (kind, set of symbol names)
        wanted[main] = ("animate" if animate else ("packer" if render == "packer" else "sparrow"), set())
        kept = []
        for anim in data.get("animations", []):
            ap = (anim.get("assetPath") or "").lower()
            if "/cutscene/" in ap or (render.startswith("multi") and any(k in ap for k in CUTSCENE_ATLAS_WORDS)):
                # cutscene-only animations (like Tankman's Stress ending) wait until cutscenes are ported
                print(f"   note: {char_id}: skipping cutscene animation {anim.get('name')} for now")
                continue
            if anim.get("assetPath") and render.startswith("multi") and \
                    not character_art_exists(build, character_asset(anim["assetPath"])):
                print(f"   note: {char_id}: skipping animation {anim.get('name')}, its art isn't in the mod")
                continue
            kept.append(anim)
        data["animations"] = kept
        for anim in kept:
            rel = main
            kind = wanted[main][0]
            if anim.get("assetPath") and render.startswith("multi"):
                rel = character_asset(anim["assetPath"])
                kind = anim.get("renderType") or ("animate" if animate else "sparrow")
                if kind == "animateatlas":
                    kind = "animate"  # Kapi's Pyoro: a multisparrow character whose death is a texture atlas
                if kind not in ("sparrow", "animate"):
                    kind = "animate" if animate else "sparrow"
                anim["assetPath"] = rel[len("images/"):]
                anim["renderType"] = kind
            else:
                anim.pop("assetPath", None)
            entry = wanted.setdefault(rel, (kind, set()))
            if kind == "animate" and anim.get("animType") == "symbol" and anim.get("prefix"):
                entry[1].add(anim["prefix"])
        data["assetPath"] = main[len("images/"):]
        data["renderType"] = render
        for rel, (kind, symbols) in wanted.items():
            key = (rel, kind, tuple(sorted(symbols)))
            if rel in done and done[rel][0] == key:
                continue
            if rel in done:
                # another character asked for different symbols from the same atlas: build once with all of them
                symbols = symbols | set(done[rel][0][2])
                key = (rel, kind, tuple(sorted(symbols)))
            if kind == "animate":
                done[rel] = (key, build_animate(build, rel, ids_needed, symbol_anims=sorted(symbols)))
            elif kind == "packer":
                done[rel] = (key, build_packer(build, rel, ids_needed))
            else:
                done[rel] = (key, build_atlas(build, rel, ids_needed))
            ok &= done[rel][1]
        if char_id in CHARACTER_HIDE_LAYERS and animate:
            src_anim = find_in_build(build, main + "/Animation", ".json")
            HIDE_LAYER_PREFIXES["on"] = CHARACTER_HIDE_LAYERS[char_id]
            try:
                ok &= build_animate(build, main + "-" + char_id + "-only", ids_needed,
                                    symbol_anims=sorted(wanted[main][1]), anim_path=src_anim)
            finally:
                HIDE_LAYER_PREFIXES["on"] = ()
            data["assetPath"] = (main + "-" + char_id + "-only")[len("images/"):]
        write_module(os.path.join("Data", "CharacterData", char_id + ".luau"),
                     f"-- Generated by tools/build_assets.py from data/characters/{name}. Don't edit by hand.\n"
                     f"return {to_luau(data)}\n")
        for entry in CHARACTER_SCRIPT_SPRITES.get(char_id, []):
            ok &= build_script_sprite(build, entry, ids_needed, script_done, char_id)
        if char_id in SILHOUETTE_CHARACTERS and all(k == "sparrow" for k, _ in wanted.values()):
            ok &= build_silhouette(build, char_id, name, data, list(wanted), ids_needed)
        count += 1
    print(f"ok {count} characters")
    return ok


# Sonic.exe Rerun's ColorCharacter event ("White") fills a character with white; Roblox can only multiply
# a picture's colour, so these characters also get a white copy of their sheets (<id>-silhouette)
SILHOUETTE_CHARACTERS = {"BFrerunEXE", "basedscrimbo"}


def build_silhouette(build, char_id, name, data, rels, ids_needed):
    ok = True
    gen = os.path.join(PROJECT, ".gen", "silhouette")
    os.makedirs(gen, exist_ok=True)
    sdata = json.loads(json.dumps(data))
    for rel in rels:
        png = find_in_build(build, rel, ".png")
        xml = find_in_build(build, rel, ".xml")
        if not (png and xml):
            print(f"!! MISSING spritesheet {rel}.png / .xml (silhouette)")
            return False
        base = rel.replace("/", "_")
        src = Image.open(png).convert("RGBA")
        img = Image.new("RGBA", src.size, (255, 255, 255, 0))
        img.putalpha(src.split()[3])
        out = os.path.join(gen, base + ".png")
        old = Image.open(out).convert("RGBA").tobytes() if os.path.isfile(out) else None
        if old != img.tobytes():
            img.save(out)
        xml_out = os.path.join(gen, base + ".xml")
        if not os.path.isfile(xml_out) or open(xml_out, "rb").read() != open(xml, "rb").read():
            shutil.copyfile(xml, xml_out)
        ok &= build_atlas_from(out, xml_out, rel + "-silhouette", ids_needed)
    sdata["assetPath"] = sdata["assetPath"] + "-silhouette"
    for anim in sdata.get("animations", []):
        if anim.get("assetPath"):
            anim["assetPath"] = anim["assetPath"] + "-silhouette"
    write_module(os.path.join("Data", "CharacterData", char_id + "-silhouette.luau"),
                 f"-- Generated by tools/build_assets.py from data/characters/{name} (white copy). Don't edit by hand.\n"
                 f"return {to_luau(sdata)}\n")
    return ok


# ---------------------------------------------------------------- results screen

RESULTS_ATLASES = [
    "results", "ratingsPopin", "scorePopin", "soundSystem", "highscoreNew", "score-digital-numbers", "tallieNumber",
    "clearPercent/clearPercentNumberLeft", "clearPercent/clearPercentNumberRight", "clearPercent/clearPercentNumberSmall",
    "results-bf/resultsGOOD/resultGirlfriendGOOD",
]
RESULTS_IMAGES = [
    "diff_easy", "diff_normal", "diff_hard", "diff_erect", "diff_nightmare", "topBarBlack",
    "clearPercent/clearPercentText", "clearPercent/clearPercentTextSmall",
] + [f"rankText/rank{kind}{rank}" for kind in ("Scroll", "Text") for rank in ("PERFECT", "EXCELLENT", "GREAT", "GOOD", "LOSS")]
# the player scripts in scripts/players/results only load a texture atlas (and scale two flash symbols)
RESULTS_SCRIPT_ATLAS = {
    "BFShitResults": ("resultScreen/results-bf/resultsSHIT", None),
    "PicoGoodResults": ("resultScreen/results-pico/resultsGOOD", {"white small": (10, 500), "blacksmall": (15, 500)}),
    "PicoGreatResults": ("resultScreen/results-pico/resultsGREAT", {"white": (10, 500), "black": (15, 500)}),
    "PicoPerfectResults": ("resultScreen/results-pico/resultsPERFECT", None),
}


def build_results(build, ids_needed):
    """The results screen (ResultState): its sprites, the rank pictures, every playable character's
    results animations (data/players/*.json results) and the results music."""
    ok = True
    for rel in RESULTS_ATLASES:
        ok &= build_atlas(build, "images/resultScreen/" + rel, ids_needed)
    for rel in RESULTS_IMAGES:
        ok &= build_image(build, "images/resultScreen/" + rel, ids_needed)
    ok &= build_grid(build, "images/resultScreen/tardlingSpritesheet", 49, 61, ids_needed)

    done = set()
    music = set()
    for name, path in sorted(list_in_build(build, "data/players").items()):
        if not name.endswith(".json"):
            continue
        player_id = name[:-5]
        player = load_json(path)
        results = player.get("results") or {}
        # Boy's perfect scene (Boy and Girl in bed) is taken out on request: his perfect ranks use his
        # excellent animation, so those pictures are never built or uploaded. Other players keep theirs.
        if player_id == "bf" and results.get("excellent"):
            for k in ("perfect", "perfectGold"):
                if k in results:
                    results[k] = json.loads(json.dumps(results["excellent"]))
        for rank_key, anims in results.items():
            if rank_key == "music":
                music.update(anims.values())
                continue
            for a in anims or []:
                scales = None
                if a.get("scriptClass") in RESULTS_SCRIPT_ATLAS:
                    asset, scales = RESULTS_SCRIPT_ATLAS[a["scriptClass"]]
                    a["assetPath"] = asset
                elif a.get("scriptClass"):
                    print(f"!! results script {a['scriptClass']} isn't known; skipped")
                    continue
                if not a.get("assetPath"):
                    continue
                rel = character_asset(a["assetPath"])
                a["assetPath"] = rel[len("images/"):]
                if rel in done:
                    continue
                done.add(rel)
                if a.get("renderType") == "sparrow":
                    if not rel.endswith("resultGirlfriendGOOD"):
                        ok &= build_atlas(build, rel, ids_needed)
                else:
                    ok &= build_animate(build, rel, ids_needed, element_scales=scales)
        if player_id != "bf":
            # bf's player data is written with freeplay (it has extra fields); write the others here
            write_module(os.path.join("Data", "Players", player_id + ".luau"),
                         f"-- Generated by tools/build_assets.py from data/players/{name}. Don't edit by hand.\n"
                         f"return {to_luau(player)}\n")
        else:
            write_module(os.path.join("Data", "Players", "bfResults.luau"),
                         f"-- Generated by tools/build_assets.py from data/players/{name} (results with asset paths resolved).\n"
                         f"return {to_luau(results)}\n")
    for track in sorted(music):
        ok &= copy_audio(build, f"music/{track}/{track}", track, ids_needed)
        if find_in_build(build, f"music/{track}/{track}-intro", ".ogg"):
            ok &= copy_audio(build, f"music/{track}/{track}-intro", track + "-intro", ids_needed)
    print(f"ok results screen ({len(done)} character animations, {len(music)} tracks)")
    return ok


def write_music_meta(build, rel, name):
    """V-Slice music has <track>-metadata.json next to it with the tempo; keep it for the Conductor."""
    meta_path = find_in_build(build, rel + "-metadata", ".json")
    if not meta_path:
        return
    meta = load_json(meta_path)
    changes = meta.get("timeChanges") or []
    if not changes:
        return
    parts = []
    for c in changes:
        parts.append(f"{{ t = {c.get('t', 0)}, bpm = {c.get('bpm', 100)}, n = {c.get('n', 4)}, d = {c.get('d', 4)} }}")
    write_module(os.path.join("Data", "MusicMeta", name + ".luau"),
                 f"-- Generated by tools/build_assets.py from {os.path.basename(meta_path)}. Don't edit by hand.\n"
                 f"return {{ timeChanges = {{ {', '.join(parts)} }} }}\n")
    print(f"ok tempo for {name}: {changes[0].get('bpm')} bpm")


def copy_audio(build, rel, name, ids_needed):
    for ext in (".ogg", ".mp3", ".wav"):
        p = find_in_build(build, rel, ext)
        if p:
            os.makedirs(os.path.join(UPLOAD, "audio"), exist_ok=True)
            shutil.copyfile(p, os.path.join(UPLOAD, "audio", name + ext))
            ids_needed["Sounds"].append(name)
            print(f"ok sound {rel}{ext} -> upload/audio/{name}{ext}")
            write_music_meta(build, rel, name)
            return True
    print(f"!! MISSING sound {rel}.ogg")
    return False


# ---------------------------------------------------------------- AssetIds.luau

def read_existing_ids(path):
    ids = {"Images": {}, "Sounds": {}}
    if not os.path.isfile(path):
        return ids
    section = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            m = re.match(r"\s*(Images|Sounds)\s*=\s*{", line)
            if m:
                section = m.group(1)
                continue
            # bracketed keys can hold spaces ("characters_scrimbo pov_1")
            m = re.match(r'\s*\["([^"]+)"\]\s*=\s*"(rbxassetid://\d+)"', line) or re.match(
                r'\s*([\w./-]+)\s*=\s*"(rbxassetid://\d+)"', line)
            if m and section:
                key = clean(m.group(1))
                if ids[section].get(key, "rbxassetid://0") == "rbxassetid://0":
                    ids[section][key] = m.group(2)
    return ids


def clean_upload_names(ids_needed):
    """Every file in upload/ and every AssetIds key gets its clean name (names.py), so
    songs_bopeebo_Inst-erect.ogg becomes songs_bopeebo_Inst-harder.ogg and so on."""
    for section in ("Images", "Sounds"):
        ids_needed[section] = list(dict.fromkeys(clean(k) for k in ids_needed[section]))
    for folder in ("images", "audio"):
        d = os.path.join(UPLOAD, folder)
        if not os.path.isdir(d):
            continue
        for f in sorted(os.listdir(d)):
            new = clean(f)
            if new != f:
                os.replace(os.path.join(d, f), os.path.join(d, new))


def write_asset_ids(ids_needed):
    path = os.path.join(SRC_SHARED, "AssetIds.luau")
    existing = read_existing_ids(path)
    out = [
        "-- Roblox asset IDs for every uploaded file. The names match the files in the upload folder.",
        '-- Paste each ID after uploading, e.g.  ["mainmenu_storymode_1"] = "rbxassetid://1234567890",',
        '-- "rbxassetid://0" means "not uploaded yet" (the game shows a stand-in).',
        "return {",
    ]
    for section in ("Images", "Sounds"):
        out.append(f"\t{section} = {{")
        keys = list(dict.fromkeys(ids_needed[section] + sorted(existing[section].keys())))
        for k in keys:
            v = existing[section].get(k, "rbxassetid://0")
            note = "" if k in ids_needed[section] else "  -- not made by the last run"
            out.append(f'\t\t["{k}"] = "{v}",{note}')
        out.append("\t},")
    out.append("}")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(out) + "\n")
    missing = [k for s in ("Images", "Sounds") for k in ids_needed[s] if existing[s].get(k, "rbxassetid://0") == "rbxassetid://0"]
    return missing


# ---------------------------------------------------------------- chart import (Psych, Codename)

PSYCH_STAGES = {"stage": "mainStage", "spooky": "spookyMansion", "philly": "phillyTrain", "limo": "limoRide",
                "mall": "mallXmas", "mallEvil": "mallEvil", "school": "school", "schoolEvil": "schoolEvil",
                "tank": "tankmanBattlefield"}
DIFF_ORDER = ["easy", "normal", "hard", "erect", "nightmare"]


def chart_format(d):
    """Same test as ChartConverter.detect in the game: 'psych', 'codename', 'vslice' or None."""
    if not isinstance(d, dict):
        return None
    if d.get("codenameChart") is True or isinstance(d.get("strumLines"), list):
        return "codename"
    song = d["song"] if isinstance(d.get("song"), dict) else d
    if isinstance(song.get("notes"), (list, dict)) and ("bpm" in song or "player1" in song or "speed" in song):
        return "psych"
    if isinstance(d.get("notes"), (list, dict)) and ("version" in d or "scrollSpeed" in d):
        return "vslice"
    return None


def song_slug(name):
    return re.sub(r"[^a-z0-9-]+", "-", name.strip().lower()).strip("-") or "song"


def write_raw_chart(song_id, diff, data, source):
    text = json.dumps(data, separators=(",", ":"), ensure_ascii=False)
    level = 2
    while ("]" + "=" * level + "]") in text:
        level += 1
    eq = "=" * level
    write_module(os.path.join("Data", "Charts", song_id, "default", diff + ".luau"),
                 f"-- Generated by tools/build_assets.py --import-charts from {source}. Don't edit by hand.\n"
                 f"-- The {diff} chart, as the original file's JSON; ChartConverter reads it in the game.\n"
                 f"return [{eq}[{text}]{eq}]\n")


def find_song_audio(root, folder_names):
    """The folder holding Inst.ogg for a song: songs/<song>/ (Psych) or songs/<song>/song/ (Codename)."""
    wanted = {n.lower() for n in folder_names}
    for dirpath, dirnames, filenames in os.walk(root):
        if os.path.basename(dirpath).lower() in wanted or (
                os.path.basename(dirpath).lower() == "song"
                and os.path.basename(os.path.dirname(dirpath)).lower() in wanted):
            if any(os.path.splitext(f)[0].lower().startswith("inst") for f in filenames):
                return dirpath
    return None


def import_charts(src, ids_needed, song_audio=True):
    """Imports Psych Engine and Codename Engine songs from a mod folder:
      Psych:    data/<song>/<song>[-<difficulty>].json (+ events.json), songs/<song>/Inst.ogg, Voices*.ogg
      Codename: songs/<song>/charts/<difficulty>.json, songs/<song>/meta.json, songs/<song>/song/Inst.ogg
    Each chart is kept as it is (one module per difficulty, ChartConverter reads it in the game).
    Every imported song gets V-Slice-style metadata in Data/Songs, and they're all listed in a hidden
    level, Data/Levels/imported, so Freeplay shows them (story mode doesn't)."""
    if not os.path.isdir(src):
        print(f"!! --import-charts: can't find the folder {src}")
        return False
    songs = {}  # song_id -> {"name", "diffs": {diff: (data, path)}, "folders", "cne_meta", "events"}
    for dirpath, _dirs, files in os.walk(src):
        for f in sorted(files):
            if not f.lower().endswith(".json") or f.lower() in ("meta.json", "events.json"):
                continue
            path = os.path.join(dirpath, f)
            try:
                data = load_json(path)
            except (ValueError, UnicodeDecodeError):
                continue
            fmt = chart_format(data)
            if fmt not in ("psych", "codename"):
                continue
            base = os.path.splitext(f)[0]
            parent = os.path.basename(dirpath)
            if fmt == "codename":
                song_folder = os.path.dirname(dirpath) if parent.lower() == "charts" else dirpath
                folder_name = os.path.basename(song_folder)
                diff = base.lower()
            else:
                song_folder = dirpath
                folder_name = parent
                if base.lower() == folder_name.lower():
                    diff = "normal"
                elif base.lower().startswith(folder_name.lower() + "-"):
                    diff = base[len(folder_name) + 1:].lower()
                else:
                    diff = base.lower()
            song_id = song_slug(folder_name)
            entry = songs.setdefault(song_id, {"name": folder_name, "diffs": {}, "folders": {folder_name},
                                               "cne_meta": None, "events": None, "dir": song_folder})
            if fmt == "psych":
                notes = (data.get("song") if isinstance(data.get("song"), dict) else data).get("notes")
                if isinstance(notes, dict):
                    # the old layout with every difficulty in one file
                    for d in notes:
                        entry["diffs"][d.lower()] = (data, path, fmt)
                    continue
            entry["diffs"][diff] = (data, path, fmt)
            meta_path = os.path.join(song_folder, "meta.json")
            if fmt == "codename" and os.path.isfile(meta_path):
                try:
                    entry["cne_meta"] = load_json(meta_path)
                except ValueError:
                    pass
            ev_path = os.path.join(song_folder, "events.json")
            if fmt == "psych" and os.path.isfile(ev_path):
                try:
                    ev = load_json(ev_path)
                    ev_song = ev["song"] if isinstance(ev.get("song"), dict) else ev
                    entry["events"] = ev_song.get("events") or []
                except (ValueError, AttributeError):
                    pass

    if not songs:
        print(f"!! --import-charts: no Psych Engine or Codename Engine charts found in {src}")
        return False

    def imported_before(sid):
        p = os.path.join(SRC_SHARED, "Data", "Songs", clean(sid) + ".luau")
        if not os.path.isfile(p):
            return None
        with open(p, encoding="utf-8") as fh:
            return "--import-charts" in fh.readline()

    imported_ids = []
    for song_id, entry in sorted(songs.items()):
        if imported_before(song_id) is False:
            # a V-Slice song of the same name came from the build: keep both
            song_id = song_id + "-imported"
        old_charts = os.path.join(SRC_SHARED, "Data", "Charts", clean(song_id))
        if imported_before(song_id) and os.path.isdir(old_charts):
            shutil.rmtree(old_charts)  # this song's charts from an earlier import
        diffs = sorted(entry["diffs"], key=lambda d: (DIFF_ORDER.index(d) if d in DIFF_ORDER else 99, d))
        first_data, _, fmt = entry["diffs"][diffs[0]]
        bpm, name, chars, stage = 100.0, entry["name"], {"player": "bf", "opponent": "dad", "girlfriend": "gf"}, "mainStage"
        if fmt == "psych":
            song = first_data["song"] if isinstance(first_data.get("song"), dict) else first_data
            bpm = float(song.get("bpm") or 100)
            name = song.get("song") or name
            chars = {"player": song.get("player1") or "bf", "opponent": song.get("player2") or "dad",
                     "girlfriend": song.get("gfVersion") or song.get("player3") or "gf"}
            st = song.get("stage") or song.get("stageDefault") or "stage"
            stage = PSYCH_STAGES.get(st, st)
        else:
            cm = entry["cne_meta"] or {}
            bpm = float(first_data.get("bpm") or (first_data.get("meta") or {}).get("bpm") or cm.get("bpm") or 100)
            name = cm.get("displayName") or cm.get("name") or name
            for line in first_data.get("strumLines") or []:
                who = (line.get("characters") or [None])[0]
                key = {0: "opponent", 1: "player", 2: "girlfriend"}.get(line.get("type"))
                if who and key:
                    chars[key] = who
            st = first_data.get("stage") or "stage"
            stage = PSYCH_STAGES.get(st, st)

        for diff in diffs:
            data, path, fmt = entry["diffs"][diff]
            if fmt == "codename" and "bpm" not in data:
                # the tempo lives in meta.json; carry it in the chart so the game sees it
                data = dict(data)
                data["bpm"] = bpm
            if fmt == "psych" and entry["events"]:
                data = json.loads(json.dumps(data))
                song = data["song"] if isinstance(data.get("song"), dict) else data
                song["events"] = (song.get("events") or []) + entry["events"]
            write_raw_chart(song_id, diff, data, os.path.relpath(path, src).replace("\\", "/"))

        meta = {"version": "2.2.0", "songName": name,
                "timeChanges": [{"t": 0, "bpm": bpm}],
                "playData": {"difficulties": diffs, "characters": chars, "stage": stage,
                             "songVariations": [], "noteStyle": "funkin"},
                "importedFrom": fmt}
        write_module(os.path.join("Data", "Songs", song_id + ".luau"),
                     f"-- Generated by tools/build_assets.py --import-charts from {entry['name']}. Don't edit by hand.\n"
                     f"-- Metadata made from the {fmt} chart, shaped like a V-Slice metadata file.\n"
                     f"return {to_luau({'default': meta})}\n")
        imported_ids.append(song_id)

        if song_audio:
            audio_dir = find_song_audio(src, entry["folders"] | {song_id})
            if audio_dir:
                for f in sorted(os.listdir(audio_dir)):
                    base, ext = os.path.splitext(f)
                    if ext.lower() not in (".ogg", ".mp3", ".wav"):
                        continue
                    low = base.lower()
                    if low.startswith("inst"):
                        key = f"songs_{song_id}_Inst"
                    elif low in ("voices-player", "voices-bf"):
                        key = f"songs_{song_id}_Voices-{chars['player']}"
                    elif low in ("voices-opponent", "voices-dad"):
                        key = f"songs_{song_id}_Voices-{chars['opponent']}"
                    elif low.startswith("voices"):
                        key = f"songs_{song_id}_{base}"
                    else:
                        continue
                    os.makedirs(os.path.join(UPLOAD, "audio"), exist_ok=True)
                    shutil.copyfile(os.path.join(audio_dir, f), os.path.join(UPLOAD, "audio", key + ext))
                    ids_needed["Sounds"].append(key)
            else:
                print(f"   note: no Inst audio found for imported song {song_id}")
        print(f"ok imported {fmt} song {song_id} ({', '.join(diffs)})")

    level = {"version": "1.0.0", "name": "IMPORTED SONGS", "visible": False, "songs": imported_ids,
             "background": "#F9CF51", "props": []}
    write_module(os.path.join("Data", "Levels", "imported.luau"),
                 "-- Generated by tools/build_assets.py --import-charts. Don't edit by hand.\n"
                 "-- A hidden level: Freeplay lists these songs, story mode doesn't show it.\n"
                 f"return {to_luau(level)}\n")
    print(f"ok {len(imported_ids)} imported song(s) in the hidden level 'imported'")
    return True


# ---------------------------------------------------------------- sticker transitions

# Sticker packs a script changes (scripts/stickerpacks/*.hxc): the last sticker can be a secret one.
STICKER_PACK_SECRETS = {
    "dpz_kapi-default": ("dpz/kapi/stickerpack/picodrewthisbtw", 0.05),
    "dpz_kapi-angry-default": ("dpz/kapi/stickerpack/picodrewthisbtw", 0.05),
}


def build_stickers(build, ids_needed):
    """StickerSubState: every sticker pack (data/stickerpacks/*.json, base and mods), its pictures,
    and the sticker sounds (shared/sounds/stickersounds/<set>/*)."""
    ok = True
    packs = {}
    roots = [os.path.join(build, "assets", "data", "stickerpacks")]
    mods = os.path.join(build, "mods")
    if os.path.isdir(mods):
        roots += [os.path.join(mods, m, "data", "stickerpacks") for m in sorted(os.listdir(mods))]
    for root in roots:
        if not os.path.isdir(root):
            continue
        for fn in sorted(os.listdir(root)):
            if fn.endswith(".json"):
                with open(os.path.join(root, fn), encoding="utf-8") as f:
                    packs[fn[:-5]] = json.load(f)
    pictures = set()
    for pack_id, data in packs.items():
        stickers = [str(x) for x in data.get("stickers") or []]
        pictures.update(stickers)
        secret = STICKER_PACK_SECRETS.get(pack_id)
        lines = [
            f"-- Generated by tools/build_assets.py from data/stickerpacks/{pack_id}.json. Don't edit by hand.",
            "return {",
            f"\tname = {lua_str(data.get('name', pack_id))},",
            f"\tartist = {lua_str(data.get('artist', ''))},",
            "\tstickers = {",
        ]
        lines += [f"\t\t{lua_str(clean(x))}," for x in stickers]
        lines.append("\t},")
        if secret:
            pictures.add(secret[0])
            lines.append(f"\tlastSecret = {lua_str(clean(secret[0]))},")
            lines.append(f"\tlastSecretChance = {secret[1]},")
        lines.append("}")
        write_module(os.path.join("Data", "StickerPacks", clean(pack_id) + ".luau"), "\n".join(lines) + "\n")
    for path in sorted(pictures):
        ok &= build_image(build, "images/" + path, ids_needed)
    # the sounds: every set folder under shared/sounds/stickersounds
    sets = {}
    for base in (os.path.join(build, "assets", "shared", "sounds", "stickersounds"),):
        if not os.path.isdir(base):
            continue
        for set_name in sorted(os.listdir(base)):
            d = os.path.join(base, set_name)
            if not os.path.isdir(d):
                continue
            names = []
            for fn in sorted(os.listdir(d)):
                stem, ext = os.path.splitext(fn)
                if ext.lower() not in (".ogg", ".mp3", ".wav"):
                    continue
                name = key_for(f"sounds/stickersounds/{set_name}/{stem}")
                os.makedirs(os.path.join(UPLOAD, "audio"), exist_ok=True)
                shutil.copyfile(os.path.join(d, fn), os.path.join(UPLOAD, "audio", name + ext))
                ids_needed["Sounds"].append(name)
                names.append(name)
            sets[set_name] = names
    lines = ["-- Generated by tools/build_assets.py from shared/sounds/stickersounds. Don't edit by hand.",
             "-- Each set's sounds; a sticker transition picks one set and plays a random sound from it.",
             "return {"]
    for set_name, names in sets.items():
        lines.append(f"\t[{lua_str(set_name)}] = {{ {', '.join(lua_str(n) for n in names)} }},")
    lines.append("}")
    write_module(os.path.join("Data", "StickerSounds.luau"), "\n".join(lines) + "\n")
    print(f"ok {len(packs)} sticker pack(s), {len(pictures)} sticker picture(s), "
          f"{sum(len(v) for v in sets.values())} sticker sound(s)")
    return ok


OVERRIDES = os.path.join(HERE, "overrides")


def apply_overrides():
    """Copies tools/overrides/images and tools/overrides/audio over the built files of the same name.
    They hold the user's own edited (censored) pictures and the already-uploaded song mixes, so a
    rebuild never undoes those edits or makes the uploader send identical files again."""
    n = 0
    for kind in ("images", "audio", "cutscenes_hq"):
        src = os.path.join(OVERRIDES, kind)
        if not os.path.isdir(src):
            continue
        for name in sorted(os.listdir(src)):
            dst = os.path.join(UPLOAD, kind, name)
            if not os.path.exists(dst):
                print(f"   note: override {kind}/{name} has no built file of that name (kept out)")
                continue
            shutil.copyfile(os.path.join(src, name), dst)
            n += 1
    if n:
        print(f"ok {n} edited file(s) from tools/overrides kept in place of the rebuilt ones")

# Freeplay's backdrop is drawn with AngleMask (endPosition 90): everything left of the line from the
# picture's top-left corner to 90 px along its bottom edge is cut away. Roblox has no such shader,
# so the built picture carries the cut itself (4x supersampled edge).
ANGLE_MASK_KEYS = ["freeplay_freeplayBGweek1-boy_1", "freeplay_freeplayBGweek1-pico_1"]
ANGLE_MASK_END_X = 90


def apply_angle_masks():
    from PIL import Image

    for key in ANGLE_MASK_KEYS:
        path = os.path.join(UPLOAD, "images", key + ".png")
        if not os.path.exists(path):
            continue
        if os.path.abspath(path) not in _SNAPSHOT["written"]:
            continue  # not made again this run (unchanged since the last), so it's already cut
        im = Image.open(path).convert("RGBA")
        w, h = im.size
        ss = 4
        mask = Image.new("L", (w * ss, h * ss), 0)
        from PIL import ImageDraw

        ImageDraw.Draw(mask).polygon(
            [(0, 0), (w * ss, 0), (w * ss, h * ss), (ANGLE_MASK_END_X * ss, h * ss)], fill=255
        )
        mask = mask.resize((w, h), Image.LANCZOS)
        r, g, b, a = im.split()
        from PIL import ImageChops

        im.putalpha(ImageChops.multiply(a, mask))
        keep_old_upload(path)
        im.save(path)
    print(f"ok angle mask cut into {len(ANGLE_MASK_KEYS)} freeplay backdrop(s)")


_SNAPSHOT = {"dir": None, "kept": set(), "written": set()}


def snapshot_upload_images():
    """Starts keeping the pictures in upload/images aside (see restore_unchanged_images). A picture
    is only copied aside right before something writes over it (keep_old_upload), so the pictures
    a run leaves alone cost nothing."""
    import tempfile

    if not os.path.isdir(os.path.join(UPLOAD, "images")):
        return None
    _SNAPSHOT["dir"] = tempfile.mkdtemp(prefix="funkin_upload_")
    _SNAPSHOT["kept"] = set()
    return _SNAPSHOT["dir"]


def keep_old_upload(path):
    """Copies a picture in upload/images aside before it's written over (once per run)."""
    tmp = _SNAPSHOT["dir"]
    if not tmp:
        return
    path = os.path.abspath(path)
    if os.path.dirname(path) != os.path.abspath(os.path.join(UPLOAD, "images")) or not path.endswith(".png"):
        return
    # kept under the clean name, the one the file has after the run (and had after the last one)
    name = clean(os.path.basename(path))
    if name in _SNAPSHOT["kept"]:
        return
    old = path if os.path.isfile(path) else os.path.join(os.path.dirname(path), name)
    if not os.path.isfile(old):
        return
    _SNAPSHOT["kept"].add(name)
    shutil.copyfile(old, os.path.join(tmp, name))


def restore_unchanged_images(tmp):
    """After a rebuild, a picture whose pixels didn't change gets its old file back, byte for byte.
    Renames (dipshit -> dummy), masks and overrides rewrite files; without this the uploader would
    send pictures it already sent."""
    if not tmp:
        return
    n = 0
    for name in os.listdir(tmp):
        old_path = os.path.join(tmp, name)
        new_path = os.path.join(UPLOAD, "images", name)
        if not os.path.isfile(new_path):
            continue
        with open(old_path, "rb") as a, open(new_path, "rb") as b:
            if a.read() == b.read():
                continue
        try:
            old = Image.open(old_path)
            new = Image.open(new_path)
            same = old.size == new.size and old.convert("RGBA").tobytes() == new.convert("RGBA").tobytes()
        except Exception:
            same = False
        if same:
            shutil.copyfile(old_path, new_path)
            n += 1
    shutil.rmtree(tmp, ignore_errors=True)
    if n:
        print(f"ok {n} rebuilt picture(s) were the same as before; kept the old files so they don't upload again")


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    build = sys.argv[1]
    if not os.path.isdir(build):
        sys.exit(f"Can't find the folder {build}")
    with open(os.path.join(HERE, "menu_manifest.json"), encoding="utf-8") as f:
        manifest = json.load(f)

    ids_needed = {"Images": [], "Sounds": []}
    ok = True
    mods_dir = os.path.join(build, "mods")
    if os.path.isdir(mods_dir):
        MERGE_ROOTS[:] = [os.path.join(mods_dir, m, "_merge") for m in sorted(os.listdir(mods_dir))
                          if os.path.isdir(os.path.join(mods_dir, m, "_merge"))]
    from build_cache import install, step, finish
    install(globals(), PROJECT, full="--full" in sys.argv[2:])
    kept = snapshot_upload_images()
    for rel in manifest.get("atlases", []):
        ok &= step(build_atlas, build, rel, ids_needed)
    for rel in manifest.get("images", []):
        ok &= step(build_image, build, rel, ids_needed)
    for rel, size in manifest.get("grids", {}).items():
        ok &= step(build_grid, build, rel, size[0], size[1], ids_needed)
    for rel in manifest.get("animate", []):
        ok &= step(build_animate, build, rel, ids_needed)
    for name, rel in manifest.get("sounds", {}).items():
        ok &= step(copy_audio, build, rel, name, ids_needed)
    for rel in manifest.get("texts", []):
        ok &= step(build_text, build, rel, ids_needed)
    if manifest.get("story"):
        ok &= step(build_story, build, ids_needed)
    if manifest.get("freeplay"):
        ok &= step(build_freeplay, build, ids_needed)
    if manifest.get("options"):
        ok &= step(build_options, build, ids_needed)
    if manifest.get("charselect", True):
        ok &= step(build_charselect, build, ids_needed)
    if manifest.get("credits", True):
        ok &= step(build_credits, build, ids_needed)
    if manifest.get("gameplay"):
        ok &= step(build_gameplay, build, ids_needed, song_audio="--no-song-audio" not in sys.argv[2:])
    if manifest.get("characters"):
        ok &= step(build_characters, build, ids_needed)
    if manifest.get("results"):
        ok &= step(build_results, build, ids_needed)
    if manifest.get("stickers", True):
        ok &= step(build_stickers, build, ids_needed)
    if manifest.get("fonts", True):
        from build_fonts import build_fonts
        ok &= step(build_fonts, build, ids_needed)
    args = sys.argv[2:]
    if "--import-charts" in args:
        i = args.index("--import-charts")
        if i + 1 < len(args):
            ok &= step(import_charts, args[i + 1], ids_needed, song_audio="--no-song-audio" not in args)
        else:
            print("!! --import-charts needs a folder after it")
            ok = False

    # VS Sonic.exe Rerun's videos, as runs of pictures (tools/build_cutscenes.py keeps its own record)
    if "--no-cutscenes" not in sys.argv[2:]:
        from build_cutscenes import build_cutscenes
        ok &= build_cutscenes(build, ids_needed, write_module)

    # sounds too long for Roblox (7 minutes) are cut into parts the game plays back to back
    from split_long_sounds import split_long_sounds
    ok &= step(split_long_sounds, PROJECT, ids_needed, clean, write_module)

    clean_upload_names(ids_needed)
    apply_overrides()
    apply_angle_masks()
    restore_unchanged_images(kept)
    missing = write_asset_ids(ids_needed)
    ok &= finish()
    print()
    print(f"Files to upload are in {UPLOAD}")
    if missing:
        print(f"{len(missing)} file(s) still need an asset ID in src/shared/AssetIds.luau:")
        for k in missing:
            print("   ", k)
    if not ok:
        print("\nSome files were missing (marked !! above). Fix those before uploading: the game would show stand-ins.")

    # pictures still waiting to be censored never stay in the upload folder (pending_censor.txt)
    from pending_censor import remove_from as remove_pending
    gone = remove_pending(os.path.join(os.path.dirname(HERE), "upload"))
    if gone:
        print(f"\nTook {len(gone)} picture(s) waiting to be censored out of the upload folder "
              "(see tools/pending_censor.txt); they show blank in the game until censored.")

    # every picture the game asks for must have its data, its file and its AssetIds line
    from check_assets import main as check_assets
    print()
    ok &= check_assets()

    # Two files whose names differ only by capital letters can't both exist on Windows.
    from check_case import report as check_case_report
    print()
    if not check_case_report(os.path.dirname(HERE)):
        sys.exit(1)
    if not ok:
        sys.exit(1)


if __name__ == "__main__":
    main()
