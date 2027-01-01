"""Vs Sonic.exe Unofficial's own HUD pictures, repacked for the port.

The mod's engine draws, on every song: its arrows (assets/shared/images/noteSkins/NOTE_assets, already
coloured, so drawn as they are), its rating and combo pictures (sick/good/bad/shit, num0-9), its
READY / SET / GO! and, around the health bar, a frame per song (contents/<folder>/images/hud/hud_<name>).

Writes, under <out mod>/images/unoff/:
  notes/notes.png/.xml   noteLeft.., staticLeft0.., pressLeft0.., confirmLeft0..
  notes/hold.png         8 columns: piece then end for purple, blue, green, red
  hud/<rating>.png, hud/num<0-9>.png, countdown/<ready|set|go>.png
  hud/frame_<name>.png   the frame, made the health bar's size: its slot (1850 wide in every frame,
                         centred across) is scaled to the bar's 601
and <out mod>/data/notestyles/unoffexe.json, and prints each frame's size and slot centre (y, at that scale) as
a Lua table for Unofficial.luau.

usage: unoff_ui.py <game folder> <out mod folder>
"""
import json
import os
import re
import statistics
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from arbys_notes import Packer, read_sparrow, crop  # noqa: E402
from sph_notes import by_prefix_of, hold_grid, DIRS, COLS  # noqa: E402

# the frames of the songs ported so far (a frame is made only once its song is in, so nothing is
# uploaded before it's needed); add a batch's frames with its songs
FRAMES = {"too_slow", "lookalike", "lord_x", "faker", "hedge", "manual_blast", "hollow"}
BAR_W = 601
SLOT_W = 1850
FRAME_SCALE = BAR_W / SLOT_W


def slot_centre(im):
    """the middle of the frame's see-through slot, top to bottom (the median over many columns)"""
    w, h = im.size
    a = im.getchannel("A").load()
    cs = []
    for i in range(40):
        x = int(w * (0.15 + 0.7 * i / 39))
        y = 0
        while y < h:
            if a[x, y] < 60:
                s = y
                while y < h and a[x, y] < 60:
                    y += 1
                if 25 <= y - s <= 70 and s > 0 and y < h:
                    cs.append((s + y) / 2)
            else:
                y += 1
    return statistics.median(cs) if cs else h / 2


