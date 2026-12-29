"""Turns the Psych Engine mod "Arby's" (one song: Execution, Lord X) into a V-Slice style mod folder the
port's build reads.

usage: python3 -I arbys_convert.py <the mod's "mods" folder> <output folder>

Writes data/songs/execution-arbys (metadata + chart), data/characters, data/stages/arbysLordX,
data/levels/arbys, the pictures under images/arbys and songs/execution-arbys (Inst + Voices).
The mod's stage and song scripts (stages/LORDX.lua, data/execution/Cut.lua, scripts/hud.lua,
the custom events) are rewritten by hand in src/shared/States/Play/Arbys.luau.

Names: the song is "Execution (Arby's)" (the game already has Sonic.exe's Execution); the mod's
characters get an -arbys ending, and its two Boyfriends are boy-arbys and boy-dark-arbys.
"""
import json
import re
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

SRC, OUT = sys.argv[1], sys.argv[2]
MOD = os.path.join(SRC, "01LordX")
SONG = "execution-arbys"
SONG_NAME = "Execution (Arby's)"
STAGE = "arbysLordX"


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        # (stages/LORDX.json writes one zero as "00", which Psych's reader takes and Python's doesn't)
        return json.loads(re.sub(r"(?<=[\[,\s])00(?=\s*[\],])", "0", f.read()))


def save(rel, data):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


def copy(src, rel):
    d = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copyfile(src, d)


def first_frame(xml_path, prefix):
    """(frame width, frame height) of the first frame whose name starts with prefix"""
    for st in ET.parse(xml_path).getroot().iter("SubTexture"):
        if st.get("name", "").startswith(prefix):
            w, h = int(float(st.get("width"))), int(float(st.get("height")))
            fw = int(float(st.get("frameWidth", w)))
            fh = int(float(st.get("frameHeight", h)))
            return fw, fh
    raise SystemExit(f"no frame {prefix} in {xml_path}")



def symbol_shifts(folder, names):
    """Where the port's build puts each symbol's frames: every symbol played on its own is drawn from the
    corner of its own drawn box (build_assets.build_animate), so each pose sits shifted by that corner.
    Psych draws every symbol from its own origin, so the difference goes into the animation offsets."""
    import math
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import build_assets as B
    anim = json.load(open(os.path.join(folder, "Animation.json"), encoding="utf-8-sig"))
    sizes = {}
    for fn in os.listdir(folder):
        if fn.startswith("spritemap") and fn.endswith(".json"):
            sm = json.load(open(os.path.join(folder, fn), encoding="utf-8-sig"))
            for sp in (x["SPRITE"] for x in sm["ATLAS"]["SPRITES"]):
                sizes[sp["name"]] = (sp["h"], sp["w"]) if sp.get("rotated") else (sp["w"], sp["h"])
    symbols = {x["SN"]: x for x in anim.get("SD", {}).get("S", [])}
    out = {}
    for n in names:
        tl = symbols[n]["TL"]
        x0 = y0 = math.inf
        for i in range(B.timeline_length(tl)):
            pieces = []
            B.flatten_timeline(tl, i, symbols, [1, 0, 0, 1, 0, 0], 1.0, (1.0, 1.0, 1.0), pieces, set())
            for name, m, *_ in pieces:
                if name not in sizes:
                    continue
                w, h = sizes[name]
                for px, py in ((0, 0), (w, 0), (0, h), (w, h)):
                    x0 = min(x0, m[0] * px + m[2] * py + m[4])
                    y0 = min(y0, m[1] * px + m[3] * py + m[5])
        out[n] = (x0, y0)
    return out


if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# ------------------------------------------------------------------ pictures
for rel in ("characters/mrpoop", "characters/MrPoopDark", "characters/lordxDark", "stage/fire",
            "stage/cut/first", "stage/cut/second", "stage/cut/third"):
    for ext in (".png", ".xml"):
        copy(os.path.join(MOD, "images", rel + ext), f"images/arbys/{rel}{ext}")
