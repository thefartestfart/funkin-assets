"""The Arby's mod's own arrows (01LordX/images/noteSkins/NOTE_assets) and splashes
(images/noteSplashes/noteSplashes), baked for the port.

Psych Engine colours both with its RGB shader at run time: every pixel becomes
min(r * R + g * G + b * B, 1) with the lane's three colours (ClientPrefs.arrowRGB). Roblox has
no shaders, so each lane's frames are coloured here once. The receptors' "static" frames are
drawn without the shader (StrumNote turns it off for "static"), so they stay as drawn.

Writes, under <mod>/images/arbys/notes/:
  notes.png/.xml   noteLeft..noteRight, staticLeft0.., pressLeft0.., confirmLeft0..
  hold.png         8 columns, 50 x 64 each: piece then end for purple, blue, green, red
  splash.png/.xml  "splash <lane> <1|2>" frames; the second set's frameX/frameY take in the
                   difference between its offsets (-14, -16) and the first set's (-26, -20),
                   since the port gives a style one splash offset
and <mod>/data/notestyles/arbys.json.

usage: arbys_notes.py <psych mods folder> <out mod folder>
"""
import json
import os
import re
import sys
import xml.etree.ElementTree as ET

from PIL import Image

PALETTES = [  # Psych 1.0 ClientPrefs.arrowRGB defaults
    ((0xC2, 0x4B, 0x99), (0xFF, 0xFF, 0xFF), (0x3C, 0x1F, 0x56)),
    ((0x00, 0xFF, 0xFF), (0xFF, 0xFF, 0xFF), (0x15, 0x42, 0xB7)),
    ((0x12, 0xFA, 0x05), (0xFF, 0xFF, 0xFF), (0x0A, 0x44, 0x47)),
    ((0xF9, 0x39, 0x3F), (0xFF, 0xFF, 0xFF), (0x65, 0x10, 0x38)),
]
DIRS = ["Left", "Down", "Up", "Right"]
COLS = ["purple", "blue", "green", "red"]


def shade(im, lane):
    """Psych's RGBPalette shader on a picture (straight alpha)."""
    R, G, B = PALETTES[lane]
    r, g, b, a = im.convert("RGBA").split()
    out = []
    for c in range(3):
        lut_r = [x * R[c] / 255 for x in range(256)]
        lut_g = [x * G[c] / 255 for x in range(256)]
        lut_b = [x * B[c] / 255 for x in range(256)]
        rd, gd, bd = r.getdata(), g.getdata(), b.getdata()
        ch = Image.new("L", im.size)
        ch.putdata([min(255, int(round(lut_r[x] + lut_g[y] + lut_b[z]))) for x, y, z in zip(rd, gd, bd)])
        out.append(ch)
    return Image.merge("RGBA", out + [a])


def read_sparrow(xml_path):
    root = ET.parse(xml_path).getroot()
    frames = []
    for st in root.iter("SubTexture"):
        f = {k: st.get(k) for k in ("name", "x", "y", "width", "height", "frameX", "frameY", "frameWidth", "frameHeight")}
        for k in ("x", "y", "width", "height", "frameX", "frameY", "frameWidth", "frameHeight"):
            f[k] = int(float(f[k])) if f[k] is not None else None
        frames.append(f)
    return frames


def crop(sheet, f):
    return sheet.crop((f["x"], f["y"], f["x"] + f["width"], f["y"] + f["height"]))


class Packer:
    """Shelf packing into one sheet, at most 2048 wide."""

    def __init__(self):
        self.items = []  # (name, image, frameX, frameY, frameW, frameH)

    def add(self, name, img, f, dx=0, dy=0):
        self.items.append((name, img, (f["frameX"] or 0) + dx, (f["frameY"] or 0) + dy,
                           f["frameWidth"] or img.width, f["frameHeight"] or img.height))

    def save(self, png, xml, image_name):
        W = 2048
        x = y = row = 0
        places = []
        cache = {}
        for item in self.items:
            img = item[1]
            key = (id(img),)
            if key in cache:
                places.append(cache[key])
                continue
            if x + img.width + 2 > W:
                x, y, row = 0, y + row + 2, 0
            p = (x, y)
            cache[key] = p
            places.append(p)
            x += img.width + 2
            row = max(row, img.height)
        H = y + row
        sheet = Image.new("RGBA", (W, H))
        lines = [f'<?xml version="1.0" encoding="utf-8"?>\n<TextureAtlas imagePath="{image_name}">']
        for (name, img, fx, fy, fw, fh), (px, py) in zip(self.items, places):
            sheet.paste(img, (px, py))
            lines.append(f'\t<SubTexture name="{name}" x="{px}" y="{py}" width="{img.width}" height="{img.height}" '
                         f'frameX="{fx}" frameY="{fy}" frameWidth="{fw}" frameHeight="{fh}"/>')
        lines.append("</TextureAtlas>\n")
        sheet.save(png)
        open(xml, "w").write("\n".join(lines))


