"""Writes src/shared/Data/IconBoxes.luau: for every Freeplay pixel icon and health icon, the box of
its first frame that actually has paint in it (alpha > 0), in that frame's own box (fw x fh).

The multiplayer lobby uses it to stand every character's icon in the same spot at the same size,
whatever empty space its picture has around it.
Run after build_assets.py: python3 -I tools/make_icon_boxes.py
"""
import os, re
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.join(HERE, "..")
SHARED = os.path.join(ROOT, "src", "shared")
UP = os.path.join(ROOT, "upload", "images")

FRAME_RE = re.compile(r'\{ name = "([^"]*)", page = (\d+), x = (-?[\d.]+), y = (-?[\d.]+), w = (-?[\d.]+), h = (-?[\d.]+), '
                      r'ox = (-?[\d.]+), oy = (-?[\d.]+), ow = (-?[\d.]+), oh = (-?[\d.]+), fw = (-?[\d.]+), fh = (-?[\d.]+)')
PAGE_RE = re.compile(r'\{ key = "([^"]*)", w = (\d+), h = (\d+) \}')
TILE_RE = re.compile(r'\{ key = "([^"]*)", x = (\d+), y = (\d+), w = (\d+), h = (\d+) \}')
SRC_RE = re.compile(r'source = "([^"]*)"')
SCALE_RE = re.compile(r'scale = ([\d.]+)')


def alpha_box(img):
    a = img.getchannel("A") if "A" in img.getbands() else None
    if a is None:
        return (0, 0, img.width, img.height)
    return a.point(lambda v: 255 if v > 8 else 0).getbbox()


def atlas_box(text):
    pages = PAGE_RE.findall(text)
    frames = FRAME_RE.findall(text)
    if not pages or not frames:
        return None
    # the first idle frame, or the first frame
    pick = next((f for f in frames if f[0].lower().startswith("idle")), frames[0])
    name, page, x, y, w, h, ox, oy, ow, oh, fw, fh = pick
    sc = float((SCALE_RE.search(text) or [None, "1"])[1])
    key = pages[int(page) - 1][0]
    path = os.path.join(UP, key + ".png")
    if not os.path.exists(path):
        return None
    im = Image.open(path).convert("RGBA")
    x, y, w, h = int(float(x)), int(float(y)), int(float(w)), int(float(h))
    crop = im.crop((x, y, x + w, y + h))
    b = alpha_box(crop)
    if not b:
        return None
    # page pixels -> game pixels inside the trimmed picture -> the frame box
    kx = float(ow) / max(w, 1)
    ky = float(oh) / max(h, 1)
    return (float(ox) + b[0] * kx, float(oy) + b[1] * ky, float(ox) + b[2] * kx, float(oy) + b[3] * ky, float(fw), float(fh))


def image_box(text):
    tiles = TILE_RE.findall(text)
    m_w = re.search(r"width = (\d+)", text)
    m_h = re.search(r"height = (\d+)", text)
    if not tiles or not m_w:
        return None
    W, H = int(m_w.group(1)), int(m_h.group(1))
    canvas = Image.new("RGBA", (W, H))
    for key, x, y, w, h in tiles:
        p = os.path.join(UP, key + ".png")
        if not os.path.exists(p):
            return None
        canvas.paste(Image.open(p).convert("RGBA"), (int(x), int(y)))
    b = alpha_box(canvas)
    if not b:
        return None
    return (b[0], b[1], b[2], b[3], W, H)


def main():
    out = {}
    for folder, kind in (("Atlases/freeplay/icons", "atlas"), ("Images/freeplay/icons", "image"), ("Atlases/icons", "atlas")):
        d = os.path.join(SHARED, folder)
        if not os.path.isdir(d):
            continue
        for fn in sorted(os.listdir(d)):
            if not fn.endswith(".luau"):
                continue
            text = open(os.path.join(d, fn), encoding="utf-8").read()
            src = SRC_RE.search(text)
            if not src:
                continue
            box = atlas_box(text) if kind == "atlas" else image_box(text)
            if box:
                out[src.group(1)] = box
    lines = [
        "-- Made by tools/make_icon_boxes.py. Don't edit by hand; run the tool again.",
        "-- For each icon picture (by its source path): the painted part of its first frame, as",
        "-- { left, top, right, bottom, frameWidth, frameHeight } in game pixels inside that frame's box.",
        "return {",
    ]
    for k in sorted(out):
        b = out[k]
        lines.append('\t["%s"] = { %s },' % (k, ", ".join("%g" % round(v, 2) for v in b)))
    lines.append("}")
    p = os.path.join(SHARED, "Data", "IconBoxes.luau")
    open(p, "w", encoding="utf-8").write("\n".join(lines) + "\n")
    print("wrote", p, len(out), "icons")


if __name__ == "__main__":
    main()
