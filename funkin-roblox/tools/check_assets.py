"""Checks that every picture the game asks for was built, so nothing shows a stand-in in Studio.

    python tools/check_assets.py

It looks at three things and exits with an error if any of them is missing:
  1. Every picture named in the game's code (Sprite.image, Sprite.atlas, AnimateSprite.new,
     Assets.getImage/getAtlas with a fixed name) has its data module in src/shared.
  2. Every stage prop and every character file has its data module.
  3. Every picture page a data module uses is in upload/images and has an entry in AssetIds.luau.
build_assets.py runs this at the end of every build.
"""
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SHARED = os.path.join(ROOT, "src", "shared")
UPLOAD = os.path.join(ROOT, "upload", "images")

FOLDER_OF = {"image": "Images", "atlas": "Atlases", "animate": "Animate"}
GENERATED = ("Images", "Atlases", "Animate", "Fonts")


def module_exists(folder, path):
    base = os.path.join(SHARED, folder, *path.split("/"))
    return os.path.isfile(base + ".luau") or os.path.isfile(os.path.join(base, "init.luau"))


def code_refs():
    pats = [
        (re.compile(r'Sprite\.image\(\s*[^,()]+,\s*"([^"]+)"\s*[,)]'), "image"),
        (re.compile(r'Sprite\.atlas\(\s*[^,()]+,\s*"([^"]+)"\s*[,)]'), "atlas"),
        (re.compile(r'AnimateSprite\.new\(\s*[^,()]+,\s*"([^"]+)"\s*[,)]'), "animate"),
        (re.compile(r'Assets\.getImage\(\s*"([^"]+)"\s*[,)]'), "image"),
        (re.compile(r'Assets\.getAtlas\(\s*"([^"]+)"\s*[,)]'), "atlas"),
        (re.compile(r'Assets\.getAnimate\(\s*"([^"]+)"\s*[,)]'), "animate"),
        (re.compile(r'or\s+"([a-zA-Z0-9_/-]+)"\s*,\s*"[^"]*"\s*,\s*Vector2'), None),
    ]
    refs = []
    for dirpath, dirnames, files in os.walk(SHARED):
        rel_dir = os.path.relpath(dirpath, SHARED).split(os.sep)[0]
        if rel_dir in GENERATED or rel_dir == "Data":
            continue
        for f in files:
            if not f.endswith(".luau"):
                continue
            p = os.path.join(dirpath, f)
            text = open(p, encoding="utf-8").read()
            for rx, kind in pats:
                if kind is None:
                    continue
                for m in rx.finditer(text):
                    refs.append((kind, m.group(1), os.path.relpath(p, ROOT)))
    return refs


def luau_strings(text, field):
    return re.findall(field + r'\s*=\s*"([^"]*)"', text)


def data_refs():
    refs = []
    stages = os.path.join(SHARED, "Data", "Stages")
    for f in sorted(os.listdir(stages)) if os.path.isdir(stages) else []:
        text = open(os.path.join(stages, f), encoding="utf-8").read()
        m = re.search(r'\n\tdirectory\s*=\s*"([^"]*)"', text)
        lib = m.group(1) if m else "shared"
        # each prop is a table that starts with name = ... ; walk them in order
        for block in re.split(r"\n\t\t\{\n", text)[1:]:
            asset = re.search(r'\n\t\t\tassetPath\s*=\s*"([^"]*)"', "\n" + block)
            if not asset or asset.group(1).startswith("#"):
                continue
            a = asset.group(1)
            plib = lib
            if ":" in a:
                plib, a = a.split(":", 1)
            at = re.search(r'\n\t\t\tanimType\s*=\s*"([^"]*)"', "\n" + block)
            at = at.group(1) if at else None
            anims = re.search(r'\n\t\t\tanimations\s*=', "\n" + block)
            kind = "animate" if at == "animateatlas" else ("atlas" if (at in ("sparrow", "packer") or anims) else "image")
            refs.append((kind, plib + "/" + a, "Data/Stages/" + f))
    chars = os.path.join(SHARED, "Data", "CharacterData")
    for f in sorted(os.listdir(chars)) if os.path.isdir(chars) else []:
        if f == "none.luau":
            continue  # "nobody in this slot": never drawn, so it has no pictures (see build_characters)
        text = open(os.path.join(chars, f), encoding="utf-8").read()
        render = (luau_strings(text, "renderType") or ["sparrow"])[0]
        main = (luau_strings(text, r"\n\tassetPath") or [""])
        main_kind = "animate" if render in ("animateatlas", "multianimateatlas") else "atlas"
        if main and main[0]:
            refs.append((main_kind, main[0], "Data/CharacterData/" + f))
        for m in re.finditer(r'\n\t\t\tassetPath\s*=\s*"([^"]+)",\n((?:\t\t\t.*\n)*?)', text):
            refs.append((main_kind, m.group(1), "Data/CharacterData/" + f))
        for m in re.finditer(r'assetPath\s*=\s*"([^"]+)"[^}]*?renderType\s*=\s*"(sparrow|animate)"', text, re.S):
            refs.append(("atlas" if m.group(2) == "sparrow" else "animate", m.group(1), "Data/CharacterData/" + f))
    return refs


def asset_ids():
    p = os.path.join(SHARED, "AssetIds.luau")
    text = open(p, encoding="utf-8").read()
    images = text.split("Sounds = {")[0]
    return set(re.findall(r'\["([^"]+)"\]\s*=\s*"rbxassetid://', images))


def page_keys():
    keys = {}
    for folder in GENERATED:
        base = os.path.join(SHARED, folder)
        for dirpath, _, files in os.walk(base):
            for f in files:
                if f.endswith(".luau"):
                    p = os.path.join(dirpath, f)
                    for k in re.findall(r'\bkey\s*=\s*"([^"]+)"', open(p, encoding="utf-8").read()):
                        keys.setdefault(k, os.path.relpath(p, ROOT))
    return keys


def main():
    problems = []
    seen = set()
    for kind, path, where in code_refs() + data_refs():
        if (kind, path) in seen:
            continue
        seen.add((kind, path))
        folder = FOLDER_OF[kind]
        if not module_exists(folder, path):
            # characters' extra files can be either kind; accept the other generated folder too
            if any(module_exists(f, path) for f in ("Atlases", "Animate", "Images")):
                continue
            problems.append(f"no picture data for '{path}' ({folder}), used by {where}")
    ids = asset_ids()
    for key, where in sorted(page_keys().items()):
        if not os.path.isfile(os.path.join(UPLOAD, key + ".png")):
            problems.append(f"page '{key}' (used by {where}) has no file upload/images/{key}.png")
        if key not in ids:
            problems.append(f"page '{key}' (used by {where}) has no line in AssetIds.luau")
    if problems:
        print(f"!! {len(problems)} missing picture(s):")
        for p in problems:
            print("   ", p)
        return False
    print(f"ok every picture is built ({len(seen)} names checked)")
    return True


if __name__ == "__main__":
    sys.exit(0 if main() else 1)
