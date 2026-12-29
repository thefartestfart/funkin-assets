"""Turns the Psych Engine mod "Sonic Party Hard" (one song: Ultra Sonic Blast) into a V-Slice style mod
folder the port's build reads.

usage: python3 -I sph_convert.py <the game's folder (SONICPARTYHARDGAME)> <output folder>

The game is a Psych Engine 0.7 build with its folders renamed: extra/Mod is the mod, flash/shared holds
the engine's own pictures (its HUD, ratings, pause menu). It runs at 1280 x 960 (4:3), so
src/shared/States/Play/SonicPartyHard.luau shows it at 3/4 size between two black bars.

Writes data/songs/ultra-sonic-blast (metadata + chart), data/characters, data/stages/sonicPartyHard,
data/levels/sonicpartyhard, the pictures under images/sph and songs/ultra-sonic-blast (Inst only: the
song has no Voices file, and HQ.ogg isn't read by the game). The mod's scripts (stages/sonic.lua,
data/camera.lua, data/ultra-sonic-blast/*.lua, the custom events) are rewritten by hand in
SonicPartyHard.luau, which reads the chart's SphEvent events.

Names: the characters get an -sph ending.
"""
import json
import os
import re
import shutil
import sys
import xml.etree.ElementTree as ET

GAME, OUT = sys.argv[1], sys.argv[2]
MOD = os.path.join(GAME, "extra", "Mod")
ENGINE = os.path.join(GAME, "flash", "shared", "images")
SONG = "ultra-sonic-blast"
SONG_NAME = "Ultra Sonic Blast"
STAGE = "sonicPartyHard"


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def save(rel, data):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


def copy(src, rel):
    d = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(d), exist_ok=True)
    shutil.copyfile(src, d)


def frames_of(xml_path):
    out = []
    for st in ET.parse(xml_path).getroot().iter("SubTexture"):
        w, h = int(float(st.get("width"))), int(float(st.get("height")))
        out.append((st.get("name", ""), int(float(st.get("frameWidth", w))), int(float(st.get("frameHeight", h)))))
    return out


if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# ------------------------------------------------------------------ pictures
for rel in ("characters/sonicdance", "characters/sonicdancemirror", "characters/motobug", "characters/nada",
            "characters/numbers", "characters/soniccolor", "characters/sonicwhite", "characters/void",
            "sonic/fondogif", "sonic/end", "podoboo", "note_ddr"):
    for ext in (".png", ".xml"):
        copy(os.path.join(MOD, "images", rel + ext), f"images/sph/{rel}{ext}")
for rel in ("theycallme", "skybox2", "montana2", "piso3", "skybox", "montana", "pasto", "clouds", "piso", "rip",
            "fondo flechas"):
    copy(os.path.join(MOD, "images", "sonic", rel + ".png"), f"images/sph/sonic/{rel.replace(' ', '_')}.png")
# the engine's own HUD (the bar with Sonic's face, the bar's fill) and its ratings and numbers
for rel in ("healthBG", "health", "sick", "good", "bad", "shit") + tuple(f"num{i}" for i in range(10)):
    copy(os.path.join(ENGINE, rel + ".png"), f"images/sph/hud/{rel}.png")
# the pause menu
for rel, name in (("pause_assets/pauseBG", "pauseBG"), ("pause_assets/PAUSE text", "pauseText")):
    copy(os.path.join(ENGINE, rel + ".png"), f"images/sph/pause/{name}.png")
for ext in (".png", ".xml"):
    copy(os.path.join(ENGINE, "pause_assets", "sonic" + ext), f"images/sph/pause/sonic{ext}")
# health icons (the song hides them; Freeplay shows the opponent's)
for name in ("sonicdance", "sonicdancemirror"):
    copy(os.path.join(MOD, "images", "icons", f"icon-{name}.png"), f"images/icons/icon-sph{name}.png")
# the sounds its events and the Play Sound event use
for name in ("jump", "badnik"):
    copy(os.path.join(MOD, "sounds", name + ".ogg"), f"sounds/sph/{name}.ogg")

