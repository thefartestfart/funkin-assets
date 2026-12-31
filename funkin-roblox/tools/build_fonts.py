"""Turns Funkin's fonts into pictures Roblox can show.

Roblox can't load a .ttf file, so every letter of each font is drawn into a picture
(white letters on a clear background, tinted in game) and its size and place are written
to src/shared/Fonts/<name>.luau. Engine/BitmapText.luau draws text from those.

The fonts come from your build's assets/fonts folder (the same files the game uses).
If a font isn't there, the copy in tools/fonts is used.

Called by build_assets.py; it can also run on its own:
    python tools/build_fonts.py "C:/path/to/funkin-windows-64bit"
"""

import os
import sys
import xml.etree.ElementTree as ET

from PIL import Image, ImageDraw, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PROJECT = os.path.dirname(HERE)
SRC_SHARED = os.path.join(PROJECT, "src", "shared")
UPLOAD = os.path.join(PROJECT, "upload")
FALLBACK = os.path.join(HERE, "fonts")

# name in game, file in assets/fonts, size the letters are drawn at (bigger = sharper)
TTF_FONTS = [
    ("vcr", "vcr.ttf", 64),  # VCR OSD Mono: menus, pause, story mode, freeplay headers
    ("5by7", "5by7.ttf", 64),  # freeplay song names and the scrolling card text
    ("5by7_b", "5by7_b.ttf", 64),  # the bold scrolling card text
    ("youregone", "YoureGone-Regular.otf", 48),  # the small week text on freeplay capsules
    # the credits screen asks for Courier New (Consolas on Windows); Liberation Mono is
    # Courier New's free, same-width stand-in, kept in tools/fonts
    ("credits", "LiberationMono-Regular.ttf", 48),
    ("credits_b", "LiberationMono-Bold.ttf", 48),
    # VS Sonic.exe Rerun: LyricsEvent.hxc and ZalgoHUDScript.hxc (NiseSegaSonic), Drop and Roll's lyrics (Sectar)
    ("nisesega", "NiseSegaSonic.TTF", 48),
    ("sectar", "Sectar.ttf", 48),
    ("rocodecoco", "Rocodecoco-Plain.otf", 48),  # Third Party's floating words
    ("impact", "impact.ttf", 64),  # Vs Tricky: StaticTextHandler.hxc's red words (fonts/impact.ttf)
    ("pressstart", "PressStart2P.ttf", 48),  # VS Sonic.exe 2.5: the Lyrics events of Too Slow, Prey and Final Escape
    ("eurostile", "EurostileTBla.ttf", 64),  # VS Sonic.exe 2.5: EXERingMechanic.hxc's ring counter (Triple Trouble)
    ("supeb", "SUPEB__.TTF", 64),  # Sonic Party Hard: its HUD's texts and its pause menu
    # Vs Sonic.exe Unofficial: Godspeed's exeSpeak words (EXE/fonts/voidspeak.ttf), Fate's dodge count and
    # get-out-of-my-head words (LORD X/fonts/sonic-roco.ttf)
    ("voidspeak", "voidspeak.ttf", 64),
    ("sonicroco", "sonic-roco.ttf", 48),
]
# fonts whose letters are all cut the full line height (see build_ttf): the freeplay song names
FULL_LINE_FONTS = {"5by7", "5by7_b"}
# AngelCode bitmap fonts: name in game, .fnt file
BMP_FONTS = [
    ("vcr-bmp", "vcr-bmp.fnt"),  # the score under the health bar
]

CHARS = list(range(32, 127)) + list(range(160, 256)) + [0x2019, 0x201C, 0x201D, 0x2026]
PAD = 2  # clear pixels around each letter so they don't bleed into each other
MAX_PAGE = 1024


def find_font(build, filename):
    if build:
        for base in (os.path.join("assets", "fonts"), "fonts", os.path.join("assets", "preload", "fonts"),
                     os.path.join("mods", "rerun", "fonts")):
            p = os.path.join(build, base, filename)
            if os.path.isfile(p):
                return p
    p = os.path.join(FALLBACK, filename)
    return p if os.path.isfile(p) else None


