"""split_unoff.py - cuts the Vs Sonic.exe Unofficial sounds that are too long for Roblox into parts,
the way split_long_sounds.py does for the rest, and adds them to Data/SoundParts.luau (keeping the
entries already there). unoff_rebuild runs it after copying the mod's sounds in.

    python3 split_unoff.py <project folder>
"""
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from split_long_sounds import LIMIT, PART, OVERLAP, cut, duration  # noqa: E402


def main(project):
    audio = os.path.join(project, "upload", "audio")
    parts_path = os.path.join(project, "src", "shared", "Data", "SoundParts.luau")
    text = open(parts_path, encoding="utf-8").read()
    for fn in sorted(os.listdir(audio)):
        stem = fn[:-4]
        if not fn.endswith(".ogg") or "unofficial" not in stem or "_part" in stem:
            continue
        path = os.path.join(audio, fn)
        total = duration(path)
        if total < LIMIT:
            continue
        src = path + ".whole.ogg"
        os.replace(path, src)
        parts = [(stem, 0.0, 0.0)]
        cut(src, path, 0.0, PART)
        n, start = 2, PART - OVERLAP
        while start < total - OVERLAP:
            name = f"{stem}_part{n}"
            length = None if total - start < LIMIT else PART + OVERLAP
            cut(src, os.path.join(audio, name + ".ogg"), start, length)
            parts.append((name, start, start + OVERLAP / 2))
            start += PART
            n += 1
        os.remove(src)
        block = f'\t["{stem}"] = {{\n' + "".join(
            f'\t\t{{ key = "{k}", start = {s:g}, switch = {w:g} }},\n' for k, s, w in parts) + "\t},\n"
        text = re.sub(r'\t\["' + re.escape(stem) + r'"\] = \{\n(?:\t\t.*\n)*?\t\},\n', "", text)
        text = text[:text.rindex("}")] + block + "}\n"
        print(f"ok {stem} is {total:.0f} s: cut into {len(parts)} parts")
    open(parts_path, "w", encoding="utf-8").write(text)


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