# ------------------------------------------------------------------ characters
# Psych 0.7 draws a frame's corner at position - animation offset + first frame * (1 - scale) / 2: the
# scale is set (and the origin put in the middle) while the sheet's FIRST frame is showing. The port
# draws it at feet - idle frame * scale / 2 (all of it down) + offsets * (1 + scale) - animation
# offset * scale, so the animation offsets go in divided by the scale and the character's offsets
# carry the rest. The stage's positions are Psych's group positions as they are.
CHARS = {
    # id: (Psych json, picture, icon, idle animation's prefix)
    "sonicdance-sph": ("sonicdance", "characters/sonicdance", "sphsonicdance"),
    "sonicdancemirror-sph": ("sonicdancemirror", "characters/sonicdancemirror", "sphsonicdancemirror"),
    "motobug-sph": ("motobug", "characters/motobug", "sphsonicdancemirror"),
    "nothing-sph": ("nothing", "characters/nada", "sphsonicdancemirror"),
    "numbers-sph": ("numbers", "characters/numbers", "sphsonicdancemirror"),
    "sonicwhite-sph": ("sonicwhite", "characters/soniccolor", "sphsonicdance"),
    "sonicwhite2-sph": ("sonicwhite2", "characters/soniccolor", "sphsonicdance"),
    "truewhite2-sph": ("truewhite2", "characters/sonicwhite", "sphsonicdance"),
}
for cid, (psych, img, icon) in CHARS.items():
    c = load(os.path.join(MOD, "characters", psych + ".json"))
    scale = c.get("scale", 1)
    pos = c.get("position", [0, 0])
    frames = frames_of(os.path.join(MOD, "images", img + ".xml"))
    _, fw0, fh0 = frames[0]
    names = {a["anim"]: a for a in c["animations"]}
    first = names.get("idle") or names.get("danceRight") or names.get("danceLeft") or c["animations"][0]
    fwi, fhi = next((w, h) for n, w, h in frames if n.startswith(first["name"]))
    gx = (pos[0] + fw0 * (1 - scale) / 2 + fwi * scale / 2) / (1 + scale)
    gy = (pos[1] + fh0 * (1 - scale) / 2 + fhi * scale) / (1 + scale)
    anims = []
    # Psych only alternates danceLeft and danceRight when both are there (truewhite2 has a stray danceLeft)
    alternates = "danceLeft" in names and "danceRight" in names
    for a in c["animations"]:
        if a["anim"] == "danceLeft" and not alternates:
            continue
        off = a.get("offsets", [0, 0])
        e = {"name": a["anim"], "prefix": a["name"], "offsets": [off[0] / scale, off[1] / scale],
             "frameRate": a.get("fps", 24), "looped": bool(a.get("loop"))}
        if a.get("indices"):
            e["frameIndices"] = a["indices"]
        anims.append(e)
    data = {
        "version": "1.0.0", "name": cid, "holdStyle": "psych", "renderType": "sparrow", "assetPath": f"shared:sph/{img}",
        "scale": scale, "flipX": bool(c.get("flip_x")), "offsets": [gx, gy],
        # (data/camera.lua holds the camera on its own points the whole song)
        "cameraOffsets": [0, 0],
        # Psych's danceEveryNumBeats: 1 for a character that alternates, 2 for one with an idle
        "danceEvery": 1 if alternates else 2,
        "singTime": c.get("sing_duration", 4), "healthIcon": {"id": icon}, "animations": anims}
    save(f"data/characters/{cid}.json", data)

# ------------------------------------------------------------------ the story menu's title
# (the mod's week has no title picture: this writes the mod's name in its own font, as other weeks' are)
def make_title():
    from PIL import Image, ImageDraw, ImageFont
    font = ImageFont.truetype(os.path.join(os.path.dirname(os.path.abspath(__file__)), "fonts", "SUPEB__.TTF"), 64)
    lines = []
    for t in ("SONIC PARTY", "HARD"):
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
    out.save(os.path.join(d, "sonicpartyhard.png"))


make_title()

# ------------------------------------------------------------------ the stage
# stages/sonic.lua, in the order it adds them (all behind the characters); scaleObject updates the
# hitbox, so each picture's corner stays where it was put. fondogif and theycallme start hidden.
st = load(os.path.join(MOD, "stages", "sonic.json"))
PROPS = [("theycallme", -100, 300, 2, 2), ("skybox2", -650, -100, 2, 2), ("montana2", -800, 220, 2.5, 2.5),
         ("piso3", -650, 950, 2, 2.8), ("skybox", -650, -200, 2, 2), ("montana", -650, 420, 2, 2),
         ("pasto", -680, 700, 2, 2), ("clouds", -750, -200, 2, 2), ("piso", -650, 1010, 2, 2.8)]
props = []
for i, (name, x, y, sx, sy) in enumerate(PROPS):
    props.append({"name": name, "assetPath": f"sph/sonic/{name}", "position": [x, y], "scroll": [1, 1],
                  "zIndex": 10 + i, "scale": [sx, sy], "animType": "sparrow", "animations": [],
                  **({"alpha": 0} if name == "theycallme" else {})})
props.append({"name": "fondogif", "assetPath": "sph/sonic/fondogif", "position": [-440, 80], "scroll": [1, 1],
              "zIndex": 30, "scale": [7.4, 7.4], "animType": "sparrow", "alpha": 0,
              "animations": [{"name": "idle", "prefix": "fondogif", "frameRate": 60, "looped": True}],
              "startingAnimation": "idle"})
save(f"data/stages/{STAGE}.json", {
    "version": "1.0.1", "name": "Sonic Party Hard", "cameraZoom": st["defaultZoom"], "props": props,
    # gf.lua: setObjectOrder('gfGroup', getObjectOrder('dadGroup') + 1). Taking the girl out first moves
    # the others down one, so she goes back in after the player: over both Sonics. Psych draws the girl
    # at 0.95 scroll
    "characters": {
        "bf": {"zIndex": 300, "position": st["boyfriend"], "cameraOffsets": [0, 0]},
        "dad": {"zIndex": 200, "position": st["opponent"], "cameraOffsets": [0, 0]},
        "gf": {"zIndex": 350, "position": st["girlfriend"], "cameraOffsets": [0, 0], "scroll": [0.95, 0.95]}}})

