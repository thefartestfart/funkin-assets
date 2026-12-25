How src/shared/Versus/Placement.luau was made (dev only):
1. The headless test harness drew every multiplayer character, and each background's own
   characters, alone on a clear canvas (CHARBOX mode; see harness_charbox_note.txt).
2. measure.py found the box of drawn pixels in each picture and turned it back into stage units.
3. gen_placement.py wrote those boxes into Placement.luau.
Run again after adding a character or a background to Versus/Config.luau.
Since 2026-12-25 the harness draws each character zoomed out far enough to fit it whole
(zoom = min(0.5, 1100 / box width, 620 / box height)), and prints the zoom with 5 decimals:
at a fixed 0.5 a very big character (Tricky Hellclown) was cut off and measured too small.
Stage names with spaces are left out (those backgrounds are measured live in the game).
