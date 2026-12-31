"""Turns the Codename Engine mod "green exe" (two of its songs: Green Sun and Green Sun (Luis Mix)) into a
V-Slice style mod folder the port's build reads. Stephano asked for these two only: Final Showdown and
Faker (Faker Mix) stay out.

usage: python3 -I gexe_convert.py <the mod's folder ("green exe")> <output folder>

Writes data/songs/<song> (metadata + chart), data/characters, data/stages/greenSunGexe, data/levels/gexe,
the pictures under images/gexe and songs/<song> (Inst + the two voices mixed into one Voices file). The
mod's scripts (songs/<song>/scripts/cameraTest.hx, Change Stage.hx, data/events/*.hx, the anim-freezing
song script) are rewritten by hand in src/shared/States/Play/GreenExe.luau, which reads the chart's
GexeEvent events.

Codename Engine places a character at its stage spot plus the character's own x/y (globalOffset); its
scale is set before its frames, so it is drawn scaled around the first frame's middle. Change Character (data/events/Change Character.hx) puts the new character
where the old one was, and Change Stage.hx then moves every character to the new stage's spot without
the character's own x/y. So each character here is built for the spot it is used at: STAGE_SPOTS holds
the port stage's spots (the first stage's) and each character's offsets carry the difference.

Names: characters get a -gexe ending; girlfriend -> girl, bf -> boy; the sheet whose file name swears is
renamed greenker-miss.
"""
import json
import os
import shutil
import subprocess
import sys
import xml.etree.ElementTree as ET

from PIL import Image

MOD, OUT = sys.argv[1], sys.argv[2]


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


def fnum(v, d=0.0):
    return float(v) if v not in (None, "") else d


if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# ------------------------------------------------------------------ stages
STAGE = "greenSunGexe"


def stage_xml(name):
    return ET.parse(os.path.join(MOD, "data", "stages", name + ".xml")).getroot()


retro, sun = stage_xml("greensunretro"), stage_xml("green sun")


def spots(root):
    return {n.tag: (fnum(n.get("x")), fnum(n.get("y"))) for n in root if n.tag in ("dad", "boyfriend", "girlfriend")}


RETRO_SPOTS, SUN_SPOTS = spots(retro), spots(sun)
STAGE_SPOTS = RETRO_SPOTS  # the port stage's spots: the songs start on greensunretro

props = []
FOLDERS = {"greensunretro": "greensunnew", "green sun": "exampleStage"}


def add_props(root, set_name, base_z, hidden):
    folder = FOLDERS[root.get("name")]
    seen_chars = False
    z = base_z
    for n in root:
        if n.tag in ("dad", "boyfriend", "girlfriend"):
            seen_chars = True
            continue
        if n.tag != "sprite":
            continue
        img = n.get("sprite")
        rel = f"images/gexe/stages/{set_name}/{img}.png"
        if not os.path.exists(os.path.join(OUT, rel)):
            copy(os.path.join(MOD, "images", "stages", folder, img + ".png"), rel)
        sc = fnum(n.get("scale"), 1)
        sx, sy = fnum(n.get("scalex"), sc), fnum(n.get("scaley"), sc)
        sr = fnum(n.get("scroll"), 1)
        rx, ry = fnum(n.get("scrollx"), sr), fnum(n.get("scrolly"), sr)
        z += 1
        # Codename's XMLUtil only calls updateHitbox when the node asks for it, so a scaled sprite is
        # drawn around its middle: its corner moves by size * (1 - scale) / 2
        iw, ih = Image.open(os.path.join(OUT, rel)).size
        if n.get("updateHitbox") == "true":
            dx = dy = 0
        else:
            dx, dy = iw * (1 - sx) / 2, ih * (1 - sy) / 2
        p = {"name": f"{set_name}_{n.get('name')}", "assetPath": f"gexe/stages/{set_name}/{img}",
             "position": [fnum(n.get("x")) + dx, fnum(n.get("y")) + dy], "scroll": [rx, ry],
             # (sprites after the characters in the stage file are drawn in front of them)
             "zIndex": z + (1000 if seen_chars else 0), "scale": [sx, sy], "animType": "sparrow",
             "animations": [], "alpha": 0 if hidden else fnum(n.get("alpha"), 1)}
        if n.get("angle"):
            p["angle"] = fnum(n.get("angle"))
        props.append(p)
        # the real alpha, for when the script shows this set (GreenExe.luau reads gexeAlpha)
        p["gexeAlpha"] = fnum(n.get("alpha"), 1)
        if n.get("zoomfactor") is not None:
            p["gexeZoomFactor"] = fnum(n.get("zoomfactor"), 1)


