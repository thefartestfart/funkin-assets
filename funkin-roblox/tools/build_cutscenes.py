"""
build_cutscenes.py - turns VS Sonic.exe Rerun's cutscene videos into pictures the game can play.

Roblox videos cost Robux to upload, so each video becomes a run of pictures (one frame after another),
in two sets:
  - the light set (always used): 15 frames a second, 512 x 288, six frames on each picture
    (upload/images/cs_<video>_<n>.jpg)
  - the high quality set (Options > High quality cutscenes): every frame of the video, up to 1024 x 576
    (the biggest picture Roblox shows), one or two frames on each picture
    (upload/cutscenes_hq/cshq_<video>_<n>.jpg, uploaded by upload_hq_cutscenes.bat)
The videos with their own sound (Stranger Danger's opening scene) also get that sound (upload/audio).
src/shared/Data/Cutscenes.luau tells the game how each video was cut up.

Extracting is slow, so .cutscene_cache.json remembers what was made from which video; a video that hasn't
changed is skipped as long as its pictures are all still there.
"""
import json
import math
import os
import shutil
import subprocess
import tempfile

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
UPLOAD = os.path.join(PROJECT, "upload")
CACHE = os.path.join(PROJECT, ".cutscene_cache.json")
VERSION = 1

# where the mod's videos are kept (they are left out of the game's own source folder)
VIDEO_DIRS = [
    os.path.join(os.path.dirname(PROJECT), "funkin-mods-left-out", "rerun-originals", "videos", "videos"),
]

# file name -> short name used in the picture names
VIDEOS = {
    "SD Scene": "sdscene", "and roll": "androll", "drop": "drop", "final": "final", "hit": "hit",
    "intro": "intro", "intro2": "intro2", "introMajin": "intromajin", "lastchancetails": "lctails",
    "openyoureyes": "openeyes", "sonic": "sonic", "taleskils": "taleskils", "transform": "transform",
    "twisss": "twisss",
}
# videos whose own sound is played (the others are silent, or muted by their event)
WITH_SOUND = {"SD Scene"}

# Sonic Party Hard's intro (480 x 360, 4:3): 21 light pictures and 63 high quality ones
EXTRA_LINES = {
    "introsonic": '\t["introsonic"] = { duration = 8.4084, sound = "cutscene_introsonic", light = { fps = 15, fw = 384, '
                  'fh = 288, cols = 2, rows = 3, frames = 126, prefix = "cs_introsonic" }, hq = { fps = 29.97003, '
                  'fw = 480, fh = 360, cols = 2, rows = 2, frames = 252, prefix = "cshq_introsonic" } },',
}

LIGHT = {"fps": 15, "fw": 512, "fh": 288, "cols": 2, "rows": 3, "quality": 84}
HQ_MAX = (1024, 576)
HQ_QUALITY = 88
SHEET = 1024


def probe(path):
    out = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height,r_frame_rate",
         "-show_entries", "format=duration", "-of", "json", path],
        capture_output=True, text=True, check=True).stdout
    d = json.loads(out)
    st = d["streams"][0]
    num, den = st["r_frame_rate"].split("/")
    return int(st["width"]), int(st["height"]), float(num) / float(den), float(d["format"]["duration"])


def extract(path, out_dir, fps, w, h):
    os.makedirs(out_dir, exist_ok=True)
    vf = f"scale={w}:{h}:flags=lanczos"
    if fps:
        vf = f"fps={fps}," + vf
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vf", vf, "-q:v", "1", "-start_number", "0",
                    os.path.join(out_dir, "%05d.jpg")], check=True)
    return sorted(f for f in os.listdir(out_dir) if f.endswith(".jpg"))


