"""Turns the Psych Engine mod "Dissonance (Remake)" into a V-Slice style mod folder the port's build reads.

usage: python3 -I diss_convert.py <psych mod folder> <output folder>

Writes data/songs/dissonance-remake (metadata + chart), data/characters, data/stages, data/levels,
data/notestyles, songs/dissonance-remake/Inst.ogg and the pictures (static health icons and a
V-Slice hold note sheet are made from the mod's own sheets).
"""
import json
import os
import shutil
import sys
import xml.etree.ElementTree as ET

from PIL import Image

SRC, OUT = sys.argv[1], sys.argv[2]
SONG = "dissonance-remake"
DIFFS = ["hard", "maniac"]


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def save(rel, data):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


def frames(xml_path):
    """[(name, x, y, w, h, fx, fy, fw, fh)] in file order."""
    out = []
    for st in ET.parse(xml_path).getroot().iter("SubTexture"):
        g = lambda k, d=0: int(float(st.get(k, d)))
        w, h = g("width"), g("height")
        out.append((st.get("name"), g("x"), g("y"), w, h, g("frameX"), g("frameY"),
                    g("frameWidth", w) or w, g("frameHeight", h) or h))
    return out


def first_frame(xml_path, prefix):
    for f in frames(xml_path):
        if f[0].startswith(prefix):
            return f
    raise SystemExit(f"no frame {prefix} in {xml_path}")


def frame_image(png, f):
    """The frame drawn into its full frameWidth x frameHeight box."""
    name, x, y, w, h, fx, fy, fw, fh = f
    im = Image.open(png).convert("RGBA")
    out = Image.new("RGBA", (fw, fh))
    out.paste(im.crop((x, y, x + w, y + h)), (-fx, -fy))
    return out


IMG = os.path.join(SRC, "images")
if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# pictures the song uses, as they are
keep = ["characters/brokenSonic", "characters/shadow", "characters/sonic", "characters/sonicMad",
        "NOTE_assets", "BloodSplash", "arrowAura", "snow1", "snow2", "snow3", "snow4",
        "stages/whiteAcropolis/sky", "stages/whiteAcropolis/background4",
        "stages/whiteAcropolis/optimized background3", "stages/whiteAcropolis/optimized background1-2",
        "stages/whiteAcropolis/optimized background1-1", "stages/whiteAcropolis/optimized ground"]
for rel in keep:
    for ext in (".png", ".xml"):
        s = os.path.join(IMG, rel + ext)
        if os.path.isfile(s):
            # spaces in names become underscores (asset paths with spaces are awkward in Luau)
            d = os.path.join(OUT, "images", "dissonance", rel.replace(" ", "_") + ext)
            os.makedirs(os.path.dirname(d), exist_ok=True)
            shutil.copyfile(s, d)

