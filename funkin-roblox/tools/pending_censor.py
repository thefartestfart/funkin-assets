"""The pending-censor list (pending_censor.txt next to this file): upload names that must never
be uploaded until their censored version is in. Used by build_assets.py and upload_to_roblox.py."""
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
LIST = os.path.join(HERE, "pending_censor.txt")


def prefixes() -> list:
    out = []
    if os.path.isfile(LIST):
        with open(LIST, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if re.fullmatch(r"[A-Za-z0-9_.\-]+_", line):
                    out.append(line)
    return out


def blocked(name: str, pre=None) -> bool:
    """name: a file name in upload/images or upload/audio, with or without extension."""
    base = os.path.basename(name)
    # the start, then only the page number (and extension): "characters_Tails_" blocks
    # characters_Tails_3.png but not characters_Tails_Doll_3.png
    return any(base.startswith(p) and re.fullmatch(r"\d+(\.\w+)?", base[len(p):])
               for p in (pre if pre is not None else prefixes()))


def remove_from(upload_folder: str) -> list:
    """Deletes every blocked file from upload_folder/images and /audio. Returns their names."""
    pre = prefixes()
    gone = []
    if not pre:
        return gone
    for sub in ("images", "audio"):
        d = os.path.join(upload_folder, sub)
        if not os.path.isdir(d):
            continue
        for fname in sorted(os.listdir(d)):
            if blocked(fname, pre):
                os.remove(os.path.join(d, fname))
                gone.append(f"{sub}/{fname}")
    return gone
