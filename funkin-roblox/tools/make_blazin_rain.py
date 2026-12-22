"""Makes upload/images/weekend1_phillyBlazin_rain_1.png: one tile of Blazin's rain streaks.

rain.frag (RuntimeRainShader, used by stages/phillyBlazin.hxc) draws its drops procedurally; Roblox has
no shaders, so the game tiles this picture in four layers instead (States/Play/Blazin.luau).
The tile is rain.frag's rainDist at layer scale 1 and intensity 0.5: cells 36 x 1200 stage px, drops
in 45% of them, each drop's strength 1 - exp(5 r) inside max(0.8 ax, 0.5 ay) - 0.1 < 0, leaning by
the shader's 0.1 shear. 1 px of the picture = 3 stage px. White, with the strength in the alpha.
Run: python3 -I tools/make_blazin_rain.py
"""
import os, random
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "upload", "images", "weekend1_phillyBlazin_rain_1.png")
WPX = 3.0
COLS, ROWS = 32, 2
CW, CH = 36.0, 1200.0
W = int(COLS * CW / WPX)
H = int(ROWS * CH / WPX)


def main():
    random.seed(7)
    acc = np.zeros((H, W), np.float32)
    ys, xs = np.mgrid[0:H, 0:W].astype(np.float32)
    ss = 3
    for c in range(COLS):
        shift = (c % 2) * 0.5 + (random.random() - 0.5) * 0.3
        for r in range(ROWS):
            if random.random() < 0.55:
                continue
            cx = (c + 0.5 + (random.random() * 2 - 1) * 0.35) * CW
            cy = (r + 0.5 + shift) * CH
            for sy in range(ss):
                for sx in range(ss):
                    wx = (xs + (sx + 0.5) / ss) * WPX
                    wy = (ys + (sy + 0.5) / ss) * WPX
                    dy = (wy - cy + H * WPX / 2) % (H * WPX) - H * WPX / 2
                    dx = wx - (cx - 0.1 * dy)
                    dx = (dx + W * WPX / 2) % (W * WPX) - W * WPX / 2
                    rr = np.maximum(np.abs(dx) / CW * 0.8, np.abs(dy) / CH * 0.5) - 0.1
                    acc += np.where(rr < 0, 1 - np.exp(rr * 5), 0) / (ss * ss)
    a = np.clip(acc / (1 - np.exp(-0.5)), 0, 1)
    img = np.zeros((H, W, 4), np.uint8)
    img[..., :3] = 255
    img[..., 3] = (a * 255).astype(np.uint8)
    Image.fromarray(img, "RGBA").save(OUT)
    print("wrote", OUT, W, "x", H)


if __name__ == "__main__":
    main()