# health icons: the mod's animated icons, first "normal" and first "losing" frame side by side (300 x 150)
ICONS = {"shadow": "shadow", "2017X": "2017X", "broken2017X": "broken2017X"}
for icon_id, pre in ICONS.items():
    xmlp = os.path.join(IMG, "icons", f"icon-{icon_id}.xml")
    png = os.path.join(IMG, "icons", f"icon-{icon_id}.png")
    sheet = Image.new("RGBA", (300, 150))
    for i, kind in enumerate(("normal", "losing")):
        fr = frame_image(png, first_frame(xmlp, f"{pre} {kind}"))
        fr.thumbnail((150, 150))
        sheet.paste(fr, (i * 150 + (150 - fr.width) // 2, (150 - fr.height) // 2))
    d = os.path.join(OUT, "images", "icons", f"icon-diss{icon_id.lower()}.png")
    os.makedirs(os.path.dirname(d), exist_ok=True)
    sheet.save(d)

# hold notes: V-Slice's NOTE_hold_assets layout, 8 columns: left body, left end, down body, down end, ...
nx = os.path.join(IMG, "NOTE_assets.xml")
npng = os.path.join(IMG, "NOTE_assets.png")
HOLD = [("purple hold piece", "pruple end hold"), ("blue hold piece", "blue hold end"),
        ("green hold piece", "green hold end"), ("red hold piece", "red hold end")]
parts = [frame_image(npng, first_frame(nx, p)) for pair in HOLD for p in pair]
cw = max(p.width for p in parts)
ch = max(p.height for p in parts)
hold = Image.new("RGBA", (cw * 8, ch))
for i, p in enumerate(parts):
    # stretch each piece to the column so the body tiles and the end sits at the bottom
    hold.paste(p.resize((cw, ch)), (i * cw, 0))
hold.save(os.path.join(OUT, "images", "dissonance", "NOTE_hold_assets.png"))

save("data/notestyles/dissonance.json", {
    "version": "1.1.0", "name": "Dissonance", "author": "Dissonance (Remake)", "fallback": "funkin",
    "assets": {
        "note": {"assetPath": "dissonance/NOTE_assets", "scale": 0.7,
                 "data": {"left": {"prefix": "purple0"}, "down": {"prefix": "blue0"},
                          "up": {"prefix": "green0"}, "right": {"prefix": "red0"}}},
        "noteStrumline": {"assetPath": "dissonance/NOTE_assets", "scale": 0.7,
                          # (Psych lines a note's corner up with its receptor's; the port centres notes
                          # and trails on its lane, so the receptors move onto it)
                          "offsets": [14.9, 29.65], "data": {
            **{f"{d}Static": {"prefix": f"arrow{d.upper()}"} for d in ("left", "down", "up", "right")},
            **{f"{d}Press": {"prefix": f"{d} press"} for d in ("left", "down", "up", "right")},
            **{f"{d}Confirm": {"prefix": f"{d} confirm"} for d in ("left", "down", "up", "right")},
            **{f"{d}ConfirmHold": {"prefix": f"{d} confirm"} for d in ("left", "down", "up", "right")}}},
        "holdNote": {"assetPath": "dissonance/NOTE_hold_assets", "scale": 0.7, "data": {}},
        "noteSplash": {"assetPath": "dissonance/BloodSplash", "alpha": 0.8, "offsets": [14.9, 29.65], "data": {
            "enabled": True,
            "leftSplashes": [{"prefix": "note splash purple"}], "downSplashes": [{"prefix": "note splash blue"}],
            "upSplashes": [{"prefix": "note splash green"}], "rightSplashes": [{"prefix": "note splash red"}]}},
        "holdNoteCover": {"assetPath": "", "data": {"enabled": False}},
    }})

# characters: Psych positions are the sprite's top-left; V-Slice's are the feet, so the offsets carry
# Psych's "position" plus the idle frame's foot point (the port's Character.placeOnStage)
CHAR_FILES = {"sonic": "sonic", "sonicMAD": "sonicMad", "brokenSonic": "brokenSonic", "shadow": "shadow"}
PLAYERS = {"shadow"}
ICON_IDS = {"2017X": "diss2017x", "broken2017X": "dissbroken2017x", "shadow": "dissshadow"}
for cid, img in CHAR_FILES.items():
    c = load(os.path.join(SRC, "characters", cid + ".json"))
    xmlp = os.path.join(IMG, "characters", img + ".xml")
    idle = next(a for a in c["animations"] if a["anim"] == "idle")
    f = first_frame(xmlp, idle["name"])
    scale = c.get("scale", 1)
    ow, oh = f[7] * scale / 2, f[8] * scale
    pos = c.get("position", [0, 0])
    # Psych flips a player's flip_x (Character: if isPlayer flipX = !flipX), and this port flips the
    # player slot again, so a player keeps Psych's flip_x as it is
    flip = bool(c.get("flip_x"))
    anims = []
    for a in c["animations"]:
        e = {"name": a["anim"], "prefix": a["name"], "offsets": a.get("offsets", [0, 0]),
             "frameRate": a.get("fps", 24), "looped": bool(a.get("loop"))}
        if a.get("indices"):
            e["frameIndices"] = a["indices"]
        anims.append(e)
    save(f"data/characters/{cid}.json", {
        "version": "1.0.0", "name": cid, "renderType": "sparrow",
        "assetPath": f"shared:dissonance/characters/{img}", "scale": scale, "flipX": flip,
        # the port applies a character's offsets twice (once on placing, once when drawing, as V-Slice
        # does), so half of Psych's top-left shift goes in
        "offsets": [(pos[0] + ow) / (1 + scale), (pos[1] + oh) / (1 + scale)], "cameraOffsets": c.get("camera_position", [0, 0]),
        "singTime": c.get("sing_duration", 4), "healthIcon": {"id": ICON_IDS[c["healthicon"]]},
        "animations": anims})

# the stage: the sky only; the scrolling bands, the snow and the rest are drawn by Play/Dissonance.luau
st = load(os.path.join(SRC, "stages", "whiteAcropolis.json"))
save("data/stages/whiteAcropolis.json", {
    "version": "1.0.1", "name": "White Acropolis", "cameraZoom": st["defaultZoom"],
    "props": [],
    "characters": {
        "bf": {"zIndex": 300, "position": st["boyfriend"], "cameraOffsets": st["camera_boyfriend"]},
        "dad": {"zIndex": 200, "position": st["opponent"], "cameraOffsets": st["camera_opponent"]},
        "gf": {"zIndex": 100, "position": st["girlfriend"], "cameraOffsets": st["camera_girlfriend"]}}})

# the chart: Psych sections (mustHitSection swaps the lanes) to V-Slice notes (0-3 player, 4-7 opponent)
notes, bpm_changes = {}, []
events = []
psych_events = load(os.path.join(SRC, "data", "dissonance-(remake)", "events.json"))["song"]["events"]
for t, evs in psych_events:
    for name, v1, v2 in evs:
        if name == "Play Animation":
            target = {"bf": "boyfriend", "boyfriend": "boyfriend", "dad": "dad", "gf": "girlfriend"}.get(v2, v2)
            events.append({"t": t, "e": "PlayAnimation", "v": {"target": target, "anim": v1, "force": True}})
        elif name == "":
            events.append({"t": t, "e": "DissonanceText", "v": {"kind": v1, "text": v2}})
speeds = {}
for diff in DIFFS:
    song = load(os.path.join(SRC, "data", "dissonance-(remake)", f"dissonance-(remake)-{diff}.json"))["song"]
    speeds[diff] = song["speed"]
    bpm = song["bpm"]
    t = 0.0
    out = []
    changes = [{"t": 0, "bpm": bpm}]
    for sec in song["notes"]:
        if sec.get("changeBPM") and sec.get("bpm") and sec["bpm"] != bpm:
            bpm = sec["bpm"]
            changes.append({"t": t, "bpm": bpm})
        for n in sec["sectionNotes"]:
            d = int(n[1])
            if d < 0:
                continue
            player = (d < 4) == bool(sec.get("mustHitSection"))
            lane = d % 4 + (0 if player else 4)
            e = {"t": n[0], "d": lane}
            if n[2]:
                e["l"] = n[2]
            if len(n) > 3 and n[3] == "No Animation":
                e["k"] = "noanim"
            out.append(e)
        beats = sec.get("sectionBeats") or (sec.get("lengthInSteps", 16) / 4)
        t += beats * 60000 / bpm
    out.sort(key=lambda e: (e["t"], e["d"]))
    notes[diff] = out
    if diff == DIFFS[0]:
        bpm_changes = changes

save(f"data/songs/{SONG}/{SONG}-chart.json", {
    "version": "2.0.0", "scrollSpeed": speeds, "events": sorted(events, key=lambda e: e["t"]),
    "notes": notes, "generatedBy": "diss_convert.py (from the Psych Engine chart)"})
save(f"data/songs/{SONG}/{SONG}-metadata.json", {
    "version": "2.2.0", "songName": "Dissonance (Remake)", "artist": "Herox/Arie", "charter": "Herox/Arie",
    "timeFormat": "ms", "timeChanges": [{"t": c["t"], "bpm": c["bpm"]} for c in bpm_changes],
    "playData": {"songVariations": [], "difficulties": DIFFS,
                 "characters": {"player": "shadow", "opponent": "sonic", "girlfriend": ""},
                 "stage": "whiteAcropolis", "noteStyle": "dissonance", "ratings": {"hard": 0, "maniac": 0},
                 "previewStart": 0, "previewEnd": 15000}})
os.makedirs(os.path.join(OUT, "songs", SONG), exist_ok=True)
shutil.copyfile(os.path.join(SRC, "songs", "dissonance-(remake)", "Inst.ogg"),
                os.path.join(OUT, "songs", SONG, "Inst.ogg"))

# the Psych week hides itself from story mode, so Freeplay only
save("data/levels/dissonance.json", {
    "version": "1.0.0", "name": "DISSONANCE", "visible": False, "songs": [SONG],
    "background": "#9271FD", "props": [], "titleAsset": "storymenu/titles/week1"})
print("ok", {d: len(notes[d]) for d in DIFFS}, "events", len(events), "bpm changes", len(bpm_changes))
