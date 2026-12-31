"""Mix some songs' instrumental and vocals into one sound file.

Most songs play as separate tracks (the instrumental plus a vocals track per singer), so
missing a note can mute the player's vocals, like in Funkin. For the songs listed below the
tracks are mixed into ONE file, songs_<song>_Mix[-<variation>].ogg, and the separate
files are removed. The game (States/Play/SongAudio.luau) plays a Mix file by itself when
there is one, with no separate vocals.

Which songs get mixed:
  MERGE_VARIATIONS  every song's variation with this name (the Pico mixes)
  MERGE_SONGS       every variation of these songs

build_assets.py runs this after it copies the song audio. You can also run it by itself on
the upload folder:

    python tools/merge_song_audio.py PATH/TO/funkin-build [--audio upload/audio]

The build folder is only read for the songs' metadata (which singers each variation uses).
It needs ffmpeg on your PATH.
"""
import json
import hashlib
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from names import clean, clean_text  # noqa: E402

MERGE_VARIATIONS = {"pico"}
MERGE_SONGS = {"winter-horrorland", "monster"}
# The user asked for every song as one single sound (2026-12-24): one upload per song, and no
# vocals to fall out of time with the music. A miss no longer mutes the vocals.
MERGE_ALL = True
# ...except these, which stay as separate music and vocals: Dissonance's creator allows it in the
# game only as two separate audio files (the user, 2026-12-24)
MERGE_NEVER = {"dissonance-remake", "twisted",
               # Roblox rejected these songs' mixed files (2026-12-25); their separate music and vocals
               # were accepted, so they stay separate (rejected files are never altered or sent again)
               "chaos", "cycles", "darnell", "dpz_beathoven", "dpz_hairball", "hide-and-seek-v5",
               "improbable-outset", "milf", "too-slow", "triple-trouble", "smoke-and-mirrors",
               # the user asked for Triple Trouble (Unofficial) as separate music and vocals (2026-12-31)
               "triple-trouble-unofficial",
               # the user asked for Hellclown's separate music and vocals back (2026-12-25)
               "hellclown"}  # (Twisted: the user's own one-file mix stays as it is)
AUDIO_EXTS = (".ogg", ".mp3", ".wav")
QUALITY = "6"  # libvorbis -q:a, about 190 kbps for stereo


def wants_merge(song_id: str, variation: str) -> bool:
    if song_id in MERGE_NEVER:
        return False
    return MERGE_ALL or variation in MERGE_VARIATIONS or song_id in MERGE_SONGS


def load_metadata(build: str) -> dict:
    """song id -> variation -> playData.characters, read from <song>-metadata[-<var>].json files."""
    out: dict = {}
    for dirpath, _dirs, files in os.walk(build):
        for name in files:
            m = re.match(r"(.+?)-metadata(?:-([\w-]+))?\.json$", name)
            if not m or os.path.basename(dirpath) != m.group(1):
                continue
            # a mod's _merge patch (a list of JSON patch steps) isn't metadata
            if "_merge" in dirpath.replace("\\", "/").split("/"):
                continue
            try:
                with open(os.path.join(dirpath, name), encoding="utf-8") as f:
                    data = json.loads(clean_text(f.read()))
            except (OSError, ValueError):
                continue
            if not isinstance(data, dict):
                continue
            song_id = clean(m.group(1))
            variation = clean(m.group(2)) if m.group(2) else "default"
            chars = (data.get("playData") or {}).get("characters") or {}
            out.setdefault(song_id, {})[variation] = chars
    return out


def _files_by_key(audio_dir: str) -> dict:
    files = {}
    if os.path.isdir(audio_dir):
        for f in os.listdir(audio_dir):
            base, ext = os.path.splitext(f)
            if ext.lower() in AUDIO_EXTS:
                files[base] = f
    return files


def resolve(files: dict, song_id: str, variation: str, chars: dict) -> list:
    """The keys the game would play for this variation, same rules as SongAudio.luau."""
    inst_id = chars.get("instrumental") or ""
    inst = f"songs_{song_id}_Inst" + (f"-{inst_id}" if inst_id else "")
    if inst not in files:
        inst = f"songs_{song_id}_Inst"
    suffix = f"-{variation}" if variation != "default" else ""

    def voice(char):
        cid = char
        while cid:
            key = f"songs_{song_id}_Voices-{cid}{suffix}"
            if key in files:
                return key
            cid = cid.rsplit("-", 1)[0] if "-" in cid else ""
        return None

    # every singer the variation lists (Funkin's VoicesGroup plays them all), or the player and the
    # opponent when it lists none
    players = list(chars.get("playerVocals") or []) or [chars.get("player")]
    opponents = list(chars.get("opponentVocals") or []) or [chars.get("opponent")]
    voices = [voice(c) for c in players + opponents if c]
    voices = [v for v in voices if v]
    if not voices and f"songs_{song_id}_Voices{suffix}" in files:
        voices = [f"songs_{song_id}_Voices{suffix}"]
    keys = [inst] if inst in files else []
    for k in voices:
        if k not in keys:
            keys.append(k)
    return keys