for rel in ("stage/LORDXFIRE", "stage/LORDXGRASS", "stage/cut/eye", "logo"):
    copy(os.path.join(MOD, "images", rel + ".png"), f"images/arbys/{rel}.png")
# the two Boyfriends are texture atlases (Animation.json + spritemap1)
for folder, name in (("Boyfriend", "boyfriend"), ("boyfriendDark", "boyfriendDark")):
    for f in ("Animation.json", "spritemap1.json", "spritemap1.png"):
        copy(os.path.join(SRC, "images", "characters", folder, f), f"images/arbys/characters/{name}/{f}")
# the opponent's health icon (Psych: 300 x 150, normal and losing side by side)
copy(os.path.join(MOD, "images", "icons", "icon-tuah.png"), "images/icons/icon-arbystuah.png")

# ------------------------------------------------------------------ characters
# Psych positions are the sprite's top-left; the port's are the feet, so the offsets carry Psych's
# "position" plus the idle frame's foot point (the same sum tools/diss_convert.py uses)
ATLAS_BOUNDS = {}  # character -> (minX, minY, width, height) of the idle, filled in from the built atlas
bounds_file = os.path.join(os.path.dirname(os.path.abspath(__file__)), "arbys_atlas_bounds.json")
if os.path.isfile(bounds_file):
    ATLAS_BOUNDS = load(bounds_file)

CHARS = {
    # id: (Psych json, picture, player, icon)
    "mrpoop-arbys": (os.path.join(MOD, "characters", "MRPOOP.json"), "characters/mrpoop", False, "arbystuah"),
    "mrpoop-dark-arbys": (os.path.join(MOD, "characters", "MrPoopDark.json"), "characters/MrPoopDark", False, "arbystuah"),
    "lordx-dark-arbys": (os.path.join(MOD, "characters", "LordXdark.json"), "characters/lordxDark", False, "arbystuah"),
    "boy-arbys": (os.path.join(SRC, "characters", "bf-demo.json"), "characters/boyfriend", True, "boy"),
    "boy-dark-arbys": (os.path.join(SRC, "characters", "bf-dark.json"), "characters/boyfriendDark", True, "boy"),
}
for cid, (jpath, img, player, icon) in CHARS.items():
    c = load(jpath)
    scale = c.get("scale", 1)
    pos = c.get("position", [0, 0])
    atlas = img.startswith("characters/boyfriend")
    idle = next(a for a in c["animations"] if a["anim"] == "idle")
    if atlas:
        # (the port draws an Animate atlas's own origin at its corner, as Psych does, so only the
        # box's size goes in; checked against the mod's gameplay video)
        b = ATLAS_BOUNDS.get(cid, [0, 0, 0, 0])
        fw, fh = b[2], b[3]
    else:
        fw, fh = first_frame(os.path.join(MOD, "images", img + ".xml"), idle["name"])
    # Psych draws a frame's top-left at position - offset + frame size * (1 - scale) / 2 (scaled about
    # its middle, the animation offset not scaled); the port draws it at feet - frame size * scale / 2
    # (or * scale down) + offsets * (1 + scale) - animation offset * scale. So the animation offsets go
    # in divided by the scale, and the character's offsets are the position plus half the frame
    # (all of it down), shared out over (1 + scale)
    gx = (pos[0] + fw / 2) / (1 + scale)
    gy = pos[1] / (1 + scale) + fh / 2
    # Psych's camera point: the middle of the frame, 150 right (opponent) or 100 left (player) and
    # 100 up, plus camera_position (its x taken away for a player); the port's is its feet - half the
    # frame + offsets + cameraOffsets, so cameraOffsets carry the rest (the stage's own camera
    # offsets are added on both sides)
    cam = c.get("camera_position", [0, 0])
    mid_x, mid_y = pos[0] + fw * scale / 2, pos[1] + fh * scale / 2
    if atlas:
        # (an Animate atlas character has no frame of its own in Psych: its hitbox is 0 wide, so
        # its middle is its position, checked against the mod's own gameplay video)
        mid_x, mid_y = c.get("position", [0, 0])[0], c.get("position", [0, 0])[1]
    if player:
        focus_x = mid_x - 100 - cam[0]
    else:
        focus_x = mid_x + 150 + cam[0]
    focus_y = mid_y - 100 + cam[1]
    shifts = None
    if atlas:
        folder = os.path.join(SRC, "images", "characters", {"characters/boyfriend": "Boyfriend",
                                                             "characters/boyfriendDark": "boyfriendDark"}[img])
        shifts = symbol_shifts(folder, {a["name"] for a in c["animations"]})
    anims = []
    for a in c["animations"]:
        off = a.get("offsets", [0, 0])
        e = {"name": a["anim"], "prefix": a["name"], "offsets": [off[0] / scale, off[1] / scale],
             "frameRate": a.get("fps", 24), "looped": bool(a.get("loop"))}
        if a.get("indices"):
            e["frameIndices"] = a["indices"]
        if atlas:
            e["animType"] = "symbol"
            # (each pose drawn from its own box's corner in the port: take away how far that corner is
            # from the idle's, so every pose stands where Psych draws it)
            gx_, gy_ = shifts[a["name"]]
            ix_, iy_ = shifts[idle["name"]]
            e["offsets"] = [e["offsets"][0] - (gx_ - ix_), e["offsets"][1] - (gy_ - iy_)]
        anims.append(e)
    data = {
        "version": "1.0.0", "name": cid, "holdStyle": "psych", "renderType": "animateatlas" if atlas else "sparrow",
        "assetPath": f"shared:arbys/{img}", "scale": scale, "flipX": bool(c.get("flip_x")),
        "offsets": [gx, gy],
        # (the port's point is feet - frame height * scale / 2 + offsets down, so that half frame goes back in)
        "cameraOffsets": [focus_x - gx, focus_y - gy + fh * scale / 2],
        "singTime": c.get("sing_duration", 4), "healthIcon": {"id": icon},
        "animations": anims}
    if player:
        data["death"] = {"cameraOffsets": [0, 0]}
    save(f"data/characters/{cid}.json", data)

