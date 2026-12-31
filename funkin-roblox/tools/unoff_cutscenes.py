"""The videos Vs Sonic.exe Unofficial plays during its songs (Video Player events, a song's startVideo
mid-song, Hellbent's looping background), cut into pictures like tools/build_cutscenes.py does (the light
set only: 15 frames a second, 512 x 288, six to a picture). They have no sound of their own.

usage: python3 unoff_cutscenes.py <the game's folder> <upload folder> <Data/Cutscenes.luau>"""
import os, re, shutil, sys, tempfile
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_cutscenes as C

GAME, UP, DATA = sys.argv[1:4]
V = os.path.join(GAME, "contents")
VIDEOS = {  # name the game uses -> (file, prefix)
    "unoff what": ("STORY MODE/videos/what.mp4", "cs_unoffwhat"),
    "unoff fake intro": ("STORY MODE/videos/fake intro.mp4", "cs_unofffakeintro"),
    "unoff you know": ("STORY MODE/videos/you know.mp4", "cs_unoffyouknow"),
    "unoff EYE_TO_EYE intro": ("STORY MODE/videos/EYE_TO_EYE intro.mp4", "cs_unoffeyetoeye"),
    "unoff EYE FOR EYE": ("STORY MODE/videos/EYE FOR EYE.mp4", "cs_unoffeyeforeye"),
    "unoff good speed": ("EXE/videos/good speed.mp4", "cs_unoffgoodspeed"),
    "unoff hellbebt-1": ("LORD X/images/hellbent/hellbebt-1.mp4", "cs_unoffhellbent"),
}
lines = []
for name, (rel, prefix) in VIDEOS.items():
    src = os.path.join(V, rel)
    w, h, fps, dur = C.probe(src)
    tmp = tempfile.mkdtemp()
    fr = C.extract(src, os.path.join(tmp, "l"), 15, 512, 288)
    for f in os.listdir(os.path.join(UP, "images")):
        if f.startswith(prefix + "_"):
            os.remove(os.path.join(UP, "images", f))
    keys = C.pack(os.path.join(tmp, "l"), fr, 512, 288, 2, 3, prefix, os.path.join(UP, "images"), 84)
    shutil.rmtree(tmp)
    lines.append(f'\t["{name}"] = {{ duration = {round(dur, 4)}, sound = nil, light = {{ fps = 15, fw = 512, fh = 288, '
                 f'cols = 2, rows = 3, frames = {len(fr)}, prefix = "{prefix}" }} }},\n')
    print(name, len(fr), len(keys))
s = open(DATA, encoding="utf-8").read()
s = re.sub(r'\t\["unoff [^"]*"\] = .*\n', "", s)
s = s.rstrip()
assert s.endswith("}")
s = s[:-1] + "\t-- Vs Sonic.exe Unofficial's videos (tools/unoff_cutscenes.py; light set only)\n" + "".join(lines) + "}\n"
s = s.replace("\t-- Vs Sonic.exe Unofficial's videos (tools/unoff_cutscenes.py; light set only)\n\t-- Vs Sonic.exe Unofficial's videos", "\t-- Vs Sonic.exe Unofficial's videos")
open(DATA, "w", encoding="utf-8").write(s)
