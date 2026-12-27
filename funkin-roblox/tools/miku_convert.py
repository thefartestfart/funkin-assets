"""Turns the Kade Engine "Friday Night Funkin' Miku Mod" (v2, miku_fnf_21_mod) into a V-Slice style mod
folder the port's build reads.

usage: python3 -I miku_convert.py <mod assets folder> <grey-legs folder> <output folder>

The mod's code is compiled, so the numbers here (stage layers, character offsets, positions, camera,
icons) were read out of the mod's own executable (Friday Night Funkin Miku Mod.exe):
  stages      PlayState.create   (layers: position, scroll factor, size x1.1, camera zoom 0.8)
  characters  Character.new      (animations, frame indices, addOffset values; bf-voca and gf from
                                  their Offsets.txt files)
  positions   PlayState.create   (gf 400,130 / dad 100,100 / bf 770,450, then per stage moves)
  icons       HealthIcon         (cells of iconGrid.png)
"""
import json
import os
import shutil
import sys
import xml.etree.ElementTree as ET

from PIL import Image

SRC, GREY, OUT = sys.argv[1], sys.argv[2], sys.argv[3]
SH = os.path.join(SRC, "shared", "images")


def load(p):
    with open(p, encoding="utf-8-sig") as f:
        return json.load(f)


def save(rel, data):
    p = os.path.join(OUT, rel)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", encoding="utf-8") as f:
        json.dump(data, f, indent=1)


def frames(xml_path):
    out = []
    for st in ET.parse(xml_path).getroot().iter("SubTexture"):
        g = lambda k, d=0: int(float(st.get(k, d)))
        w, h = g("width"), g("height")
        out.append((st.get("name"), g("x"), g("y"), w, h, g("frameX"), g("frameY"),
                    g("frameWidth", w) or w, g("frameHeight", h) or h))
    return out


def prefix_frames(xml_path, prefix):
    fs = [f for f in frames(xml_path) if f[0].startswith(prefix) and f[0][len(prefix):].isdigit()]
    if not fs:
        fs = [f for f in frames(xml_path) if f[0].startswith(prefix)]
    fs.sort(key=lambda f: f[0])
    return fs


def idle_box(xml_path, prefix, index=0):
    """frameWidth, frameHeight of the frame a character first shows (its dance/idle)"""
    fs = prefix_frames(xml_path, prefix)
    f = fs[index]
    return f[7], f[8]


def first_box(xml_path):
    """Flixel's hitbox for a Kade character: the size of the atlas's first frame (set when the frames load,
    never updated), which is what getMidpoint, and so the camera, goes by"""
    import xml.etree.ElementTree as ET
    st = ET.parse(xml_path).getroot().find("SubTexture")
    a = st.attrib
    return float(a.get("frameWidth", a["width"])), float(a.get("frameHeight", a["height"]))


def cam_fix(cid, xml_path):
    """camera offsets that move the port's focus (its idle frame's middle) to the exe's (the first frame's middle)"""
    fw, fh = first_box(xml_path)
    w, h = BOX[cid]
    return [(fw - w) / 2, (fh - h) / 2]


if os.path.isdir(OUT):
    shutil.rmtree(OUT)
os.makedirs(OUT)

# ------------------------------------------------------------------ pictures
IMG_OUT = os.path.join(OUT, "images", "miku")
copies = {
    "characters/ev_miku_assets": "characters/ev_miku_assets",
    "characters/voca_miku": "characters/voca_miku",
    "characters/voca_bf": "characters/voca_bf",
    "characters/tricky_miku_assets": "characters/tricky_miku_assets",
    "expo/carol_speaker": "characters/carol_speaker",
    "expo/gf_miku": "characters/gf_miku",
    "expo/voca/voca_gf": "characters/voca_gf",
    # (no NOTE_assets: the Miku songs use the default note skin, at the user's word, 2026-12-27)
}
for rel in ["nightsky", "backlight", "concerttop", "stadiumback", "speakers", "mainstage", "crowdbump",
            "spotlightdance", "chance/focus_light", "chance/blacksocool", "chance/Perfect",
            "Songs/songstart", "voca/nightsky", "voca/backlight", "voca/concerttop", "voca/stadiumback",
            "voca/speakers", "voca/mainstage", "voca/crowd", "voca/hell"]:
    copies["expo/" + rel] = "stage/" + rel
copies["concert/bunch_of_simps"] = "stage/bunch_of_simps"
for src_rel, dst_rel in copies.items():
    for ext in (".png", ".xml"):
        s = os.path.join(SH, src_rel + ext)
        if not os.path.isfile(s):
            continue
        d = os.path.join(IMG_OUT, dst_rel + ext)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copyfile(s, d)