# ------------------------------------------------------------------ the stage
# stages/LORDX.lua: the fire layer (scroll 1.2) and the grass (scroll 1), and between them the
# animated flames, stretched 6 x 3 and drawn added (blend "add"), scroll 0.53 x 1. The girl is hidden.
st = load(os.path.join(MOD, "stages", "LORDX.json"))
FIRE_W, FIRE_H = first_frame(os.path.join(MOD, "images", "stage", "fire.xml"), "Fire")
save(f"data/stages/{STAGE}.json", {
    "version": "1.0.1", "name": "Lord X (Arby's)", "cameraZoom": st["defaultZoom"],
    "props": [
        {"name": "fireLayer", "assetPath": "arbys/stage/LORDXFIRE", "position": [-2050, -1350],
         "scroll": [1.2, 1.2], "zIndex": 10, "scale": [1, 1], "animType": "sparrow", "animations": []},
        # scaleObject('fire1', 6, 3, true): sized 6 x 3 with its hitbox updated (top-left stays put)
        {"name": "fire1", "assetPath": "arbys/stage/fire", "position": [-1280, 0],
         # (drawn added in the mod; Roblox can't add pictures, so it's drawn see-through instead)
         "scroll": [0.53, 1], "zIndex": 15, "scale": [6, 3], "animType": "sparrow", "alpha": 0.6,
         "animations": [{"name": "idle", "prefix": "Fire", "frameRate": 24, "looped": True}],
         "startingAnimation": "idle"},
        {"name": "grass", "assetPath": "arbys/stage/LORDXGRASS", "position": [-2250, -1350],
         "scroll": [1, 1], "zIndex": 20, "scale": [1, 1], "animType": "sparrow", "animations": []},
    ],
    "characters": {
        "bf": {"zIndex": 300, "position": st["boyfriend"], "cameraOffsets": st["camera_boyfriend"]},
        "dad": {"zIndex": 200, "position": st["opponent"], "cameraOffsets": st["camera_opponent"]},
        "gf": {"zIndex": 100, "position": st["girlfriend"], "cameraOffsets": st["camera_girlfriend"]}}})