def main(src, out):
    skin = os.path.join(src, "01LordX/images/noteSkins/NOTE_assets")
    sheet = Image.open(skin + ".png").convert("RGBA")
    frames = read_sparrow(skin + ".xml")
    by_prefix = {}
    for f in frames:
        m = re.match(r"^(.*?)(\d{4})$", f["name"])
        by_prefix.setdefault(m.group(1), []).append(f)

    dest = os.path.join(out, "images/arbys/notes")
    os.makedirs(dest, exist_ok=True)
    pk = Packer()
    for lane, d in enumerate(DIRS):
        low = d.lower()
        (f,) = by_prefix[COLS[lane]]
        pk.add(f"note{d}0000", shade(crop(sheet, f), lane), f)
        (f,) = by_prefix["arrow" + d.upper()]
        pk.add(f"static{d}0000", crop(sheet, f), f)
        for kind in ("press", "confirm"):
            done = {}
            for i, f in enumerate(by_prefix[f"{low} {kind}"]):
                k = (f["x"], f["y"], f["width"], f["height"])
                if k not in done:
                    done[k] = shade(crop(sheet, f), lane)
                pk.add(f"{kind}{d}0{i:04d}", done[k], f)
    pk.save(os.path.join(dest, "notes.png"), os.path.join(dest, "notes.xml"), "notes.png")

    # holds: Psych stretches the piece down the hold and puts the end under it
    piece = by_prefix[COLS[0] + " hold piece"][0]
    end = by_prefix[COLS[0] + " hold end"][0]
    cw, ch = max(piece["width"], end["width"]), end["height"]
    grid = Image.new("RGBA", (cw * 8, ch))
    for lane in range(4):
        p = shade(crop(sheet, by_prefix[COLS[lane] + " hold piece"][0]), lane).resize((cw, ch), Image.BILINEAR)
        e = shade(crop(sheet, by_prefix[COLS[lane] + " hold end"][0]), lane)
        grid.paste(p, (lane * 2 * cw, 0))
        grid.paste(e, ((lane * 2 + 1) * cw, 0))
    grid.save(os.path.join(dest, "hold.png"))

    # splashes
    sp = os.path.join(src, "images/noteSplashes/noteSplashes")
    ssheet = Image.open(sp + ".png").convert("RGBA")
    sframes = read_sparrow(sp + ".xml")
    conf = json.load(open(sp + ".json"))
    offs = {a["prefix"]: a["offsets"] for a in conf["animations"].values()}
    base = offs["vanilla splash purple 1"]
    pk = Packer()
    for f in sframes:
        m = re.match(r"^vanilla splash (\w+) (\d)(\d{4})$", f["name"])
        col, var, num = m.group(1), m.group(2), m.group(3)
        lane = COLS.index(col)
        o = offs[f"vanilla splash {col} {var}"]
        pk.add(f"splash {col} {var}{num}", shade(crop(ssheet, f), lane), f, o[0] - base[0], o[1] - base[1])
    pk.save(os.path.join(dest, "splash.png"), os.path.join(dest, "splash.xml"), "splash.png")

    style = {
        "version": "1.1.0",
        "name": "Arby's",
        "author": "Arby's mod",
        "fallback": "funkin",
        "assets": {
            "note": {"assetPath": "arbys/notes/notes", "scale": 0.7,
                     "data": {dr.lower(): {"prefix": "note" + dr} for dr in DIRS}},
            # Psych lines a note's corner up with its receptor's (both boxes 154 x 157 here); the port
            # centres notes and trails on its lane, so the receptors move onto it (24.2 right, 28.6 down)
            "noteStrumline": {"assetPath": "arbys/notes/notes", "scale": 0.7, "offsets": [24.2, 28.6],
                              "data": {k: v for dr in DIRS for k, v in (
                                  (dr.lower() + "Static", {"prefix": "static" + dr}),
                                  (dr.lower() + "Press", {"prefix": "press" + dr}),
                                  (dr.lower() + "Confirm", {"prefix": "confirm" + dr}),
                                  (dr.lower() + "ConfirmHold", {"prefix": "confirm" + dr}))}},
            # Psych's holds: 60% see-through, the end as tall as its picture
            "holdNote": {"assetPath": "arbys/notes/hold", "scale": 0.7, "alpha": 0.6,
                         "endOffset": 1, "bottomClip": 1, "data": {}},
            # Psych's splash: at the receptor - 106.4 (x) / - 112 (y), offset by 10 + the
            # animation's offsets, 60% see-through, 22 to 26 frames a second. The port puts a
            # splash at its lane + (-0.275 * 104) + offsets, less 0.3 of its size (274 x 311):
            # these offsets land it on Psych's spot
            "noteSplash": {"assetPath": "arbys/notes/splash", "scale": 1, "alpha": 0.6,
                           "offsets": [16.0, -8.7],
                           "data": {"enabled": True, "framerateDefault": 24, "framerateVariance": 2,
                                    **{dr.lower() + "Splashes": [{"prefix": f"splash {COLS[i]} 1"},
                                                                 {"prefix": f"splash {COLS[i]} 2"}]
                                       for i, dr in enumerate(DIRS)}}},
            # Psych has no hold covers
            "holdNoteCover": {"data": {"enabled": False}},
            # Psych's rating (0.7) and combo numbers (0.5)
            **{"judgement" + r.capitalize(): {"assetPath": f"default:ui/popup/funkin/{r}", "scale": 0.7}
               for r in ("sick", "good", "bad", "shit")},
            **{f"comboNumber{i}": {"assetPath": f"default:ui/popup/funkin/num{i}", "scale": 0.5} for i in range(10)},
        },
    }
    os.makedirs(os.path.join(out, "data/notestyles"), exist_ok=True)
    json.dump(style, open(os.path.join(out, "data/notestyles/arbys.json"), "w"), indent=2)
    print("baked notes, holds and splashes")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