def shelf_pack(sizes):
    order = sorted(range(len(sizes)), key=lambda i: (-sizes[i][1], -sizes[i][0]))
    places = [None] * len(sizes)
    x = y = shelf_h = 0
    page = 0
    for i in order:
        w, h = sizes[i][0] + PAD, sizes[i][1] + PAD
        if x + w > MAX_PAGE:
            x, y, shelf_h = 0, y + shelf_h, 0
        if y + h > MAX_PAGE:
            page, x, y, shelf_h = page + 1, 0, 0, 0
        places[i] = (page, x, y)
        x += w
        shelf_h = max(shelf_h, h)
    return places, page + 1


def write_font(name, source, size, ascent, descent, line_height, glyphs, ids_needed, kerning=None, tag=""):
    """glyphs: list of (codepoint, image or None, ox, oy, advance)."""
    with_img = [g for g in glyphs if g[1] is not None]
    places, page_count = shelf_pack([g[1].size for g in with_img])
    pages = []
    for p in range(page_count):
        items = [(g, places[i]) for i, g in enumerate(with_img) if places[i][0] == p]
        w = max(pl[1] + g[1].width for g, pl in items)
        h = max(pl[2] + g[1].height for g, pl in items)
        pages.append(Image.new("RGBA", (w, h), (0, 0, 0, 0)))
    where = {}
    for i, g in enumerate(with_img):
        p, x, y = places[i]
        pages[p].paste(g[1], (x, y))
        where[g[0]] = (p, x, y)
    os.makedirs(os.path.join(UPLOAD, "images"), exist_ok=True)
    keys = []
    for p, img in enumerate(pages):
        key = f"textfont_{name.replace('-', '_')}{tag}_{p + 1}"
        from build_assets import save_png
        save_png(img, os.path.join(UPLOAD, "images", key + ".png"))
        ids_needed["Images"].append(key)
        keys.append((key, img.size))

    lines = [
        f"-- Generated by tools/build_fonts.py from {source}. Don't edit by hand; run the tool again.",
        "-- size: the font size the letters were drawn at. Each glyph: page, x, y, w, h on its page,",
        "-- ox, oy: where the picture sits from the pen (left of the letter, top of the line), adv: pen move",
        "return {",
        f'\tname = "{name}",',
        f"\tsize = {size},",
        f"\tascent = {ascent},",
        f"\tdescent = {descent},",
        f"\tlineHeight = {line_height},",
        "\tpages = {",
    ]
    for key, (w, h) in keys:
        lines.append(f'\t\t{{ key = "{key}", w = {w}, h = {h} }},')
    lines.append("\t},")
    lines.append("\tglyphs = {")
    for cp, img, ox, oy, adv in glyphs:
        if img is None:
            lines.append(f"\t\t[{cp}] = {{ adv = {adv:g} }},")
        else:
            p, x, y = where[cp]
            lines.append(
                f"\t\t[{cp}] = {{ page = {p + 1}, x = {x}, y = {y}, w = {img.width}, h = {img.height}, "
                f"ox = {ox:g}, oy = {oy:g}, adv = {adv:g} }},"
            )
    lines.append("\t},")
    if kerning:
        lines.append("\tkerning = {")
        for (a, b), amount in sorted(kerning.items()):
            lines.append(f'\t\t["{a},{b}"] = {amount:g},')
        lines.append("\t},")
    lines.append("}")
    out = os.path.join(SRC_SHARED, "Fonts", name + ".luau")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"ok font {name}: {len(glyphs)} letters, {page_count} page(s)")


