# Funkin Roblox port: title screen, menus and the songs themselves

This is the title screen and main menu from Friday Night Funkin', rebuilt for Roblox so they
move, sound and time things the same way as the real game. They're written from Funkin's
public source code (FunkinCrew/Funkin, game version 0.8.7): `source/funkin/ui/title/TitleState.hx`,
`source/funkin/ui/mainmenu/MainMenuState.hx`, `source/funkin/ui/story/` (StoryMenuState, Level,
LevelTitle, LevelProp), `source/funkin/ui/freeplay/` (FreeplayState, SongMenuItem, DJBoyfriend,
AlbumRoll, LetterSort and the rest), `source/funkin/ui/options/` (OptionsState, PreferencesMenu,
ControlsMenu, OffsetMenu) with `ui/MenuList.hx` and `ui/Prompt.hx`, `source/funkin/play/` (PlayState,
Strumline, notes and hold trails, Scoring, the HUD, PauseSubState, Countdown, the stage) and the
flixel code they use.

It works right now with stand-ins (coloured background, text buttons), so you can
test it before any art is uploaded. Once your remastered art and sounds are
uploaded, they replace the stand-ins automatically.

## What's in here

| Path | What it is |
| --- | --- |
| `FunkinMenu.rbxlx` | A ready-made Roblox place with the menu in it. Open it in Roblox Studio. |
| `src/shared/States/Title.luau` | The title screen (the port of TitleState). The game starts here. |
| `src/shared/States/MainMenu.luau` | The main menu itself (the port of MainMenuState). |
| `src/shared/States/StoryMenu.luau` | The story mode menu (the port of StoryMenuState, with Level, LevelTitle and LevelProp). |
| `src/shared/States/Freeplay/` | The freeplay menu (the port of FreeplayState). `SongMenuItem.luau` is one song capsule, `Parts.luau` holds the DJ, the card on the left, the album, the letter filter and the score, and `SongData.luau` reads your songs. |
| `src/shared/States/Options/` | The options menu (the port of OptionsState): `OptionsMenu`, `PreferencesMenu`, `ControlsMenu` and `OffsetMenu` are its pages, `MenuList`, `Prompt` and `Page` the pieces they share. |
| `src/shared/Engine/Preferences.luau` | Your preferences (downscroll, flashing lights, offset and the rest). Only kept while the game is open for now. |
| `src/shared/States/Play/` | Playing a song (the port of PlayState): `Strumline` is the arrows, notes and holds, `Hud` the health bar, icons, score and rating popups, `Stage` the stage from your stage files, `Character` the characters, `Pause` the pause menu, `SongAudio` the instrumental and vocals, `ChartLoader` and `ChartConverter` your charts (V-Slice, Psych Engine or Codename Engine). |
| `src/shared/States/Results/` | The results screen after a song (the port of ResultState, with ResultScore, TallyCounter and ClearPercentCounter). |
| `src/shared/States/Placeholder.luau` | The "Not built yet" screen for Credits. |
| `src/shared/Scripts/Levels.luau` | Your two level scripts (`scripts/levels/sserafim.hxc` and `weekend1.hxc`) rewritten in Luau: they change the track list text. |
| `src/shared/Engine/` | Small helpers that copy how HaxeFlixel works: sprites and spritesheet animation, Adobe Animate texture atlases, the bold letter font, the beat clock (Conductor), screen flashes, camera, timers and flicker, the black screen wipe, controls, sound, and scores (`Save.luau`). |
| `src/shared/Data/` | Text files, music tempo, every level (`Data/Levels`), every song's details (`Data/Songs`), every chart (`Data/Charts/<song>/<variation>/<difficulty>`), stages (`Data/Stages`) and characters (`Data/Characters`) the game reads (made by the tool). |
| `src/shared/Animate/` | Texture atlas data (made by the tool). |
| `src/shared/Config.luau` | Things you can change: the version text, the button list, flashing lights, where each button goes. |
| `src/shared/AssetIds.luau` | The Roblox IDs of your uploaded images and sounds. Starts as all zeros. |
| `src/client/Main.client.luau` | Starts the title screen when you press Play. |
| `tools/upload_to_roblox.py` | Uploads everything in `upload/` to Roblox 50 at a time and fills in `AssetIds.luau` (double-click `upload_to_roblox.bat`). |
| `tools/build_assets.py` | Turns your game's PNG + XML spritesheets and sounds into files ready to upload. |
| `tools/names.py`, `src/shared/Engine/Names.luau` | The clean names (erect to harder, bf to boy and so on), the same rules in the tool and the game. |
| `tools/menu_manifest.json` | The list of files the title screen and menu need from your game (story mode finds its own from your levels). |
| `upload/` | Your files, already converted and ready to upload to Roblox. |
| `tools/headless_test.luau` | A developer check that runs the screens without Roblox (needs Lune). |
| `ASSETS_NEEDED.md` | That same list, in plain words. |