# ------------------------------------------------------------------ the chart
chart = load(os.path.join(MOD, "data", SONG, SONG + ".json"))["song"]
bpm = chart["bpm"]
KINDS = {"No Animation": "noanim", "podoboo": "podoboo", "Hey!": "hey"}
SLOTS = {"bf": "boy", "boyfriend": "boy", "dad": "dad", "gf": "girl", "girlfriend": "girl"}
events = []
for t, evs in chart.get("events", []):
    for e in evs:
        name, v1, v2 = e[0], e[1], e[2] if len(e) > 2 else ""
        if name == "Change Character":
            # (the game's own event: the new character is made with the song, so it's ready in time)
            events.append({"t": t, "e": "Change Character", "v": {"target": SLOTS[v1.lower()], "char": v2 + "-sph"}})
        elif name == "Play Animation":
            events.append({"t": t, "e": "PlayAnimation", "v": {"target": SLOTS[v2.lower()], "anim": v1, "force": True}})
        else:
            events.append({"t": t, "e": "SphEvent", "v": {"name": name, "v1": v1, "v2": v2}})
notes = []
t = 0.0
time_changes = [{"t": 0, "bpm": bpm}]
cur_bpm = bpm
for sec in chart["notes"]:
    if sec.get("changeBPM") and sec.get("bpm") and sec["bpm"] != cur_bpm:
        cur_bpm = sec["bpm"]
        time_changes.append({"t": t, "bpm": cur_bpm})
    for n in sec["sectionNotes"]:
        d = int(n[1])
        if d < 0:
            continue
        # (a Psych 0.7 chart: each section's own first four lanes are the side its camera is on)
        player = (d < 4) == bool(sec.get("mustHitSection"))
        e = {"t": n[0], "d": d % 4 + (0 if player else 4)}
        if n[2]:
            e["l"] = n[2]
        kind = n[3] if len(n) > 3 and isinstance(n[3], str) else ""
        if kind:
            e["k"] = KINDS[kind]
        notes.append(e)
    t += (sec.get("sectionBeats") or 4) * 60000 / cur_bpm
notes.sort(key=lambda e: (e["t"], e["d"]))
events.sort(key=lambda e: e["t"])

save(f"data/songs/{SONG}/{SONG}-chart.json", {
    "version": "2.0.0", "scrollSpeed": {"hard": chart.get("speed", 1)}, "events": events,
    "notes": {"hard": notes}, "generatedBy": "sph_convert.py (from the Psych Engine chart)"})
save(f"data/songs/{SONG}/{SONG}-metadata.json", {
    "version": "2.2.0", "songName": SONG_NAME, "artist": "Rodri117", "charter": "Sonic Party Hard",
    "timeFormat": "ms", "timeChanges": time_changes,
    "playData": {"songVariations": [], "difficulties": ["hard"],
                 "characters": {"player": "sonicdance-sph", "opponent": "sonicdancemirror-sph",
                                "girlfriend": "motobug-sph", "playerVocals": [], "opponentVocals": []},
                 "stage": STAGE, "noteStyle": "sph", "ratings": {"hard": 0},
                 "previewStart": 0, "previewEnd": 15000}})

sd = os.path.join(OUT, "songs", SONG)
os.makedirs(sd, exist_ok=True)
shutil.copyfile(os.path.join(MOD, "songs", SONG, "Inst.ogg"), os.path.join(sd, "Inst.ogg"))

# weeks/usb.json: in story mode and Freeplay. Its story menu picture (storymenu/usb) isn't in the mod,
# so the title is the song pack's name; the menu characters are Psych's defaults (dad, bf, gf)
save("data/levels/sonicpartyhard.json", {
    "version": "1.0.0", "name": "SONIC PARTY HARD", "visible": True, "songs": [SONG],
    "background": "#9271FD", "titleAsset": "storymenu/titles/sonicpartyhard",
    "props": [
        {"assetPath": "storymenu/props/dad", "scale": 1.0, "offsets": [100, 60],
         "animations": [{"name": "idle", "prefix": "idle0", "frameRate": 24}]},
        {"assetPath": "storymenu/props/boy", "scale": 1.0, "offsets": [150, 80],
         "animations": [{"name": "idle", "prefix": "idle0", "frameRate": 24},
                        {"name": "confirm", "prefix": "confirm0", "frameRate": 24}]},
        {"assetPath": "storymenu/props/girl", "scale": 1.0, "offsets": [200, 80],
         "animations": [{"name": "danceLeft", "prefix": "idle0",
                         "frameIndices": [30, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14]},
                        {"name": "danceRight", "prefix": "idle0",
                         "frameIndices": [15, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29]}]}]})
print("ok notes", len(notes), "events", len(events), "kinds",
      {k: sum(1 for n in notes if n.get("k") == k) for k in KINDS.values()})
