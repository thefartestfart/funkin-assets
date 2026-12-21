How src/shared/Versus/Placement.luau was made (dev only):
1. The headless test harness drew every multiplayer character, and each background's own
   characters, alone on a clear canvas (CHARBOX mode; see harness_charbox_note.txt).
2. measure.py found the box of drawn pixels in each picture and turned it back into stage units.
3. gen_placement.py wrote those boxes into Placement.luau.
Run again after adding a character or a background to Versus/Config.luau.