# Girl's legs: Stephano's grey-legs edits replace the mod's originals (same size and layout)
# (GF_assets is Chug's Girl, out for now) shutil.copyfile(os.path.join(GREY, "GF_assets.png"), os.path.join(IMG_OUT, "characters", "GF_assets.png"))
shutil.copyfile(os.path.join(GREY, "gf_miku.png"), os.path.join(IMG_OUT, "characters", "gf_miku.png"))

CH = os.path.join(IMG_OUT, "characters")

# ------------------------------------------------------------------ health icons (iconGrid.png, 150px cells)
grid = Image.open(os.path.join(SRC, "images", "iconGrid.png")).convert("RGBA")


def cell(i):
    return grid.crop(((i % 10) * 150, (i // 10) * 150, (i % 10) * 150 + 150, (i // 10) * 150 + 150))


ICONS = {"mikuev": (10, 11), "mikumad": (24, 25), "mikucarol": (27, 27), "mikutricky": (28, 29)}
for icon_id, (a, b) in ICONS.items():
    sheet = Image.new("RGBA", (300, 150))
    sheet.paste(cell(a), (0, 0))
    sheet.paste(cell(b), (150, 0))
    d = os.path.join(OUT, "images", "icons", f"icon-{icon_id}.png")
    os.makedirs(os.path.dirname(d), exist_ok=True)
    sheet.save(d)

# ------------------------------------------------------------------ characters
DANCE_L = [31] + list(range(0, 15))
DANCE_R = list(range(15, 31))
GF_L = list(range(0, 15))  # Kade asks for [30, 0..14]; the sheets have frames 0-29, so 30 is skipped
GF_R = list(range(15, 30))


def anim(name, prefix, offsets=(0, 0), fps=24, looped=False, indices=None):
    e = {"name": name, "prefix": prefix, "offsets": list(offsets), "frameRate": fps, "looped": looped}
    if indices is not None:
        e["frameIndices"] = indices
    return e


def offsets_file(name):
    out = {}
    p = os.path.join(SH, "characters", name + "Offsets.txt")
    for line in open(p, encoding="utf-8"):
        parts = line.split()
        if len(parts) == 3:
            out[parts[0]] = (int(parts[1]), int(parts[2]))
    return out


# Miku (ev_miku_assets): Character.new "miku"; addOffset(name, x, y)
MIKU_OFF = {"hey": (53, 7), "singUP": (19, 51), "singDOWN": (11, 0), "singUPmiss": (19, 51),
            "singDOWNmiss": (11, 0), "singRIGHT": (-51, 1), "singLEFT": (41, -1), "singRIGHTmiss": (-53, 0),
            "singLEFTmiss": (42, -1)}


def miku_anims(player=False):
    pre = {"singUP": "Miku Sing Note UP0", "singDOWN": "Miku Sing Note DOWN0", "singLEFT": "Miku Sing Note LEFT0",
           "singRIGHT": "Miku Sing Note RIGHT0", "singUPmiss": "Miku Sing Note UP MISS",
           "singDOWNmiss": "Miku Sing Note DOWN MISS", "singLEFTmiss": "Miku Sing Note LEFT MISS",
           "singRIGHTmiss": "Miku Sing Note RIGHT MISS"}
    if player:
        # Kade's Character: a player that isn't bf is flipped and its LEFT/RIGHT frames swapped;
        # the offsets stay with the animation names
        for a, b in (("singLEFT", "singRIGHT"), ("singLEFTmiss", "singRIGHTmiss")):
            pre[a], pre[b] = pre[b], pre[a]
    out = [anim("danceLeft", "Miku idle dance", indices=DANCE_L), anim("danceRight", "Miku idle dance", indices=DANCE_R)]
    for n, p in pre.items():
        out.append(anim(n, p, MIKU_OFF.get(n, (0, 0))))
    out.append(anim("hey", "miku hey", MIKU_OFF["hey"]))
    out.append(anim("firstDeath", "firstDeath"))
    out.append(anim("deathLoop", "deathLoop", looped=True))
    out.append(anim("deathConfirm", "deathConfirm"))
    return out


CHARS = {}
CHARS["miku"] = dict(asset="ev_miku_assets", icon="mikuev", anims=miku_anims(), flip=False, idle=("Miku idle dance", 31))
# flip=False: the game turns every character in the player's slot around (as it does Boy), so this
# shows flipped there, facing Tricky, like the exe's flipped player and the Tutorial video
CHARS["miku-playable"] = dict(asset="ev_miku_assets", icon="mikuev", anims=miku_anims(True), flip=False,
                              idle=("Miku idle dance", 31))
mad_off = {"singUP": (1, 0), "singRIGHT": (-23, 0), "singLEFT": (38, 0), "singDOWN": (11, 0), "singUP-alt": (10, 0),
           "singRIGHT-alt": (-22, 0), "singLEFT-alt": (44, 0), "singDOWN-alt": (11, 0)}
CHARS["miku-mad"] = dict(asset="ev_miku_mad", icon="mikumad", flip=False, idle=("Miku idle dance", 0), anims=[
    anim("idle", "Miku idle dance"),
    anim("singUP", "Miku Sing Note UP", mad_off["singUP"]), anim("singDOWN", "Miku Sing Note DOWN", mad_off["singDOWN"]),
    anim("singLEFT", "Miku Sing Note LEFT", mad_off["singLEFT"]), anim("singRIGHT", "Miku Sing Note RIGHT", mad_off["singRIGHT"]),
    anim("singUP-alt", "Miku Scream Sing Note UP", mad_off["singUP-alt"]),
    anim("singDOWN-alt", "Miku Scream Sing Note DOWN", mad_off["singDOWN-alt"]),
    anim("singLEFT-alt", "Miku Scream Sing Note LEFT", mad_off["singLEFT-alt"]),
    anim("singRIGHT-alt", "Miku Scream Sing Note RIGHT", mad_off["singRIGHT-alt"])])
voca_off = {"singUP": (19, 51), "singDOWN": (11, 0), "singRIGHT": (-51, 1), "singLEFT": (41, -1)}
CHARS["miku-voca"] = dict(asset="voca_miku", icon="mikuev", flip=False, idle=("Miku idle dance", 31), anims=[
    anim("danceLeft", "Miku idle dance", indices=DANCE_L), anim("danceRight", "Miku idle dance", indices=DANCE_R),
    anim("singUP", "Miku Sing Note UP0", voca_off["singUP"]), anim("singDOWN", "Miku Sing Note DOWN0", voca_off["singDOWN"]),
    anim("singLEFT", "Miku Sing Note LEFT0", voca_off["singLEFT"]), anim("singRIGHT", "Miku Sing Note RIGHT0", voca_off["singRIGHT"])])
bo = offsets_file("bf-voca")
CHARS["bf-voca"] = dict(asset="voca_bf", icon="bf", flip=True, idle=("BF idle dance", 0), anims=[
    anim("idle", "BF idle dance", bo["idle"]),
    anim("singUP", "BF NOTE UP0", bo["singUP"]), anim("singLEFT", "BF NOTE LEFT0", bo["singLEFT"]),
    anim("singRIGHT", "BF NOTE RIGHT0", bo["singRIGHT"]), anim("singDOWN", "BF NOTE DOWN0", bo["singDOWN"]),
    anim("singUPmiss", "BF NOTE UP MISS", bo["singUPmiss"]), anim("singLEFTmiss", "BF NOTE LEFT MISS", bo["singLEFTmiss"]),
    anim("singRIGHTmiss", "BF NOTE RIGHT MISS", bo["singRIGHTmiss"]), anim("singDOWNmiss", "BF NOTE DOWN MISS", bo["singDOWNmiss"]),
    # no death animations: the mod's GameOverSubstate swaps bf-voca for the plain bf when it dies
    ])
tr = {"singUP": (108, 24), "singRIGHT": (44, -64), "singLEFT": (226, 30), "singDOWN": (73, -47)}
CHARS["miku-tricky"] = dict(asset="tricky_miku_assets", icon="mikutricky", flip=False, idle=("Idle", 0), anims=[
    anim("idle", "Idle"), anim("singUP", "Sing Up", tr["singUP"]), anim("singRIGHT", "Sing Right", tr["singRIGHT"]),
    anim("singDOWN", "Sing Down", tr["singDOWN"]), anim("singLEFT", "Sing Left", tr["singLEFT"])])


def speaker_gf(asset, icon="gf", cheer=False):
    a = [anim("danceLeft", "GF Dancing Beat", indices=GF_L), anim("danceRight", "GF Dancing Beat", indices=GF_R),
         anim("sad", "gf sad", (-2, -2), indices=list(range(0, 13)))]
    if cheer:
        a.append(anim("cheer", "GF Cheer"))
    return dict(asset=asset, icon=icon, flip=False, idle=("GF Dancing Beat", 0), anims=a, gf=True)


CHARS["miku-carol"] = speaker_gf("carol_speaker", "mikucarol", cheer=True)
CHARS["miku-gf-expo"] = speaker_gf("gf_miku")
CHARS["miku-gf-voca"] = speaker_gf("voca_gf")
go = offsets_file("gf")
CHARS["miku-gf"] = dict(asset="GF_assets", icon="gf", flip=False, idle=("GF Dancing Beat", 0), gf=True, anims=[
    anim("cheer", "GF Cheer", go["cheer"]), anim("singLEFT", "GF left note", go["singLEFT"]),
    anim("singRIGHT", "GF Right Note", go["singRIGHT"]), anim("singUP", "GF Up Note", go["singUP"]),
    anim("singDOWN", "GF Down Note", go["singDOWN"]),
    anim("sad", "gf sad", go["sad"], indices=list(range(0, 13))),
    anim("danceLeft", "GF Dancing Beat", go["danceLeft"], indices=GF_L),
    anim("danceRight", "GF Dancing Beat", go["danceRight"], indices=GF_R),
    anim("hairBlow", "GF Dancing Beat Hair blowing", go["hairBlow"], indices=[0, 1, 2, 3]),
    anim("hairFall", "GF Dancing Beat Hair Landing", go["hairFall"], indices=list(range(0, 12))),
    anim("scared", "GF FEAR", go["scared"], looped=True)])

BOX = {}
# (Chug is out for now, 2026-12-27: its Miku and its Girl went with it)
for cid in ("miku-mad", "miku-gf"):
    CHARS.pop(cid)

for cid, c in CHARS.items():
    xmlp = os.path.join(CH, c["asset"] + ".xml")
    BOX[cid] = idle_box(xmlp, c["idle"][0], c["idle"][1])
    save(f"data/characters/{cid}.json", {
        "version": "1.0.0", "name": cid, "renderType": "sparrow",
        "assetPath": f"shared:miku/characters/{c['asset']}", "scale": 1, "flipX": c["flip"],
        "offsets": [0, 0], "cameraOffsets": cam_fix(cid, xmlp), "singTime": 4 if not cid.startswith("bf") else 8,
        "danceEvery": 1, "healthIcon": {"id": c["icon"]}, "animations": c["anims"]})
# the port's bf (same Kade sprite): its idle box, for its feet
BOX["bf"] = idle_box(os.path.join(SH, "characters", "BOYFRIEND.xml"), "BF idle dance", 0)

# (the mod's own note style is not ported: the Miku songs use the default one, at the user's word, 2026-12-27)
if False:
    # ------------------------------------------------------------------ note style (the mod's NOTE_assets)
    nx = os.path.join(IMG_OUT, "NOTE_assets.xml")
    npng = os.path.join(IMG_OUT, "NOTE_assets.png")


    def first_frame(prefix):
        fs = prefix_frames(nx, prefix)
        return fs[0]


    def frame_image(f):
        name, x, y, w, h, fx, fy, fw, fh = f
        im = Image.open(npng).convert("RGBA")
        out = Image.new("RGBA", (fw, fh))
        out.paste(im.crop((x, y, x + w, y + h)), (-fx, -fy))
        return out


    HOLD = [("purple hold", "purple tail"), ("blue hold", "blue tail"), ("green hold", "green tail"), ("red hold", "red tail")]
    parts = [frame_image(first_frame(p)) for pair in HOLD for p in pair]
    cw = max(p.width for p in parts)
    chh = max(p.height for p in parts)
    hold = Image.new("RGBA", (cw * 8, chh))
    for i, p in enumerate(parts):
        hold.paste(p.resize((cw, chh)), (i * cw, 0))
    hold.save(os.path.join(IMG_OUT, "NOTE_hold_assets.png"))
    save("data/notestyles/miku.json", {
        "version": "1.1.0", "name": "Miku", "author": "Miku Mod", "fallback": "funkin",
        "assets": {
            "note": {"assetPath": "miku/NOTE_assets", "scale": 0.7,
                     "data": {"left": {"prefix": "purple alone"}, "down": {"prefix": "blue alone"},
                              "up": {"prefix": "green alone"}, "right": {"prefix": "red alone"}}},
            "noteStrumline": {"assetPath": "miku/NOTE_assets", "scale": 0.7, "offsets": [0, 0], "data": {
                **{f"{d}Static": {"prefix": f"arrow{d.upper()}"} for d in ("left", "down", "up", "right")},
                **{f"{d}Press": {"prefix": f"{d} press"} for d in ("left", "down", "up", "right")},
                **{f"{d}Confirm": {"prefix": f"{d} confirm"} for d in ("left", "down", "up", "right")},
                **{f"{d}ConfirmHold": {"prefix": f"{d} confirm"} for d in ("left", "down", "up", "right")}}},
            "holdNote": {"assetPath": "miku/NOTE_hold_assets", "scale": 0.7, "data": {}},
        }})


# ------------------------------------------------------------------ stages
# (each prop scale is its setGraphicSize(width * k) in the exe)
# (FlxSprite.new(x, y): the compiled code converts y before x, so the numbers read out of it come in
# that order; these are x, y)
EXPO_LAYERS = [("nightsky", -280, -100, 0.6), ("backlight", -285, -100, 0.7), ("concerttop", -285, -100, 0.75),
               ("stadiumback", -420, -100, 0.8), ("speakers", -285, -100, 0.9), ("mainstage", -285, -100, 1.0)]


def prop(name, path, x, y, sf, scale=1.1, z=10, anims=None, start=None, dance=0, alpha=None, centered=None):
    """centered: the source picture (path under shared/images) when the exe sizes it with setGraphicSize and
    never calls updateHitbox, so it grows about its middle and its top-left moves up-left by (scale-1)/2 of it"""
    if centered:
        from PIL import Image
        with Image.open(os.path.join(SH, centered + ".png")) as im:
            w, h = im.size
        x, y = x - (scale - 1) * w / 2, y - (scale - 1) * h / 2
    p = {"danceEvery": dance, "zIndex": z, "position": [x, y], "scale": [scale, scale], "animType": "sparrow",
         "name": name, "isPixel": False, "assetPath": path, "scroll": [sf, sf], "animations": anims or []}
    if start:
        p["startingAnimation"] = start
    if alpha is not None:
        p["alpha"] = alpha
    return p


def kade_feet(cid, x, y):
    if cid == "bf":
        # the port's own bf: the base Main Stage stands it at (989.5, 885) for Kade's (770, 450)
        return [x + 219.5, y + 435]
    w, h = BOX[cid]
    return [x + w / 2, y + h]


def stage(sid, name, props, bf, dad, gf, zoom=0.8, bfcam=(-100, -100), dadcam=(150, -100), directory=None):
    """bf/dad/gf: (character id the song puts there, Kade top-left x, y)"""
    extra = {"directory": directory} if directory else {}
    if bf[0] == "bf":
        # the port's own bf: its focus sits 1 left and 10.575 low of the Kade bf's middle (first frame 439x435)
        bfcam = (bfcam[0] + 1, bfcam[1] - 10.575)
    save(f"data/stages/{sid}.json", {
        "version": "1.0.0", "name": name, "cameraZoom": zoom, "props": props, **extra,
        "characters": {
            "bf": {"zIndex": 300, "position": kade_feet(*bf), "cameraOffsets": list(bfcam)},
            "dad": {"zIndex": 200, "position": kade_feet(*dad), "cameraOffsets": list(dadcam)},
            "gf": {"zIndex": 100, "position": kade_feet(*gf), "cameraOffsets": [0, 0], "scroll": [0.95, 0.95]}}})


def expo_props(prefix="stage/"):
    # the exe sizes these x1.1 with no updateHitbox (checked: no call after setGraphicSize), so they grow about the middle
    return [prop(n, "miku/" + prefix + n, x, y, sf, z=10 + i, centered="expo/" + prefix.replace("stage/", "") + n)
            for i, (n, x, y, sf) in enumerate(EXPO_LAYERS)]


# expo (Loid, Endurance, Infinite): crowd in front of the characters, the lights hidden until an event
expo = expo_props()
expo.append(prop("crowd", "miku/stage/crowdbump", -295, 645, 0.9, scale=1.5, z=400, anims=[
    {"name": "dance", "prefix": "crowdbump", "frameRate": 24, "looped": False},
    {"name": "cheer", "prefix": "crowdcheer", "frameRate": 24, "looped": False},
    {"name": "miss", "prefix": "crowdmiss", "frameRate": 24, "looped": False}], start="dance"))
expo.append(prop("focusLight", "miku/stage/chance/focus_light", 10, 0, 0.95, scale=1.6, z=410, alpha=0, centered="expo/chance/focus_light"))
expo.append(prop("spotlight", "miku/stage/spotlightdance", -1000, -100, 0.9, scale=1.3, z=420, anims=[
    {"name": "light1", "prefix": "spotlightdance", "frameIndices": list(range(0, 14)), "frameRate": 24, "looped": False},
    {"name": "light2", "prefix": "spotlightdance", "frameIndices": list(range(14, 27)), "frameRate": 24, "looped": False}],
    start="light1", alpha=0))
expo.append(prop("blackSoCool", "miku/stage/chance/blacksocool", 10, 0, 0.8, scale=1.6, z=430, alpha=0, centered="expo/chance/blacksocool"))
stage("mikuExpo", "Miku Expo", expo, ("bf", 870, 450), ("miku", 100, 100), ("miku-gf-expo", 400, 100))

# expo-two (Voca): the Voca-tinted layers, its crowd, hell picture hidden
voca = expo_props("stage/voca/")
voca.append(prop("crowd", "miku/stage/voca/crowd", -295, 665, 0.9, scale=1.5, z=400, anims=[
    {"name": "dance", "prefix": "crowdbump", "frameRate": 24, "looped": False},
    {"name": "cheer", "prefix": "crowdcheer", "frameRate": 24, "looped": False}], start="dance"))
# hell: the exe screenCenter()s it after sizing, so it sits at ((1280 - 1344) / 2, (720 - 745) / 2); it stays
# on the screen in the video (its clear middle is always mid-screen and it covers every edge), so scroll 0
voca.append(prop("hell", "miku/stage/voca/hell", -32, -12.5, 0.0, scale=1.6, z=410, alpha=0, centered="expo/voca/hell"))
voca.append(prop("spotlight", "miku/stage/spotlightdance", -1000, -100, 0.9, scale=1.3, z=420, anims=[
    {"name": "light1", "prefix": "spotlightdance", "frameIndices": list(range(0, 14)), "frameRate": 24, "looped": False},
    {"name": "light2", "prefix": "spotlightdance", "frameIndices": list(range(14, 27)), "frameRate": 24, "looped": False}],
    start="light1", alpha=0))
voca.append(prop("blackSoCool", "miku/stage/chance/blacksocool", 10, 0, 0.8, scale=1.6, z=430, alpha=0, centered="expo/chance/blacksocool"))
stage("mikuExpoVoca", "Miku Expo (Voca)", voca, ("bf-voca", 870, 300), ("miku-voca", 100, 100),
      ("miku-gf-voca", 400, 100), bfcam=(-100, 75), dadcam=(150, 35))

# endless: Miku plays, Carol on the speaker, the chance-time picture behind them
# (Endless is out for now, 2026-12-27; its stage went with it)
# endless = expo_props()
# endless.append(prop("chance", "miku/stage/chance/endless", -300, 10, 0.8, scale=1.35, z=100, anims=[
#     {"name": "deeznuts", "prefix": "golf chance time", "frameRate": 24, "looped": False}]))
# stage("mikuEndless", "Miku Expo (Endless)", endless, ("miku-playable", 870, 110), ("miku-carol", 100, 100),
#       ("miku-carol", 400, 130))

# concert (Disappearance, PoPiPo, Aishite, SIU): the bunch of fans bobbing
concert = expo_props()
concert.append(prop("fans", "miku/stage/bunch_of_simps", -250, 678, 0.85, scale=1.1, z=100, anims=[
    {"name": "bop2", "prefix": "Downer Crowd Bob", "frameRate": 24, "looped": False}], start="bop2"))
stage("mikuConcert", "Miku Concert", concert, ("bf", 770, 450), ("miku", 100, 100), ("miku-gf-expo", 400, 130))

# stage (Chug, Tutorial): Kade's stage, with the mod's moves (bf +100,-340, dad y+92, gf y-30)
main = [prop("stageBack", "stageback", -600, -200, 0.9, scale=1, z=10),
        prop("stageFront", "stagefront", -650, 600, 0.9, scale=1.1, z=20),
        prop("stageCurtains", "stagecurtains", -500, -300, 1.3, scale=0.9, z=30)]
stage("mikuStage", "Stage (Miku)", main, ("miku-playable", 870, 110), ("miku-tricky", 100, 192),
      ("miku-carol", 400, 100), zoom=0.9, directory="week1")
# tutorial: the 2.0 videos play it on the expo layers with no crowd, Carol on the speaker and Miku standing
# where the exe's 'stage' moves put her (bf +100, -340) and Tricky 92 lower, as on the stage (fitted to the video)
tut = expo_props()
stage("mikuTutorial", "Miku Expo (Tutorial)", tut, ("miku-playable", 870, 110), ("miku-tricky", 100, 192),
      ("miku-carol", 400, 130))
# (Chug is out for now, 2026-12-27)
# stage("mikuStageChug", "Stage (Chug)", main, ("bf", 870, 110), ("miku-mad", 100, 192), ("miku-gf", 400, 100), zoom=0.9, directory="week1")

# ------------------------------------------------------------------ songs
# (the user took Chug, Endless and Aishite out, 2026-12-27)
SONGS = [
    # id, chart folder, name, player, opponent, girlfriend, stage, diffs
    ("loid", "loid", "Loid", "bf", "miku", "miku-gf-expo", "mikuExpo"),
    ("endurance", "endurance", "Endurance", "bf", "miku", "miku-gf-expo", "mikuExpo"),
    ("voca", "voca", "Voca", "bf-voca", "miku-voca", "miku-gf-voca", "mikuExpoVoca"),
    ("popipo", "popipo", "PoPiPo", "bf", "miku", "miku-gf-expo", "mikuConcert"),
    ("siu", "siu", "SIU", "bf", "miku", "miku-gf-expo", "mikuConcert"),
    ("disappearance", "disappearance", "Disappearance", "bf", "miku", "miku-gf-expo", "mikuConcert"),
    ("infinite", "infinite", "Infinite", "bf", "miku", "miku-gf-expo", "mikuExpo"),
    ("tutorial-miku", "tutorial", "Tutorial (Miku)", "miku-playable", "miku-tricky", "miku-carol", "mikuTutorial"),
]
DIFF_FILES = {"easy": "-easy", "normal": "", "hard": "-hard"}
report = {}
for sid, folder, name, pl, op, gf, st in SONGS:
    notes, speeds, events, changes = {}, {}, [], None
    for diff, suf in DIFF_FILES.items():
        p = os.path.join(SRC, "data", folder, f"{folder}{suf}.json")
        song = load(p)["song"]
        speeds[diff] = song["speed"]
        bpm = song["bpm"]
        t = 0.0
        out = []
        ch = [{"t": 0, "bpm": bpm}]
        cam = []
        last_hit = None
        for sec in song["notes"]:
            if sec.get("changeBPM") and sec.get("bpm") and sec["bpm"] != bpm:
                bpm = sec["bpm"]
                ch.append({"t": t, "bpm": bpm})
            hit = bool(sec.get("mustHitSection"))
            if hit != last_hit:
                cam.append({"t": t, "e": "FocusCamera", "v": {"char": 0 if hit else 1}})
                last_hit = hit
            for n in sec["sectionNotes"]:
                d = int(n[1])
                if d < 0 or d > 7:
                    continue
                player = (d < 4) == hit
                lane = d % 4 + (0 if player else 4)
                e = {"t": n[0], "d": lane, "l": n[2] or 0, "k": "normal"}
                if sec.get("altAnim") and not player:
                    e["k"] = "alt"
                out.append(e)
            t += sec.get("lengthInSteps", 16) * 15000 / bpm
        out.sort(key=lambda e: (e["t"], e["d"]))
        # sections past the last note are empty padding in the mod's charts: drop their camera moves
        end = max((e["t"] + e["l"] for e in out), default=0)
        cam = [c for c in cam if c["t"] <= end + 1]
        notes[diff] = out
        if changes is None:
            changes, events = ch, cam
    save(f"data/songs/{sid}/{sid}-chart.json", {
        "version": "2.0.0", "scrollSpeed": speeds, "events": events, "notes": notes,
        "generatedBy": "miku_convert.py (from the Kade Engine chart)"})
    save(f"data/songs/{sid}/{sid}-metadata.json", {
        "version": "2.2.4", "songName": name, "artist": "Miku Mod", "charter": "Miku Mod", "divisions": 96,
        "looped": False, "timeFormat": "ms", "timeChanges": [{"t": c["t"], "bpm": c["bpm"]} for c in changes],
        "playData": {"songVariations": [], "difficulties": list(DIFF_FILES),
                     "characters": {"player": pl, "opponent": op, "girlfriend": gf, "instrumental": "",
                                    "altInstrumentals": [], "playerVocals": [pl], "opponentVocals": []},
                     "stage": st, "noteStyle": "funkin", "ratings": {d: 0 for d in DIFF_FILES},
                     "previewStart": 0, "previewEnd": 15000}})
    sd = os.path.join(OUT, "songs", sid)
    os.makedirs(sd, exist_ok=True)
    shutil.copyfile(os.path.join(SRC, "songs", folder, "Inst.ogg"), os.path.join(sd, "Inst.ogg"))
    shutil.copyfile(os.path.join(SRC, "songs", folder, "Voices.ogg"), os.path.join(sd, "Voices.ogg"))  # (one vocals track: the merge finds it by this name)
    report[sid] = {d: len(v) for d, v in notes.items()}

# the stage script's sounds and Miku's game over (shared/sounds, shared/music; meekooTex for her game over)
for sub, names in (("sounds", ("Awww", "Crowd", "fnf_loss_sfx-miku")), ("music", ("gameOver-miku", "gameOverEnd-miku"))):
    for n in names:
        d = os.path.join(OUT, sub, "miku", n + ".ogg")
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copyfile(os.path.join(SRC, "shared", sub, n + ".ogg"), d)

# lyrics (Endless): one line per beat; "-" keeps the line on screen, an empty line clears it
# PlayState.beatHit: on beat N the text becomes line N if that line isn't empty, and a "-" clears it.
# Written as the game's "Lyrics" chart events (Play/LyricsEvent.luau draws them), at Endless's 185 BPM.
lyr = [l.rstrip("\r\n") for l in open(os.path.join(SRC, "data", "endless", "endlessLyrics.txt"), encoding="utf-8")]
if any(s[0] == "endless-miku" for s in SONGS):  # (Endless is out for now)
    cp = os.path.join(OUT, "data/songs/endless-miku/endless-miku-chart.json")
    chart = load(cp)
    for beat, line in enumerate(lyr):
        if line.strip() == "":
            continue
        chart["events"].append({"t": beat * 60000 / 185, "e": "Lyrics",
                                "v": {"lyric": "" if line.strip() == "-" else line.strip(), "font": "vcr", "size": 32, "borderSize": 1}})
    chart["events"].sort(key=lambda e: e["t"])
    save("data/songs/endless-miku/endless-miku-chart.json", chart)

# ------------------------------------------------------------------ story levels
# the mod's StoryMenuState weekNames: "Learning" (its Tutorial) and "Concert Conundrum" (Loid, Endurance, Voca).
# The mod's own story menu is a custom screen with no story props, and its week title pictures
# (storymenu/week0.png, week1.png) are blank. Here the weeks sit in the game's own story menu, so they
# use pictures made for it, kept in tools/miku_story: line-art props traced from the mod's Miku and
# Tricky idle frames (mkprops.py), and titles put together from the base game's title lettering (glyph2.py).
MIKU_PROP = {"assetPath": "storymenu/props/miku", "scale": 1.0, "offsets": [90, 45], "animations": [
    {"name": "danceLeft", "prefix": "Miku idle dance", "frameIndices": DANCE_L, "frameRate": 24},
    {"name": "danceRight", "prefix": "Miku idle dance", "frameIndices": DANCE_R, "frameRate": 24}]}
BF_PROP = {"assetPath": "storymenu/props/bf", "scale": 1.0, "offsets": [150, 80], "animations": [
    {"name": "idle", "prefix": "idle0", "frameRate": 24}, {"name": "confirm", "prefix": "confirm0", "frameRate": 24}]}
GF_PROP = {"assetPath": "storymenu/props/gf", "scale": 1.0, "offsets": [200, 80], "animations": [
    {"name": "danceLeft", "prefix": "idle0", "frameIndices": [30] + list(range(0, 15))},
    {"name": "danceRight", "prefix": "idle0", "frameIndices": list(range(15, 30))}]}
TRICKY_PROP = {"assetPath": "storymenu/props/tricky-miku", "scale": 1.0, "offsets": [60, 80], "animations": [
    {"name": "idle", "prefix": "Idle", "frameRate": 24}]}
MIKU_PLAYER_PROP = dict(MIKU_PROP, offsets=[140, 45], flipX=True)
save("data/levels/miku1learning.json", {
    "version": "1.0.0", "name": "LEARNING", "visible": True, "songs": ["tutorial-miku"],
    "background": "#F9CF51", "props": [TRICKY_PROP, MIKU_PLAYER_PROP, GF_PROP], "titleAsset": "storymenu/titles/miku1learning"})
save("data/levels/miku2concert.json", {
    "version": "1.0.0", "name": "CONCERT CONUNDRUM", "visible": True, "songs": ["loid", "endurance", "voca"],
    "background": "#F9CF51", "props": [MIKU_PROP, BF_PROP, GF_PROP], "titleAsset": "storymenu/titles/miku2concert"})
# the rest of the mod's Freeplay list (its order), Freeplay only
save("data/levels/miku3freeplay.json", {
    "version": "1.0.0", "name": "MIKU", "visible": False,
    "songs": ["popipo", "siu", "disappearance", "infinite"],
    "background": "#F9CF51", "props": [], "titleAsset": "storymenu/titles/miku2concert"})
STORY = os.path.join(os.path.dirname(os.path.abspath(__file__)), "miku_story")
for sub, names in (("titles", ("miku1learning.png", "miku2concert.png")),
                   ("props", ("miku.png", "miku.xml", "tricky-miku.png", "tricky-miku.xml"))):
    for n in names:
        d = os.path.join(OUT, "images", "storymenu", sub, n)
        os.makedirs(os.path.dirname(d), exist_ok=True)
        shutil.copyfile(os.path.join(STORY, n), d)
print(json.dumps(report))
print("boxes", BOX)