In Roblox it ends up as:
- `ReplicatedStorage > Funkin` (everything in `src/shared`)
- `StarterPlayer > StarterPlayerScripts > FunkinClient > Main` (the start script)

## Try it now (no art needed)

1. Open `FunkinMenu.rbxlx` in Roblox Studio (File > Open from File).
2. Press Play.
3. On the title screen, press Enter (or tap) to skip the intro, and again to start.
   In the menu, use W/S or the arrow keys to move, Enter, Z or Space to pick, X or Backspace to go back.
   A gamepad works too (D-pad or left stick, A to pick, B to go back). On a phone, tap a
   button once to select it and again to pick it.

Escape can't be used for Back in Roblox, because Roblox keeps it for its own menu.

## Adding your art and sounds

The files from your assets folder are already converted: `upload/images` and `upload/audio`
are ready, and the frame data is already in `src/shared`. You can start at step 3. Run the
tool again yourself only if you change your art:

1. Install Pillow once: `pip install pillow`
2. From this folder, run:
   `python tools/build_assets.py "C:\Users\steph\OneDrive\Documentos\funkin-windows-64bit"`
   It finds each file the menu needs (looking in `mods\` first, then `assets\`), cuts the
   spritesheets into pages Roblox accepts (1024 x 1024 max), writes the frame data into
   `src/shared/Atlases`, `src/shared/Images`, `src/shared/Animate` and `src/shared/Data`, and puts everything to upload into `upload\`.
3. Upload every file in `upload\images` and `upload\audio` to Roblox with
   `tools\upload_to_roblox.bat` (50 at a time; setup steps in `tools/UPLOADER_README.md`).
4. The uploader writes each ID into `src/shared/AssetIds.luau` (or a new `AssetIds.luau`
   next to the `images` folder). The names there match the file names in the `upload` folder.
5. Rebuild the place: `rojo build default.project.json -o FunkinMenu.rbxlx`, then open it again.
   (Or use the Rojo plugin in Studio with `rojo serve` to sync live.)

Any file that's still missing an ID just shows its stand-in, and the Output window says which one.

## How close it is to the original

Title screen, same as Funkin on desktop:
- Waits 1 second, then the menu music fades in over 4 seconds and the intro plays on the beat:
  "The Funkin Crew Inc / presents", "In association with newgrounds" with the logo (normal,
  animated 30% of the time, classic 1%), a random pair from introText.txt, "Friday Night Funkin",
  then a 4 second white flash.
- The logo bumps every beat, Girl dances left and right, "press enter" glows.
- Enter skips the intro. On the title, Enter makes the text flash, a 1 second white flash and the
  confirm sound, and the main menu opens 2 seconds later (pressing again goes right away).
- Coming back from the main menu skips the intro. The secret code plays Girl's ringtone.

Main menu, same as Funkin on desktop:
- Button layout (160 px apart, centred), idle and selected animations at 24 fps, wrap-around.
- Scroll sound at 40% volume, confirm sound, cancel sound.
- Confirm: the button flickers for 1 second, the pink background flashes for 1.1 seconds,
  then the other buttons fade out in 0.4 seconds and the chosen one disappears.
- Camera eases toward the selected button (same 0.06 lerp), background moves at 0.17,
  buttons at 0.4.
- Black fade wipe in (1 s) and out (0.7 s), with the same soft edge.
- Freeplay opens on top of the menu with no wipe, like the original.
- Menu music keeps playing between menus; the menu remembers the last button you picked.

Story mode, same as Funkin on desktop:
- Levels come from your `data/levels`, base weeks first, then any others A to Z. Each one has
  its title picture, its background colour (or picture) and its characters on top.
- Up and Down move between levels: the titles slide with the same easing, the chosen one is
  bright and the others are dimmed, the background colour blends over 0.9 seconds, and the
  track list and the level name in the corner change.
- Left and Right pick Easy, Normal or Hard (the arrows light up while held, the picture drops in).
  Only the difficulties every song in the level has are offered, like the original.
- The characters dance to the menu music; on Accept the title flashes, Boy (or Pico)
  plays his confirm pose, and 1 second later the screen fades to black.
- The score counts down from 12,345,678 like the original, and the menu remembers the last
  level and difficulty.
- The songs themselves aren't built yet, so picking a level opens a "not built yet" screen.

Freeplay, same as Funkin on desktop:
- Opens on top of the main menu: the black bar slides down, the dark cover slides off, the DJ
  plays his intro, then the song list jumps in and the difficulty drops in from the left.
- Every song from your levels, sorted like the original (Random first, then your levels in
  order). Each capsule has the song name (it scrolls when it's too long), the BPM, the
  difficulty rating, the level name, the pixel icon and the favourite heart.
- Up and Down move through the list (holding repeats), Home and End jump to the top and
  bottom. Left and Right change difficulty; Harder and Nightmare show only the songs that have
  them. The album on the right and the OST name change with the song.
- Q and E change the letter filter (All, #, favourites, A-B, C-D and so on). F favourites or
  unfavourites a song, with the heart and sound.
- Your best score and clear % count up in the corner. A song's instrumental plays as a
  preview once its sound is uploaded; Random plays the freeplay random music.
- Enter on a song: the capsule flashes, the DJ and the card play their confirm, and the
  screen fades out. Enter on Random picks a song for you. Back slides everything out and the
  main menu comes back with its music.
- The songs themselves aren't built yet, so picking a song opens the "not built yet" screen.

Options, same as Funkin on desktop:
- The pink background (your menuBG with the original's colour shift baked in), and Preferences,
  Controls, Lag Adjustment, Clear Save Data and Exit, each flickering for 1 second when picked.
- Preferences: Naughtyness, Downscroll, Strumline Background (Left and Right in steps of 10%,
  holding repeats), Flashing Lights, Camera Zooms, Subtitles and Pause on Unfocus, with the
  tick boxes, the description at the bottom and the camera following the cursor.
- Controls: every note, menu, cutscene and freeplay key in two columns. Enter on a key asks you
  to press the new one; Backspace unbinds it, Tab cancels, and the keys you can't unbind are
  protected like the original.
- Lag Adjustment: the offset music starts, the page slides down, Left and Right change the
  global offset, Reset sets it back to 0. Offset Calibration fades in the drums, you tap any key
  to the beat 30 times, arrows rise to the receptor after the first 8, and the average becomes
  your offset ("Try to be a little more consistent" if your taps are all over the place).
- Clear Save Data asks first (Delete or Cancel) and goes back to the title screen.
- Back on Lag Adjustment fades the menu music back in.
- Turning off Flashing Lights already stops the main menu, story mode and freeplay flashes.

Different, because Roblox works differently:
- The title screen's colour shift (left and right change the colours in the original) isn't
  there, because Roblox can't shift an image's hue. Closing the game with Back on the title,
  the idle video and the Newgrounds medal aren't included either.
- Texture atlas colour effects other than see-through and colour multiply (like brightness or filters)
  are skipped; the tool prints a warning if your art uses them.
- The corner version text uses Roblox's Code font (Roblox can't load the VCR OSD Mono font).
  Change it in `Config.luau`.
- Merch can't open the shop page, so it just flashes and comes back.
- On phones it keeps the desktop layout, with tap-to-select. The original's mobile-only back
  and options buttons, gyro tilt and "upgrade" sparkles aren't included.
- Debug shortcuts (chart editor menu, Ctrl+Alt+Shift keys) aren't included.
- Story mode: level scripts are rewritten by hand in `Scripts/Levels.luau` (Roblox can't run
  .hxc files). The stickers when you come back from a song, mouse wheel scrolling and
  Home/End aren't included. Scores only last while the game is open for now.
- Freeplay: the character select screen (the original's Tab key), the instrumental picker,
  rank stamps and sparkles, the "new" tags and the mouse and touch controls aren't included
  yet. Song names use Roblox's Arcade font, and the level names a stand-in for YoureGone,
  because Roblox can't load those fonts.

- Options: the Newgrounds login, gamepad rebinding (keyboard only for now) and saving
  preferences between visits aren't included yet. The description text uses Roblox's Code font.

- Songs: pick a song in Freeplay or a week in story mode and it plays: countdown, both
  strumlines, notes and holds with the original hit windows and scoring, health, the rating and
  combo popups, the chart's events (camera moves and zooms, character animations, scroll
  speed changes), pause (resume, restart, change
  difficulty, practice mode, exit), death with R or at zero health, and scores saved for Freeplay
  and story mode. Keys are W A S D and the arrow keys (change them in Options > Controls).
  All 46 characters are the real ones from your character files: they dance to the beat, sing,
  hold, play their misses, and Girl cheers on combos and drops on a combo break. Dying
  plays the character's real death animations and music, and confirming plays the retry.
  Song stage scripts (.hxc) aren't run.
- Results: at the end of a song (or a whole week in story mode) the screen fades to black and
  the results screen opens, same as Funkin: the "RESULTS!" bar drops in, the ratings and score
  pop in, the score digits shuffle into place, the tallies count up, the clear % counts up
  with its sounds, then the rank (Perfect, Excellent, Great, Good or Loss) scrolls behind
  Boy's or Pico's animation for that rank with its music, "New highscore" when you beat
  your best, and the song name and difficulty scroll along the top. Enter goes back to
  Freeplay (or story mode), with the music speeding up and fading like the original.
  Left out: the rank slam, the stickers on the way back, the clear % flash, and the camera
  pan onto Girl before it (a quick fade is used instead). Pico's results animations draw
  without their blur and glow filters.
- Lag Adjustment > Test: notes come down the strumline in time with the offsets music (a
  double note every 8 beats), and each hit says Perfect, Early or Late by how many ms, with
  the average. Back stops it.

## Song audio

Every song's audio is in `upload/audio`: 150 files, each song's `Inst.ogg` and
`Voices-<character>.ogg`, named `songs_<song>_Inst` and `songs_<song>_Voices-<character>`
(the Harder versions end in `-harder`). The uploader sends them with everything else. Until a
song's sounds have IDs it plays with a silent clock, so it still works and keeps time.
`--no-song-audio` leaves them out if you ever want a quicker run.

A run only redoes pictures and sounds that are new or changed since the last run (it keeps a
record in `.build_cache.json`); a bad file is reported with `!! FAILED` and the rest still builds.
Add `--full` to redo everything.

These come as ONE file each, with the music and every voice mixed together:

- every Pico mix: `songs_<song>_Mix-pico` (Bopeebo, Fresh, DadBattle, Spookeez, South,
  Pico, Philly Nice, Blammed, Cocoa, Eggnog, Senpai, Roses, Ugh, Guns, Stress)
- Winter Horrorland and Monster: `songs_winter-horrorland_Mix`, `songs_monster_Mix`

The game plays a Mix file by itself, so on those songs a missed note doesn't mute the
vocals. Their separate Inst and Voices files are gone. `tools/merge_song_audio.py` makes the
mixes (the build tool runs it; it needs ffmpeg): it adds the tracks at their in-game volume
and only squeezes the few peaks that would go past full volume. To mix more songs, add them
to `MERGE_SONGS` or `MERGE_VARIATIONS` there.

## Clean names

Every name you upload or see in Studio is clean. The tool (`tools/names.py`) and the game
(`Engine/Names.luau`) use the same rules, so file names, `AssetIds` keys, the modules in
`src/shared` and the data inside them all match:

| Funkin's name | Becomes |
| --- | --- |
| erect | harder (the Erect difficulty shows as Harder) |
| girlfriend, gf | girl |
| boyfriend, bf | boy |
| shit | meh (the Shit rating shows as Meh) |
| dipshit | dummy |

On-screen text (like the title screen's intro lines) also loses the words "penis" and "ass";
the rest of each line stays. The list is `DROP_WORDS` in `tools/names.py`.

Only whole parts of a name change, with their case kept: `bfAndGF` becomes `boyAndGIRL`,
`freeplayerect` becomes `freeplayharder`, but `assets` and `classic` stay as they are.

One file name is an exception. Funkin has both `characters/BOYFRIEND` (the old Boyfriend
spritesheet, used by the Christmas Boyfriend) and `characters/bf` (the newer Boyfriend). The
plain rule would turn them into `characters_BOY_1.png` and `characters_boy_1.png`, which Windows
treats as the same file, so unzipping asks to overwrite one with the other. So the old sheet is
named `characters_BOYCLASSIC` instead (`PATH_CLASHES` in `tools/names.py`, matched by
`Engine/Names.luau`). On-screen text that says BOYFRIEND still becomes BOY. The tool now stops
with an error if any two files in `src` or `upload` differ only by capital letters. Your own build keeps its original file names;
the tool renames on the way in, and the first line of each generated module still names the
file it came from.

Charts from other engines are cleaned when the game loads them, so an imported Erect chart
plays as Harder and a Psych `gfVersion` still finds the girl.

The pictures in `upload/images` are your censored versions. Running the tool again on your
build would write its uncensored art over them, so keep a copy of your censored folder, or
put the censored pictures into your build first.

## Charts from other engines (the chart converter)

Every chart is a ModuleScript per difficulty that returns the chart file's own JSON inside
`return [==[ ... ]==]` (`Data/Charts/<song>/<variation>/<difficulty>`). In the game,
`States/Play/ChartConverter.luau` reads it whatever engine it came from:

- **V-Slice** (Funkin 0.3 and later, your remaster): the full chart file or one difficulty.
- **Psych Engine** 0.4 to 0.7, and 1.0 (`psych_v1`), plus the old layout that keeps every
  difficulty in one file (like `data/songs/test/test.json` in your build).
- **Codename Engine** (`strumLines`). Its tempo lives in the song's `meta.json`; the tool copies it in.

Psych and Codename charts bring their own tempo (BPM changes included), characters and stage,
so a song plays from the chart alone. Their events become the game's own:

| From | Becomes |
| --- | --- |
| Psych sections (`mustHitSection`, `gfSection`), Codename "Camera Movement" | FocusCamera |
| "Hey!", "Play Animation" | PlayAnimation |
| "Change Scroll Speed", "Scroll Speed Change" | ScrollSpeed |
| "Add Camera Zoom" | AddCameraZoom (one extra camera bop) |
| Codename "Camera Zoom", "Camera Modulo Change" | ZoomCamera, SetCameraBop |
| Psych note types "Alt Animation", "No Animation", "GF Sing", "Hurt Note" | the note kinds alt, noanim, girl, hurt |

Any other event keeps its name and values, so a stage script could still use it. Notes on a
Codename "extra" strumline (usually Girl's) are left out.

The game also now plays these V-Slice events from your charts, which it skipped before:
PlayAnimation (69 of them across your songs) and ScrollSpeed (16), and every FlxEase curve a
camera, zoom or scroll speed event names.

To bring in songs from a Psych Engine or Codename Engine mod, run the tool with
`--import-charts`:

    python tools/build_assets.py "C:\Users\steph\OneDrive\Documentos\funkin-windows-64bit" --import-charts "C:\path\to\the\mod"

It finds `data/<song>/<song>[-<difficulty>].json` (Psych, with `events.json` merged in) and
`songs/<song>/charts/<difficulty>.json` (Codename), keeps each chart as it is, writes the
song's details to `Data/Songs`, and copies `Inst` and `Voices` into `upload/audio`. The songs
show up in Freeplay (in a hidden level called `imported`, so story mode doesn't list them).
A song whose name is already one of yours gets `-imported` added to its name. Psych and
Codename character and stage files aren't converted, so an imported song needs characters
and a stage your build already has (a missing one shows a stand-in).
