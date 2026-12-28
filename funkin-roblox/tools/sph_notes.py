"""Sonic Party Hard's arrows (extra/Mod/images/note_ddr), its podoboo notes (podoboo) and Psych 0.7's
splashes (flash/shared/images/noteSplashes/noteSplashes), repacked for the port.

The chart turns Psych's colour shader off (disableNoteRGB), so every frame is drawn as it is in the
sheets, the splashes too (their red and green are the raw colours, as the game shows them).

Writes, under <mod>/images/sph/notes/:
  notes.png/.xml      noteLeft.., staticLeft0.., pressLeft0.., confirmLeft0..
  hold.png            8 columns: piece then end for purple, blue, green, red
  podoboo.png/.xml    noteLeft..noteRight; podobooHold.png
  splash.png/.xml     "splash <colour> <1|2>"; the second set's frameX/frameY take in the difference
                      between its offsets and the first set's (noteSplashes.txt), since the port gives
                      a style one splash offset
and <mod>/data/notestyles/sph.json and sphpodoboo.json.

usage: sph_notes.py <game folder (SONICPARTYHARDGAME)> <out mod folder>
"""
import json
import os
import shutil
import re
import sys

from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from arbys_notes import Packer, read_sparrow, crop  # noqa: E402

DIRS = ["Left", "Down", "Up", "Right"]
COLS = ["purple", "blue", "green", "red"]


def by_prefix_of(frames):
    out = {}
    for f in frames:
        m = re.match(r"^(.*?)(\d{4})$", f["name"])
        out.setdefault(m.group(1), []).append(f)
    return out


def hold_grid(sheet, bp, path):
    def piece(c):
        return bp[c + " hold piece"][0]

    def end(c):
        return (bp.get(c + " hold end") or bp["pruple end hold"])[0]
    cw = max(max(piece(c)["width"], end(c)["width"]) for c in COLS)
    ch = max(end(c)["height"] for c in COLS)
    grid = Image.new("RGBA", (cw * 8, ch))
    for lane, c in enumerate(COLS):
        p = crop(sheet, piece(c)).resize((cw, ch), Image.BILINEAR)
        e = crop(sheet, end(c))
        grid.paste(p, (lane * 2 * cw, 0))
        grid.paste(e, ((lane * 2 + 1) * cw, ch - e.height))
    grid.save(path)