add_props(retro, "retro", 10, False)
add_props(sun, "sun", 40, True)
save(f"data/stages/{STAGE}.json", {
    "version": "1.0.1", "name": "Green Sun", "cameraZoom": fnum(retro.get("zoom"), 1), "props": props,
    "gexeSunZoom": fnum(sun.get("zoom"), 1),
    "characters": {
        "bf": {"zIndex": 300, "position": list(RETRO_SPOTS["boyfriend"]), "cameraOffsets": [0, 0]},
        "dad": {"zIndex": 200, "position": list(RETRO_SPOTS["dad"]), "cameraOffsets": [0, 0]},
        "gf": {"zIndex": 100, "position": list(RETRO_SPOTS["girlfriend"]), "cameraOffsets": [0, 0]}}})

# ------------------------------------------------------------------ characters
SHEET_RENAMES = {"greenker-but-i-forgot-to-add-this-fucking-pose": "greenker-miss"}
SLOT_OF = {"dad": "dad", "boyfriend": "boyfriend", "girlfriend": "girlfriend"}
# id: (Codename character, stage slot, where it stands: "own" = stage spot + its own x/y on greensunretro,
#      ("as", other) = where the character it replaces stood, "sun" = green sun's spot with no x/y)
CHARS = {
    "green-exe-gexe": ("green exe", "dad", "own"),
    "green-exe-trans-gexe": ("green exe transgender", "dad", ("as", "green exe")),
    "green-exe-tall-gexe": ("Green Exe Tall", "dad", "sun"),
    "green-exe-obituary-gexe": ("green exe obituary", "dad", "sun"),
    "greenker-miss-gexe": ("greenker miss", "dad", ("as", "green exe")),
    "greenfriend-gexe": ("greenfriend", "boyfriend", "own"),
    "greenfriend-2-gexe": ("greenfriend 2", "boyfriend", "sun"),
    "luis-gexe": ("luis", "boyfriend", "own"),
    "girldrums-gexe": ("girldrums", "girlfriend", "own"),
    # "green-girl-2-gexe" (green girlfriend 2) is left out: the user asked for no Girl in the sun part
    "tailsgf-gexe": ("tailsgf", "girlfriend", "own"),
}
# Characters that need a white copy of their sheet for the colored silhouettes of
# "Bad Apple Event If It Was Good" (black ones are just the picture tinted black)
SILHOUETTES = {"greenfriend-gexe", "green-exe-gexe", "luis-gexe"}


def char_xml(name):
    return ET.parse(os.path.join(MOD, "data", "characters", name + ".xml")).getroot()