def main(game, out):
    shared = os.path.join(game, "assets", "shared", "images")
    dest = os.path.join(out, "images", "unoff")
    for sub in ("notes", "hud", "countdown"):
        os.makedirs(os.path.join(dest, sub), exist_ok=True)

    skin = os.path.join(shared, "noteSkins", "NOTE_assets")
    sheet = Image.open(skin + ".webp").convert("RGBA")
    bp = by_prefix_of(read_sparrow(skin + ".xml"))
    pk = Packer()
    for lane, d in enumerate(DIRS):
        low = d.lower()
        (f,) = bp[COLS[lane]]
        pk.add(f"note{d}0000", crop(sheet, f), f)
        (f,) = bp["arrow" + d.upper()]
        pk.add(f"static{d}0000", crop(sheet, f), f)
        for kind in ("press", "confirm"):
            # (the up arrow's press frames are named "up press copia")
            for i, f in enumerate(bp.get(f"{low} {kind}") or bp[f"{low} {kind} copia"]):
                pk.add(f"{kind}{d}0{i:04d}", crop(sheet, f), f)
    pk.save(os.path.join(dest, "notes", "notes.png"), os.path.join(dest, "notes", "notes.xml"), "notes.png")
    hold_grid(sheet, bp, os.path.join(dest, "notes", "hold.png"))

    for n in ("sick", "good", "bad", "shit", "ready", "set", "go") + tuple(f"num{i}" for i in range(10)):
        sub = "countdown" if n in ("ready", "set", "go") else "hud"
        # the mod's "shit" picture spells the word out; Unofficial songs never show a meh (it counts as
        # a bad), so the slot gets the bad picture instead (user: no swear words on screen)
        src = "bad" if n == "shit" else n
        Image.open(os.path.join(shared, src + ".webp")).convert("RGBA").save(os.path.join(dest, sub, n + ".png"))

    # Psych lines a note's corner up with its receptor's; the port centres notes on their lane
    # (lane + 50 across, landing 28.6 below the line), so the receptors go there (as sph_notes.py does)
    (sf,) = bp["arrowLEFT"]
    (nf,) = bp["purple"]
    ws, hs = sf["frameWidth"] or sf["width"], sf["frameHeight"] or sf["height"]
    hn = nf["frameHeight"] or nf["height"]
    strum_off = [round(78.6 - ws * 0.7 / 2, 2), round(28.6 + (hn - hs) * 0.7 / 2, 2)]
    style = {
        "version": "1.1.0", "name": "Vs Sonic.exe Unofficial", "author": "Vs Sonic.exe Unofficial",
        "fallback": "funkin",
        "assets": {
            "note": {"assetPath": "unoff/notes/notes", "scale": 0.7,
                     "data": {dr.lower(): {"prefix": "note" + dr} for dr in DIRS}},
            # Psych: holds 60% see-through
            "holdNote": {"assetPath": "unoff/notes/hold", "scale": 0.7, "alpha": 0.6, "endOffset": 1,
                         "bottomClip": 1, "data": {}},
            "noteStrumline": {"assetPath": "unoff/notes/notes", "scale": 0.7, "offsets": strum_off,
                              "data": {k: v for dr in DIRS for k, v in (
                                  (dr.lower() + "Static", {"prefix": "static" + dr}),
                                  (dr.lower() + "Press", {"prefix": "press" + dr}),
                                  (dr.lower() + "Confirm", {"prefix": "confirm" + dr}),
                                  (dr.lower() + "ConfirmHold", {"prefix": "confirm" + dr}))}},
            "holdNoteCover": {"data": {"enabled": False}},
            # Psych's ratings at 0.7, its numbers at 0.5
            **{"judgement" + r.capitalize(): {"assetPath": f"unoff/hud/{r}", "scale": 0.7}
               for r in ("sick", "good", "bad", "shit")},
            **{f"comboNumber{i}": {"assetPath": f"unoff/hud/num{i}", "scale": 0.5} for i in range(10)},
            "countdownTwo": {"assetPath": "unoff/countdown/ready", "scale": 1},
            "countdownOne": {"assetPath": "unoff/countdown/set", "scale": 1},
            "countdownGo": {"assetPath": "unoff/countdown/go", "scale": 1},
        },
    }
    os.makedirs(os.path.join(out, "data", "notestyles"), exist_ok=True)
    json.dump(style, open(os.path.join(out, "data", "notestyles", "unoffexe.json"), "w"), indent=2)

    slots = {}
    contents = os.path.join(game, "contents")
    for folder in sorted(os.listdir(contents)):
        hud = os.path.join(contents, folder, "images", "hud")
        if not os.path.isdir(hud):
            continue
        for f in sorted(os.listdir(hud)):
            m = re.match(r"^hud_(.+)\.webp$", f)
            if not m:
                continue
            im = Image.open(os.path.join(hud, f)).convert("RGBA")
            if im.width < 1000:  # (b4cksl4sh's and fight-or-flight's are pieces of their own HUDs)
                continue
            name = re.sub(r"[^a-z0-9]", "_", m.group(1).lower())
            if name not in FRAMES:
                continue
            cy = slot_centre(im)
            small = im.resize((round(im.width * FRAME_SCALE), round(im.height * FRAME_SCALE)), Image.LANCZOS)
            small.save(os.path.join(dest, "hud", f"frame_{name}.png"))
            slots[name] = (small.width, small.height, round(cy * FRAME_SCALE, 2))
    print("-- frame slot centres (y, in the frame as saved)")
    print("local FRAME_SLOT_Y = {")
    for k, v in slots.items():
        print(f'\t["{k}"] = {{ w = {v[0]}, h = {v[1]}, slot = {v[2]} }},')
    print("}")
    print("strum offsets", strum_off)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