def main(game, out):
    images = os.path.join(game, "extra", "Mod", "images")
    dest = os.path.join(out, "images/sph/notes")
    os.makedirs(dest, exist_ok=True)

    skin = os.path.join(images, "note_ddr")
    sheet = Image.open(skin + ".png").convert("RGBA")
    bp = by_prefix_of(read_sparrow(skin + ".xml"))
    pk = Packer()
    for lane, d in enumerate(DIRS):
        low = d.lower()
        (f,) = bp[COLS[lane]]
        pk.add(f"note{d}0000", crop(sheet, f), f)
        (f,) = bp["arrow" + d.upper()]
        pk.add(f"static{d}0000", crop(sheet, f), f)
        for kind in ("press", "confirm"):
            for i, f in enumerate(bp[f"{low} {kind}"]):
                pk.add(f"{kind}{d}0{i:04d}", crop(sheet, f), f)
    pk.save(os.path.join(dest, "notes.png"), os.path.join(dest, "notes.xml"), "notes.png")
    hold_grid(sheet, bp, os.path.join(dest, "hold.png"))

    pod = os.path.join(images, "podoboo")
    psheet = Image.open(pod + ".png").convert("RGBA")
    pbp = by_prefix_of(read_sparrow(pod + ".xml"))
    pk = Packer()
    for lane, d in enumerate(DIRS):
        (f,) = pbp[COLS[lane]]
        pk.add(f"note{d}0000", crop(psheet, f), f)
    pk.save(os.path.join(dest, "podoboo.png"), os.path.join(dest, "podoboo.xml"), "podoboo.png")
    hold_grid(psheet, pbp, os.path.join(dest, "podobooHold.png"))

    sp = os.path.join(game, "flash", "shared", "images", "noteSplashes", "noteSplashes")
    ssheet = Image.open(sp + ".png").convert("RGBA")
    sframes = read_sparrow(sp + ".xml")
    lines = [ln.split() for ln in open(sp + ".txt").read().strip().splitlines()[2:]]
    offs = [(float(a), float(b)) for a, b in lines]  # lane + 4 * (variant - 1)
    pk = Packer()
    for f in sframes:
        m = re.match(r"^note splash (\w+) (\d)(\d{4})$", f["name"])
        col, var, num = m.group(1), int(m.group(2)), m.group(3)
        lane = COLS.index(col)
        o = offs[lane + 4 * (var - 1)]
        base = offs[lane]
        pk.add(f"splash {col} {var}{num}", crop(ssheet, f), f, o[0] - base[0], o[1] - base[1])
    pk.save(os.path.join(dest, "splash.png"), os.path.join(dest, "splash.xml"), "splash.png")
    first = sframes[0]
    sw = first["frameWidth"] or first["width"]
    sh = first["frameHeight"] or first["height"]
    # Psych 0.7's splash: at the receptor - 112 * 0.95 (x) / - 112 (y), offset by 10 + the animation's
    # offsets (noteSplashes.txt), 60% see-through, 22 to 26 frames a second. The port draws one at its
    # receptor's corner + offsets, less 0.3 of the first frame's size, so these land it on Psych's spot
    bx, by = offs[0]
    # Psych lines a note's corner up with its receptor's; the port centres notes and trails on its lane
    # (lane + 50 across, landing 28.6 below the line), so the receptors go there
    (sf,) = bp["arrowLEFT"]
    (nf,) = bp["purple"]
    ws, hs = sf["frameWidth"] or sf["width"], sf["frameHeight"] or sf["height"]
    hn = nf["frameHeight"] or nf["height"]
    strum_off = [round(78.6 - ws * 0.7 / 2, 2), round(28.6 + (hn - hs) * 0.7 / 2, 2)]
    splash_off = [-112 * 0.95 - (10 + bx) + 0.3 * sw + strum_off[0], -112 - (10 + by) + 0.3 * sh + strum_off[1]]

    def style(name, note_path, hold_path, extra):
        return {
            "version": "1.1.0", "name": name, "author": "Sonic Party Hard", "fallback": "funkin",
            "assets": {
                "note": {"assetPath": note_path, "scale": 0.7,
                         "data": {dr.lower(): {"prefix": "note" + dr} for dr in DIRS}},
                "holdNote": {"assetPath": hold_path, "scale": 0.7, "alpha": 0.6, "endOffset": 1,
                             "bottomClip": 1, "data": {}},
                **extra,
            },
        }
    main_style = style("Sonic Party Hard", "sph/notes/notes", "sph/notes/hold", {
        "noteStrumline": {"assetPath": "sph/notes/notes", "scale": 0.7, "offsets": strum_off,
                          "data": {k: v for dr in DIRS for k, v in (
                              (dr.lower() + "Static", {"prefix": "static" + dr}),
                              (dr.lower() + "Press", {"prefix": "press" + dr}),
                              (dr.lower() + "Confirm", {"prefix": "confirm" + dr}),
                              (dr.lower() + "ConfirmHold", {"prefix": "confirm" + dr}))}},
        "noteSplash": {"assetPath": "sph/notes/splash", "scale": 1, "alpha": 0.6, "offsets": splash_off,
                       "data": {"enabled": True, "framerateDefault": 24, "framerateVariance": 2,
                                **{dr.lower() + "Splashes": [{"prefix": f"splash {COLS[i]} 1"},
                                                             {"prefix": f"splash {COLS[i]} 2"}]
                                   for i, dr in enumerate(DIRS)}}},
        "holdNoteCover": {"data": {"enabled": False}},
        # the engine's own ratings (sick reads FLAWLESS!!, shit reads MISS) and numbers
        **{"judgement" + r.capitalize(): {"assetPath": f"sph/hud/{r}", "scale": 0.7}
           for r in ("sick", "good", "bad", "shit")},
        **{f"comboNumber{i}": {"assetPath": f"sph/hud/num{i}", "scale": 0.5} for i in range(10)},
        # the engine's own READY / SET / GO! pictures and the mod's countdown sounds
        "countdownThree": {"data": {"audioPath": "sph/countdown/intro3"}},
        "countdownTwo": {"assetPath": "sph/countdown/ready", "scale": 1,
                         "data": {"audioPath": "sph/countdown/intro2"}},
        "countdownOne": {"assetPath": "sph/countdown/set", "scale": 1,
                         "data": {"audioPath": "sph/countdown/intro1"}},
        "countdownGo": {"assetPath": "sph/countdown/go", "scale": 1,
                        "data": {"audioPath": "sph/countdown/introGo"}},
    })
    cd_img = os.path.join(out, "images/sph/countdown")
    cd_snd = os.path.join(out, "sounds/sph/countdown")
    os.makedirs(cd_img, exist_ok=True)
    os.makedirs(cd_snd, exist_ok=True)
    for n in ("ready", "set", "go"):
        shutil.copyfile(os.path.join(game, "flash/shared/images", n + ".png"), os.path.join(cd_img, n + ".png"))
    for n in ("intro1", "intro2", "intro3", "introGo"):
        shutil.copyfile(os.path.join(game, "extra/Mod/sounds", n + ".ogg"), os.path.join(cd_snd, n + ".ogg"))
    pod_style = style("Podoboo", "sph/notes/podoboo", "sph/notes/podobooHold", {})
    os.makedirs(os.path.join(out, "data/notestyles"), exist_ok=True)
    json.dump(main_style, open(os.path.join(out, "data/notestyles/sph.json"), "w"), indent=2)
    json.dump(pod_style, open(os.path.join(out, "data/notestyles/sphpodoboo.json"), "w"), indent=2)
    print("repacked notes, podoboo notes, holds and splashes; strum offsets", strum_off, "splash offsets", splash_off)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