RECORD_NAME = ".mix_cache.json"


def _inputs_sig(paths: list) -> str:
    """What goes into a mix: the tracks' bytes, in order, and the mix settings."""
    h = hashlib.md5(f"{QUALITY}|{len(paths)}".encode())
    for p in paths:
        with open(p, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
    return h.hexdigest()


def mix(paths: list, out_path: str):
    tmp = out_path + ".tmp.ogg"
    cmd = ["ffmpeg", "-hide_banner", "-loglevel", "error", "-y"]
    for p in paths:
        cmd += ["-i", p]
    if len(paths) == 1:
        cmd += ["-map", "0:a"]
    else:
        # plain sum, like the game playing every track at volume 1, as long as the longest.
        # The sum can go past full volume where everyone is loud at once (up to about +5 dB),
        # so a fast limiter only squeezes those peaks; everywhere else the levels are unchanged.
        cmd += ["-filter_complex",
                f"amix=inputs={len(paths)}:duration=longest:dropout_transition=0:normalize=0,"
                "alimiter=limit=0.97:attack=5:release=50:level=disabled"]
    cmd += ["-ac", "2", "-ar", "44100", "-c:a", "libvorbis", "-q:a", QUALITY, tmp]
    subprocess.run(cmd, check=True)
    os.replace(tmp, out_path)


def merge_songs(audio_dir: str, metadata: dict, log=print) -> tuple:
    """Mix the chosen songs in audio_dir. Returns (keys added, keys removed)."""
    if not shutil.which("ffmpeg"):
        log("!! ffmpeg isn't installed, so the Pico mixes and the other merged songs stay as separate tracks")
        return [], []
    files = _files_by_key(audio_dir)
    added, removed = [], []
    # a mix is only made again when the tracks that go into it changed (see _inputs_sig)
    record_path = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(audio_dir))), RECORD_NAME)
    try:
        with open(record_path, encoding="utf-8") as f:
            record = json.load(f)
    except (OSError, ValueError):
        record = {}
    new_record = dict(record)
    for song_id in sorted(metadata):
        variations = metadata[song_id]
        keep, drop, jobs = set(), set(), []
        for variation, chars in variations.items():
            keys = resolve(files, song_id, variation, chars)
            if wants_merge(song_id, variation):
                if keys:
                    out_key = f"songs_{song_id}_Mix" + (f"-{variation}" if variation != "default" else "")
                    jobs.append((variation, out_key, keys))
                    drop.update(keys)
                    # leftover vocals for this variation that nothing plays
                    suffix = f"-{variation}" if variation != "default" else ""
                    for k in files:
                        if k.startswith(f"songs_{song_id}_Voices") and (k.endswith(suffix) if suffix else True):
                            drop.add(k)
                        if not suffix and k.startswith(f"songs_{song_id}_Inst"):
                            drop.add(k)
            else:
                keep.update(keys)
        for variation, out_key, keys in jobs:
            out_path = os.path.join(audio_dir, out_key + ".ogg")
            ins = [os.path.join(audio_dir, files[k]) for k in keys]
            sig = _inputs_sig(ins)
            if os.path.isfile(out_path) and record.get(out_key) == sig:
                log(f"   {out_key} unchanged, kept")
            else:
                mix(ins, out_path)
                log(f"   mixed {out_key} from {', '.join(keys)}")
            new_record[out_key] = sig
            added.append(out_key)
            files[out_key] = out_key + ".ogg"
        for k in sorted(drop - keep):
            if k in files and not k.startswith(f"songs_{song_id}_Mix"):
                os.remove(os.path.join(audio_dir, files.pop(k)))
                removed.append(k)
    try:
        with open(record_path + ".tmp", "w", encoding="utf-8") as f:
            json.dump(new_record, f)
        os.replace(record_path + ".tmp", record_path)
    except OSError:
        pass
    return added, removed


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    args = sys.argv[1:]
    audio = os.path.join(os.path.dirname(HERE), "upload", "audio")
    if "--audio" in args:
        audio = args[args.index("--audio") + 1]
    a, r = merge_songs(audio, load_metadata(args[0]))
    print(f"{len(a)} mixed file(s) made, {len(r)} separate file(s) removed")