def build_ttf(name, path, size, ids_needed):
    font = ImageFont.truetype(path, size)
    ascent, descent = font.getmetrics()

    def mask_of(ch):
        bbox = font.getbbox(ch, anchor="la")
        w, h = max(1, bbox[2] - bbox[0]), max(1, bbox[3] - bbox[1])
        img = Image.new("L", (w, h), 0)
        ImageDraw.Draw(img).text((-bbox[0], -bbox[1]), ch, font=font, fill=255, anchor="la")
        return bbox, img.tobytes()

    # letters the font doesn't have come out as its "missing letter" box; leave those out
    _, missing = mask_of("\ue000")
    found = []
    for cp in CHARS:
        ch = chr(cp)
        bbox, mask = mask_of(ch)
        if cp > 126 and mask == missing:
            continue
        found.append((cp, ch, bbox))
    # In FULL_LINE_FONTS every letter is cut the full height of the line (same top, same height), so in Roblox they
    # all round to the same whole pixels and sit on one straight line. Cut to each letter's own
    # height, small text came out with letters a pixel higher or lower than their neighbours.
    full_line = name in FULL_LINE_FONTS
    top = min([0] + [b[1] for _, _, b in found if b[3] > b[1]])
    bottom = max([ascent + descent] + [b[3] for _, _, b in found if b[3] > b[1]])
    glyphs = []
    for cp, ch, bbox in found:
        adv = font.getlength(ch)
        x0, y0, x1, y1 = bbox
        if x1 <= x0 or y1 <= y0:
            glyphs.append((cp, None, 0, 0, adv))
            continue
        if full_line:
            y0, y1 = top, bottom
        img = Image.new("RGBA", (x1 - x0 + PAD * 2, y1 - y0 + PAD * 2), (255, 255, 255, 0))
        alpha = Image.new("L", img.size, 0)
        ImageDraw.Draw(alpha).text((PAD - x0, PAD - y0), ch, font=font, fill=255, anchor="la")
        img.putalpha(alpha)
        glyphs.append((cp, img, x0 - PAD, y0 - PAD, adv))
    # "_line": letters cut the full line height. A new name, so an ID uploaded for the older
    # picture (letters cut to their own height) is never used with these letter places
    write_font(name, os.path.basename(path), size, ascent, descent, ascent + descent, glyphs, ids_needed,
               tag="_line" if full_line else "")


def build_bmp(name, fnt_path, ids_needed):
    root = ET.parse(fnt_path).getroot()
    info = root.find("info")
    common = root.find("common")
    page_files = {int(p.get("id")): p.get("file") for p in root.find("pages")}
    sheets = {i: Image.open(os.path.join(os.path.dirname(fnt_path), f)).convert("RGBA") for i, f in page_files.items()}
    size = abs(int(info.get("size")))
    line_height = int(common.get("lineHeight"))
    base = int(common.get("base"))
    glyphs = []
    for c in root.find("chars"):
        cp = int(c.get("id"))
        x, y, w, h = (int(c.get(k)) for k in ("x", "y", "width", "height"))
        ox, oy, adv = int(c.get("xoffset")), int(c.get("yoffset")), int(c.get("xadvance"))
        if w == 0 or h == 0:
            glyphs.append((cp, None, 0, 0, adv))
            continue
        crop = sheets[int(c.get("page"))].crop((x, y, x + w, y + h))
        img = Image.new("RGBA", (w + PAD * 2, h + PAD * 2), (255, 255, 255, 0))
        img.paste(crop, (PAD, PAD))
        glyphs.append((cp, img, ox - PAD, oy - PAD, adv))
    kerning = {}
    kn = root.find("kernings")
    if kn is not None:
        for k in kn:
            kerning[(int(k.get("first")), int(k.get("second")))] = int(k.get("amount"))
    write_font(name, os.path.basename(fnt_path), size, base, line_height - base, line_height, glyphs, ids_needed,
               kerning)


def build_fonts(build, ids_needed):
    ok = True
    for name, filename, size in TTF_FONTS:
        path = find_font(build, filename)
        if not path:
            print(f"!! MISSING font {filename} (put it in assets/fonts or tools/fonts)")
            ok = False
            continue
        build_ttf(name, path, size, ids_needed)
    for name, filename in BMP_FONTS:
        path = find_font(build, filename)
        if not path:
            print(f"!! MISSING font {filename} (put it in assets/fonts or tools/fonts)")
            ok = False
            continue
        build_bmp(name, path, ids_needed)
    return ok


if __name__ == "__main__":
    needed = {"Images": [], "Sounds": []}
    build_fonts(sys.argv[1] if len(sys.argv) > 1 else None, needed)
    print("pictures:", ", ".join(needed["Images"]))