def pack(frames_dir, names, fw, fh, cols, rows, prefix, out_folder, quality):
    """Puts the frames on pictures, left to right then top to bottom; returns the picture names."""
    per = cols * rows
    keys = []
    for s in range(math.ceil(len(names) / per)):
        chunk = names[s * per:(s + 1) * per]
        sheet = Image.new("RGB", (cols * fw, rows * fh), (0, 0, 0))
        for i, n in enumerate(chunk):
            img = Image.open(os.path.join(frames_dir, n)).convert("RGB")
            sheet.paste(img, ((i % cols) * fw, (i // cols) * fh))
        key = f"{prefix}_{s + 1}"
        sheet.save(os.path.join(out_folder, key + ".jpg"), quality=quality, optimize=True)
        keys.append(key)
    return keys


def video_sig(path):
    st = os.stat(path)
    return [st.st_size, st.st_mtime_ns, VERSION]


def build_cutscenes(build, ids_needed, write_module=None):
    src_dir = next((d for d in VIDEO_DIRS if os.path.isdir(d)), None)
    if not src_dir:
        print("   note: the Sonic.exe Rerun videos aren't here, so no cutscenes were made")
        return True
    light_dir = os.path.join(UPLOAD, "images")
    hq_dir = os.path.join(UPLOAD, "cutscenes_hq")
    audio_dir = os.path.join(UPLOAD, "audio")
    for d in (light_dir, hq_dir, audio_dir):
        os.makedirs(d, exist_ok=True)
    cache = {}
    if os.path.isfile(CACHE):
        try:
            cache = json.load(open(CACHE, encoding="utf-8"))
        except ValueError:
            cache = {}
    data = {}
    light_count = hq_count = 0
    for name, short in VIDEOS.items():
        path = os.path.join(src_dir, name + ".mp4")
        if not os.path.isfile(path):
            print(f"!! MISSING cutscene video {name}.mp4")
            continue
        sig = video_sig(path)
        entry = cache.get(name)
        def have(e):
            if not e or e.get("sig") != sig:
                return False
            return all(os.path.isfile(os.path.join(light_dir, k + ".jpg")) for k in e["light_keys"]) and \
                all(os.path.isfile(os.path.join(hq_dir, k + ".jpg")) for k in e["hq_keys"]) and \
                (not e.get("sound") or os.path.isfile(os.path.join(audio_dir, e["sound"] + ".ogg")))
        if not have(entry):
            print(f"   cutscene {name}: cutting into pictures")
            w, h, fps, duration = probe(path)
            tmp = tempfile.mkdtemp(prefix="cutscene_")
            try:
                # light set
                ld = os.path.join(tmp, "light")
                frames = extract(path, ld, LIGHT["fps"], LIGHT["fw"], LIGHT["fh"])
                light_keys = pack(ld, frames, LIGHT["fw"], LIGHT["fh"], LIGHT["cols"], LIGHT["rows"],
                                  f"cs_{short}", light_dir, LIGHT["quality"])
                light = {"fps": LIGHT["fps"], "fw": LIGHT["fw"], "fh": LIGHT["fh"], "cols": LIGHT["cols"],
                         "rows": LIGHT["rows"], "frames": len(frames), "prefix": f"cs_{short}"}
                # high quality set: every frame, as big as Roblox shows a picture
                k = min(1, HQ_MAX[0] / w, HQ_MAX[1] / h)
                fw, fh = int(round(w * k / 2) * 2), int(round(h * k / 2) * 2)
                if w * 9 != h * 16 and abs(w / h - 16 / 9) < 0.02:
                    fh = int(round(fw * 9 / 16 / 2) * 2)  # 1912 x 1080 is 16:9 give or take a few pixels
                cols, rows = max(1, SHEET // fw), max(1, SHEET // fh)
                hd = os.path.join(tmp, "hq")
                frames_hq = extract(path, hd, None, fw, fh)
                hq_keys = pack(hd, frames_hq, fw, fh, cols, rows, f"cshq_{short}", hq_dir, HQ_QUALITY)
                hq = {"fps": round(fps, 5), "fw": fw, "fh": fh, "cols": cols, "rows": rows,
                      "frames": len(frames_hq), "prefix": f"cshq_{short}"}
                sound = None
                if name in WITH_SOUND:
                    sound = f"cutscene_{short}"
                    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", path, "-vn", "-c:a", "libvorbis", "-q:a", "5",
                                    os.path.join(audio_dir, sound + ".ogg")], check=True)
            finally:
                shutil.rmtree(tmp, ignore_errors=True)
            entry = {"sig": sig, "duration": round(duration, 4), "light": light, "hq": hq, "sound": sound,
                     "light_keys": light_keys, "hq_keys": hq_keys}
            cache[name] = entry
            with open(CACHE, "w", encoding="utf-8") as f:
                json.dump(cache, f, indent=1)
        ids_needed["Images"] += entry["light_keys"] + entry["hq_keys"]
        if entry.get("sound"):
            ids_needed["Sounds"].append(entry["sound"])
        light_count += len(entry["light_keys"])
        hq_count += len(entry["hq_keys"])
        data[name] = {"duration": entry["duration"], "light": entry["light"], "hq": entry["hq"],
                      "sound": entry.get("sound")}
    lines = ["-- Generated by tools/build_cutscenes.py from VS Sonic.exe Rerun's videos. Don't edit by hand.",
             "-- Each video is a run of pictures: frame i is on picture prefix_(i // perSheet + 1), at column",
             "-- i % cols, row (i % perSheet) // cols, each frame fw x fh pixels.", "return {"]
    for name in sorted(data):
        d = data[name]
        def part(p):
            return "{ " + ", ".join(f"{k} = {json.dumps(p[k])}" for k in
                                     ("fps", "fw", "fh", "cols", "rows", "frames", "prefix")) + " }"
        sound = f'"{d["sound"]}"' if d.get("sound") else "nil"
        lines.append(f'\t["{name}"] = {{ duration = {d["duration"]}, sound = {sound}, light = {part(d["light"])}, '
                     f'hq = {part(d["hq"])} }},')
    # other mods' videos, cut the same way by hand (their pictures are in upload already)
    for name in sorted(EXTRA_LINES):
        if name not in data:
            lines.append(EXTRA_LINES[name])
    lines.append("}")
    text = "\n".join(lines) + "\n"
    out = os.path.join(PROJECT, "src", "shared", "Data", "Cutscenes.luau")
    if write_module:
        write_module(os.path.join("Data", "Cutscenes.luau"), text)
    else:
        with open(out, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
    print(f"ok {len(data)} cutscenes: {light_count} light pictures, {hq_count} high quality pictures")
    return True


if __name__ == "__main__":
    needed = {"Images": [], "Sounds": []}
    build_cutscenes(None, needed)