# ------------------------------------------------------------------ the chart
chart = load(os.path.join(MOD, "data", "execution", "execution-hard.json"))
chart = chart.get("song", chart) if isinstance(chart.get("song"), dict) else chart
bpm = chart["bpm"]
step_ms = 60000 / bpm / 4

psych_events = []
for t, evs in chart.get("events", []):
    for e in evs:
        psych_events.append((t, e[0], e[1], e[2] if len(e) > 2 else ""))
for t, evs in load(os.path.join(MOD, "data", "execution", "events.json"))["events"]:
    for e in evs:
        psych_events.append((t, e[0], e[1], e[2] if len(e) > 2 else ""))
psych_events.sort(key=lambda e: e[0])

gf = load(os.path.join(SRC, "characters", "gf.json"))
GF_FOCUS = (st["girlfriend"][0] + gf["position"][0] + 700 * gf["scale"] / 2 + gf["camera_position"][0]
            + st["camera_girlfriend"][0],
            st["girlfriend"][1] + gf["position"][1] + 660 * gf["scale"] / 2 + gf["camera_position"][1]
            + st["camera_girlfriend"][1])
events = []
# the camera is held by InstantFocus 0/1 until InstantFocus -1 (Psych's "Camera Follow Pos"): the
# section moves (and the zooms that go with them, data/execution/toggles for cams.lua) wait till then
locks = []
lock_from = None
for t, name, v1, v2 in psych_events:
    if name == "InstantFocus":
        if v1 == "-1":
            if lock_from is not None:
                locks.append((lock_from, t))
                lock_from = None
        elif lock_from is None:
            lock_from = t
if lock_from is not None:
    locks.append((lock_from, 1e12))
# persEnd (stages/LORDX.lua) focuses on Lord X itself and lets go half a second later
for t, name, v1, v2 in psych_events:
    if name == "" and v1 == "persEnd":
        locks.append((t, t + 500))


def locked(t):
    return any(a <= t < b for a, b in locks)


for t, name, v1, v2 in psych_events:
    if name == "Change Scroll Speed":
        # Psych: the chart's speed times value 1, eased linearly over value 2 seconds
        events.append({"t": t, "e": "ScrollSpeed", "v": {"scroll": float(v1), "durationSeconds": float(v2 or 0),
                                                         "ease": "linear", "absolute": False}})
    elif name == "InstantFocus":
        if v1 in ("0", "1"):
            events.append({"t": t, "e": "FocusCamera", "v": {"char": 0 if v1 == "0" else 1, "ease": "INSTANT"}})
    elif name == "InstantZoom":
        events.append({"t": t, "e": "ArbysZoom", "v": {"zoom": float(v1)}})
    elif name == "Play Animation":
        target = {"bf": "boyfriend", "boyfriend": "boyfriend", "dad": "dad", "gf": "girlfriend"}.get(v2, v2)
        events.append({"t": t, "e": "PlayAnimation", "v": {"target": target, "anim": v1, "force": True}})
    elif name == "":
        events.append({"t": t, "e": "ArbysEvent", "v": {"kind": v1}})