ICONS = {}
camera_points = {}
for cid, (cname, slot, where) in CHARS.items():
    r = char_xml(cname)
    sheet = r.get("sprite") or cname
    out_sheet = SHEET_RENAMES.get(sheet, sheet).replace(" ", "-")
    for ext in (".png", ".xml"):
        rel = f"images/gexe/characters/{out_sheet}{ext}"
        if not os.path.exists(os.path.join(OUT, rel)):
            copy(os.path.join(MOD, "images", "characters", sheet + ext), rel)
    scale = fnum(r.get("scale"), 1)
    # Character.playAnim sets offset to -x/-y of the character's own x/y (globalOffset), so the
    # character's own x/y always counts, also after Change Character (which only copies the old
    # character's x/y) and Change Stage (which only sets x/y to the new stage's spot)
    own = (fnum(r.get("x")), fnum(r.get("y")))
    if where == "sun":
        sx, sy = SUN_SPOTS[slot]
        bx, by = STAGE_SPOTS[slot]
        go = (sx - bx + own[0], sy - by + own[1])
    else:
        go = own
    bx, by = STAGE_SPOTS[slot]
    px, py = bx + go[0], by + go[1]  # the sprite's corner (x, y) in the world
    frames = frames_of(os.path.join(MOD, "images", "characters", sheet + ".xml"))
    _, fw0, fh0 = frames[0]
    anims = []
    names = {}
    for a in r.findall("anim"):
        prefix = a.get("anim")
        if not prefix:
            continue
        names[a.get("name")] = prefix
        e = {"name": a.get("name"), "prefix": prefix,
             # Codename's flixel applies frameOffset before the scale (cne-flixel drawFrameComplex), the
             # same as the port's animation offsets, so they go in as they are (Psych's go in / scale)
             "offsets": [fnum(a.get("x")), fnum(a.get("y"))],
             "frameRate": fnum(a.get("fps"), 24), "looped": a.get("loop") == "true"}
        if a.get("indices"):
            e["frameIndices"] = [int(i) for i in a.get("indices").split(",")]
        anims.append(e)
    first = names.get("idle") or names.get("danceLeft") or names.get("danceRight") or anims[0]["prefix"]
    fwi, fhi = next(((w, h) for n, w, h in frames if n.startswith(first)), (fw0, fh0))
    # the same drawing as Psych's (the corner at position - animation offset + first frame * (1 - scale) / 2)
    # in the port's terms; see sph_convert.py
    gx = (px + fw0 * (1 - scale) / 2 + fwi * scale / 2) / (1 + scale) - bx / (1 + scale)
    gy = (py + fh0 * (1 - scale) / 2 + fhi * scale) / (1 + scale) - by / (1 + scale)
    alternates = "danceLeft" in names and "danceRight" in names
    icon = r.get("icon") or cname
    icon_id = "gexe" + icon.replace(" ", "")
    ICONS[icon_id] = icon
    data = {
        "version": "1.0.0", "name": cid, "holdStyle": "codename", "renderType": "sparrow", "assetPath": f"shared:gexe/characters/{out_sheet}",
        "scale": scale, "flipX": r.get("flipX") == "true", "offsets": [gx, gy], "cameraOffsets": [0, 0],
        "danceEvery": 1 if alternates else 2, "singTime": fnum(r.get("holdTime"), 4),
        "healthIcon": {"id": icon_id}, "animations": anims,
        # Codename's getCameraPosition: the hitbox's middle + (150 for the opponent, -100 for the player,
        # x) and -100 (y) + the character's camx/camy. GreenExe.luau points the camera there.
        # The hitbox: the frames are set after the scale's updateHitbox, so it is the first frame's
        # unscaled size (Flixel's resetSizeFromFrame)
        "gexeCamera": [px + fw0 / 2 + (-100 if slot == "boyfriend" else 150) + fnum(r.get("camx")),
                       py + fh0 / 2 - 100 + fnum(r.get("camy"))],
        "gexeColor": r.get("color", "#FFFFFF")}
    save(f"data/characters/{cid}.json", data)
    camera_points[cid] = data["gexeCamera"]
    if cid in SILHOUETTES:
        sil = dict(data)
        sil["name"] = cid + "-silhouette"
        sil["assetPath"] = f"shared:gexe/characters/{out_sheet}-white"
        save(f"data/characters/{cid}-silhouette.json", sil)
        from PIL import Image
        im = Image.open(os.path.join(MOD, "images", "characters", sheet + ".png")).convert("RGBA")
        white = Image.new("RGBA", im.size, (255, 255, 255, 0))
        white.putalpha(im.getchannel("A"))
        white.save(os.path.join(OUT, f"images/gexe/characters/{out_sheet}-white.png"))
        shutil.copyfile(os.path.join(MOD, "images", "characters", sheet + ".xml"),
                        os.path.join(OUT, f"images/gexe/characters/{out_sheet}-white.xml"))

for icon_id, icon in ICONS.items():
    src = os.path.join(MOD, "images", "icons", icon + ".png")
    if os.path.exists(src):
        copy(src, f"images/icons/icon-{icon_id}.png")

