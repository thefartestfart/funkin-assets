"""Writes States/Play/UnofficialColors.luau: each Unofficial character's health bar colour (Psych's
healthbar_colors, from unoff_convert.py) and where each health bar frame's slot sits (unoff_ui.py).

usage: unoff_colors.py <unoff_barcolors.json> <unoff_ui.py's output> <out .luau>
"""
import json
import re
import sys

colors = json.load(open(sys.argv[1]))
slots = re.findall(r'(\["[^"]+"\] = \{ w = \d+, h = \d+, slot = [\d.]+ \}),', open(sys.argv[2]).read())
lines = ["--!strict", "-- Written by tools/unoff_colors.py (the asset rebuild for Vs Sonic.exe Unofficial); don't edit by hand.",
         "-- bars: each character's health bar colour (Psych's healthbar_colors)",
         "-- slots: each health bar frame's size (images/unoff/hud/frame_<name>) and how far down its bar's slot is centred", "",
         "return {", "\tbars = {"]
for cid in sorted(colors):
    r, g, b = (max(0, min(255, int(v))) for v in colors[cid][:3])
    lines.append(f'\t\t["{cid}"] = Color3.fromRGB({r}, {g}, {b}),')
lines += ["\t},", "\tslots = {"]
for entry in slots:
    lines.append(f'\t\t{entry},')
lines += ["\t},", "}", ""]
open(sys.argv[3], "w").write("\n".join(lines))
print("colours", len(colors), "frames", len(slots))