notes = []
t = 0.0
time_changes = [{"t": 0, "bpm": bpm}]
cur_bpm = bpm
for sec in chart["notes"]:
    # a section can change the tempo from its start (Psych's changeBPM)
    if sec.get("changeBPM") and sec.get("bpm") and sec["bpm"] != cur_bpm:
        cur_bpm = sec["bpm"]
        time_changes.append({"t": t, "bpm": cur_bpm})
    # each section moves the camera (Psych's moveCameraSection) unless it's held
    if not locked(t):
        who = 2 if sec.get("gfSection") else (0 if sec.get("mustHitSection") else 1)
        if who == 2:
            # the girl is hidden (and her picture isn't even in the mod), but the camera still goes to
            # where she'd stand: Psych's gf focus (her middle + camera_position + the stage's girlfriend
            # camera), worked out for a usual Girl frame (about 700 x 660 at scale 0.9)
            events.append({"t": t, "e": "FocusCamera", "v": {"char": -1, "x": GF_FOCUS[0], "y": GF_FOCUS[1],
                                                             "ease": "CLASSIC"}})
        else:
            events.append({"t": t, "e": "FocusCamera", "v": {"char": who, "ease": "CLASSIC"}})
        events.append({"t": t, "e": "ArbysSectionZoom", "v": {"focus": who}})
    for n in sec["sectionNotes"]:
        d = int(n[1])
        if d < 0:
            continue
        if str(chart.get("format", "")).startswith("psych_v1"):
            # Psych 1.0 charts: 0-3 are always the player's, 4-7 the opponent's (mustHitSection
            # only moves the camera), unlike older charts that swap the sides per section
            player = d < 4
        else:
            player = (d < 4) == bool(sec.get("mustHitSection"))
        lane = d % 4 + (0 if player else 4)
        e = {"t": n[0], "d": lane}
        if n[2]:
            e["l"] = n[2]
        if len(n) > 3 and n[3] == "No Animation":
            e["k"] = "noanim"
        notes.append(e)
    t += (sec.get("sectionBeats") or 4) * 60000 / cur_bpm
notes.sort(key=lambda e: (e["t"], e["d"]))
events.sort(key=lambda e: e["t"])

save(f"data/songs/{SONG}/{SONG}-chart.json", {
    "version": "2.0.0", "scrollSpeed": {"hard": chart.get("speed", 1)}, "events": events,
    "notes": {"hard": notes}, "generatedBy": "arbys_convert.py (from the Psych Engine chart)"})
save(f"data/songs/{SONG}/{SONG}-metadata.json", {
    "version": "2.2.0", "songName": SONG_NAME, "artist": "Arby's mod", "charter": "Arby's mod",
    "timeFormat": "ms", "timeChanges": time_changes,
    "playData": {"songVariations": [], "difficulties": ["hard"],
                 "characters": {"player": "boy-arbys", "opponent": "mrpoop-arbys", "girlfriend": "",
                                "playerVocals": ["boy-arbys"], "opponentVocals": ["mrpoop-arbys"]},
                 "stage": STAGE, "noteStyle": "arbys", "ratings": {"hard": 0},
                 "previewStart": 0, "previewEnd": 15000}})

# the music, and the two voices mixed into one Voices file (the game plays songs as one mix)
sd = os.path.join(OUT, "songs", SONG)
os.makedirs(sd, exist_ok=True)
shutil.copyfile(os.path.join(MOD, "songs", "execution", "inst.ogg"), os.path.join(sd, "Inst.ogg"))
subprocess.run(["ffmpeg", "-v", "error", "-y",
                "-i", os.path.join(MOD, "songs", "execution", "voices-player.ogg"),
                "-i", os.path.join(MOD, "songs", "execution", "voices-opponent.ogg"),
                "-filter_complex", "amix=inputs=2:duration=longest:normalize=0",
                "-c:a", "libvorbis", "-q:a", "5", os.path.join(sd, "Voices.ogg")], check=True)

# the Psych week hides itself from story mode, so Freeplay only
save("data/levels/arbys.json", {
    "version": "1.0.0", "name": "ARBY'S", "visible": False, "songs": [SONG],
    "background": "#1D1345", "props": [], "titleAsset": "storymenu/titles/week1"})
print("ok notes", len(notes), "events", len(events), "locks", locks)