# ------------------------------------------------------------------ charts
SONGS = {
    "green-sun": ("Green Sun", "greenfriend-gexe", "girldrums-gexe"),
    "green-sun-luis": ("Green Sun (Luis Mix)", "luis-gexe", "tailsgf-gexe"),
}
CHAR_IDS = {v[0]: k for k, v in CHARS.items()}
KINDS = {"Alt Anim Note": "altAnim", "No Anim Note": "noanim", "Miss Note": "gexemiss", "gexe": "gexe"}
for song, (title, player, girl) in SONGS.items():
    sd_in = os.path.join(MOD, "songs", song)
    meta = load(os.path.join(sd_in, "meta.json"))
    chart = load(os.path.join(sd_in, "charts", "normal.json"))
    ntypes = chart.get("noteTypes", [])
    notes, events = [], []
    for i, sl in enumerate(chart["strumLines"]):
        for n in sl["notes"]:
            kind = ntypes[n["type"] - 1] if n.get("type") else ""
            if sl["type"] == 2:
                # the girl's strum line is hidden: she sings its notes (GreenExe.luau)
                events.append({"t": n["time"], "e": "GexeEvent", "v": {"name": "GirlSing", "d": n["id"] % 4,
                                                                      "l": n.get("sLen", 0)}})
                continue
            e = {"t": n["time"], "d": n["id"] % 4 + (0 if sl["type"] == 1 else 4)}
            if n.get("sLen"):
                e["l"] = n["sLen"]
            if kind:
                e["k"] = KINDS[kind]
            notes.append(e)
    bpm = meta["bpm"]
    time_changes = [{"t": 0, "bpm": bpm}]
    # Codename adds the song's events.json (events shared by every difficulty) to the chart's own
    all_events = list(chart["events"])
    if os.path.exists(os.path.join(sd_in, "events.json")):
        all_events += load(os.path.join(sd_in, "events.json")).get("events", [])
    all_events.sort(key=lambda e: e["time"])
    for ev in all_events:
        name, p = ev["name"], ev["params"]
        if name == "Change Character":
            cid = CHAR_IDS.get(p[1])
            if cid is None:
                continue
            slot = {0: "dad", 1: "boy", 2: "girl"}[p[0]]
            # (the port's own Change Character event: the new character is made with the song)
            events.append({"t": ev["time"], "e": "Change Character", "v": {"target": slot, "char": cid}})
        elif name == "Play Animation":
            slot = {0: "dad", 1: "boy", 2: "girl"}[p[0]]
            events.append({"t": ev["time"], "e": "PlayAnimation", "v": {"target": slot, "anim": p[1],
                                                                       "force": bool(p[2])}})
        elif name == "BPM Change":
            time_changes.append({"t": ev["time"], "bpm": p[0]})
        elif name == "Continuous BPM Change":
            # (Codename eases the tempo from the current one to p[0] over p[1] steps; the port's conductor
            # takes one change per step on the way)
            cur = time_changes[-1]["bpm"]
            t = ev["time"]
            steps = int(p[1])
            for s in range(steps):
                b = cur + (p[0] - cur) * (s + 0.5) / steps
                time_changes.append({"t": t, "bpm": round(b, 4)})
                t += 15000 / b
            time_changes.append({"t": t, "bpm": p[0]})
        elif name == "Camera Movement":
            # cameraTest.hx means to start each move half its glide early (triggerEarly), but the mod's
            # gameplay video shows it doesn't happen: at 1:26 the camera is already on Green Exe Tall,
            # who only comes in at 85502, and the move to him is the chart's event at 85890 (moved early
            # it would have gone to the character before him). So the moves keep their own times.
            events.append({"t": ev["time"], "e": "GexeEvent", "v": {"name": name, "p": p}})
        else:
            events.append({"t": ev["time"], "e": "GexeEvent", "v": {"name": name, "p": p}})
    time_changes.sort(key=lambda c: c["t"])
    notes.sort(key=lambda e: (e["t"], e["d"]))
    events.sort(key=lambda e: e["t"])
    opp = CHAR_IDS[chart["strumLines"][0]["characters"][0]]
    save(f"data/songs/{song}/{song}-chart.json", {
        "version": "2.0.0", "scrollSpeed": {"normal": chart.get("scrollSpeed", 1)}, "events": events,
        "notes": {"normal": notes}, "generatedBy": "gexe_convert.py (from the Codename Engine chart)"})
    save(f"data/songs/{song}/{song}-metadata.json", {
        "version": "2.2.0", "songName": title, "artist": "green exe mod", "charter": "green exe mod",
        "timeFormat": "ms", "timeChanges": time_changes,
        "playData": {"songVariations": [], "difficulties": ["normal"],
                     "characters": {"player": player, "opponent": opp, "girlfriend": girl,
                                    "playerVocals": [player], "opponentVocals": [opp]},
                     "stage": STAGE, "noteStyle": "funkin", "ratings": {"normal": 0},
                     "previewStart": 0, "previewEnd": 15000}})
    sd = os.path.join(OUT, "songs", song)
    os.makedirs(sd, exist_ok=True)
    shutil.copyfile(os.path.join(sd_in, "song", "inst.ogg"), os.path.join(sd, "Inst.ogg"))
    subprocess.run(["ffmpeg", "-v", "error", "-y",
                    "-i", os.path.join(sd_in, "song", "Voices-bf.ogg"),
                    "-i", os.path.join(sd_in, "song", "Voices-exe.ogg"),
                    "-filter_complex", "amix=inputs=2:duration=longest:normalize=0",
                    "-c:a", "libvorbis", "-q:a", "5", os.path.join(sd, "Voices.ogg")], check=True)
    print(song, "notes", len(notes), "events", len(events), "timeChanges", len(time_changes))

# the sound the Miss Note plays (not used by these two songs' charts, kept for the note kind)
# the mod has no week of its own (data/weeks only holds the example): Freeplay only
save("data/levels/gexe.json", {
    "version": "1.0.0", "name": "GREEN EXE", "visible": False, "songs": list(SONGS),
    "background": "#00CC00", "props": [], "titleAsset": "storymenu/titles/week1"})
save("gexe_camera_points.json", camera_points)
print("ok")
