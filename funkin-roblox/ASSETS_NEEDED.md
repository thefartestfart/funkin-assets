# Files the title screen, the menus and the songs need from your game

Paths are inside your build folder (`funkin-windows-64bit`). In a normal Funkin build they're
under `assets\`; if your remaster keeps them in a mod, the tool also looks in `mods\<mod name>\`
with the same paths after it.

## Spritesheets (each one is a .png and a .xml with the same name)

| File | Animations it must have |
| --- | --- |
| `assets/images/mainmenu/storymode.png` + `.xml` | `storymode idle`, `storymode selected` |
| `assets/images/mainmenu/freeplay.png` + `.xml` | `freeplay idle`, `freeplay selected` |
| `assets/images/mainmenu/merch.png` + `.xml` | `merch idle`, `merch selected` (skip if you remove Merch in Config.luau) |
| `assets/images/mainmenu/options.png` + `.xml` | `options idle`, `options selected` |
| `assets/images/mainmenu/credits.png` + `.xml` | `credits idle`, `credits selected` |

## Pictures

| File | What it is |
| --- | --- |
| `assets/images/menuBG.png` | The yellow menu background |
| `assets/images/menuBGMagenta.png` | The pink background that flashes when you pick something |

## Sounds and music

| File | When it plays |
| --- | --- |
| `assets/sounds/scrollMenu.ogg` | Moving up or down (at 40% volume) |
| `assets/sounds/confirmMenu.ogg` | Picking a button |
| `assets/sounds/cancelMenu.ogg` | Going back |
| `assets/music/freakyMenu/freakyMenu.ogg` | Menu music, loops |

That's 11 files for the main menu (9 if Merch is removed).

## Title screen

| File | What it is |
| --- | --- |
| `assets/images/logoBumpin.png` + `.xml` | The big logo. Animation `logo bumpin` |
| `assets/images/gfDanceTitle.png` + `.xml` | Girl on the speakers. Frames `gfDance0000` to `gfDance0030` |
| `assets/images/fonts/bold.png` + `.xml` | The bold letters used for the intro lines |
| `assets/images/newgrounds_logo.png` | Newgrounds logo (shown most of the time) |
| `assets/images/newgrounds_logo_animated.png` | Two-frame animated logo, 600 px per frame side by side (30% of the time) |
| `assets/images/newgrounds_logo_classic.png` | Old logo (1% of the time) |
| `assets/images/title-screen-text/` | The "press enter" text: an Adobe Animate export, so a folder with `Animation.json` and the `spritemap` files. It needs frame labels `Idle` and `Confirm` |
| `assets/data/introText.txt` | The random lines, one pair per line, split with `--` |
| `assets/music/freakyMenu/freakyMenu-metadata.json` | The menu music's tempo, so the intro lands on the beat (102 bpm in the base game) |
| `assets/music/girlfriendsRingtone/girlfriendsRingtone.ogg` | Plays after the secret code (left right left right up down up down) |

If your remaster's `introText.txt` or tempo file is missing, the game still runs: it shows
"intro text / goes here" and uses 102 bpm.

## Story mode

The tool reads these by itself, so there's nothing to list by hand:

| File | What for |
| --- | --- |
| `data/levels/*.json` | Every level: its name, title picture, songs, background and characters |
| `data/songs/<song>/<song>-metadata.json` (and `-metadata-erect.json`) | Song names and which difficulties each song has |
| `images/storymenu/titles/<level>.png` | Each level's title |
| `images/storymenu/props/<name>.png` + `.xml` | The characters on top (the ones your levels use) |
| `images/storymenu/ui/arrows.png` + `.xml` | The difficulty arrows |
| `images/storymenu/difficulties/easy.png`, `normal.png`, `hard.png` | The difficulty pictures |

With your assets folder, the main menu, title and story mode take 81 of those files. Big pictures get
split or packed into 1024 px pages for Roblox, and Girl's dance takes one page per frame.

## Freeplay

The tool reads these by itself too:

| File | What for |
| --- | --- |
| `data/ui/freeplay/styles/bf.json` and `data/ui/freeplay/albums/*.json` | Colours, the background picture and each album |
| `images/freeplay/` | The card, the capsules, the numbers, the selectors, the letter filter, the difficulty pictures, the heart, the score and the background (the tool cuts the background's left edge at an angle, like the original) |
| `images/freeplay/icons/*.png` | The pixel icons on the capsules |
| `images/freeplay/freeplay-boyfriend/` and `images/freeplay/albumRoll/` | The DJ and the albums (Adobe Animate exports) |
| `images/fonts/freeplay-clear.png` + `.xml` | The clear % numbers |
| `sounds/fav.ogg`, `sounds/unfav.ogg`, `music/freeplayRandom/freeplayRandom.ogg` | Favourite sounds and the Random preview music |

Optional: to hear a song's preview while it's selected, upload `songs/<song>/Inst.ogg` and add it to
`AssetIds.Sounds` as `songs_<song>_Inst` (or `songs_<song>_Inst-harder` for Harder). Without it the
list stays quiet, like a song with no preview.

## Options

| File | What for |
| --- | --- |
| `images/menuBG.png` | The options background (the tool tints it pink, the same as the original's colour shader) |
| `images/checkboxThingie.png` + `.xml` | The tick boxes in Preferences (`Check Box unselected`, `Check Box selecting animation`) |
| `images/fonts/default.png` + `.xml` | The small letters: number values, key names and the Controls keys |
| `images/latencyArrow.png`, `images/latencyReceptor.png` | The arrows and the receptor in Lag Adjustment |
| `music/offsetsLoop/offsetsLoop.ogg`, `music/offsetsLoop/drumsLoop.ogg` | The Lag Adjustment music and the drums you tap along to |

## Songs (gameplay)

The tool finds these itself from your charts, stages and characters, so there's nothing to list
by hand. It takes:

| Files | What for |
| --- | --- |
| `data/songs/<song>/*-chart*.json`, `*-metadata*.json` | Every chart and its details (already converted into `src/shared/Data/Charts`) |
| `data/stages/*.json` and the pictures each stage names | The stages behind the songs |
| `images/notes`, `noteStrumline`, `NOTE_hold_assets`, `noteSplashes`, `holdCover*` | The arrows, notes and holds |
| `images/healthBar.png`, `images/icons/icon-*.png` | The health bar and the character icons |
| `images/ui/popup/funkin/*`, `images/ui/countdown/funkin/*` | Sick, good, bad, meh, the combo numbers and the countdown |
| `sounds/gameplay/countdown/funkin/intro*.ogg`, `sounds/missnote1-3.ogg` | The countdown and miss sounds |
| `music/breakfast/breakfast.ogg` | The pause menu music |
| `sounds/gameplay/gameover/fnf_loss_sfx.ogg`, `music/gameplay/gameover/gameOver*.ogg` | Game over |
| `data/characters/*.json` and the spritesheets or texture atlases each one names | All 46 characters, with their dances, singing, holds, cheers and deaths |
| `images/resultScreen/` (results, ratingsPopin, scorePopin, soundSystem, highscoreNew, the score and tally numbers, clearPercent, rankText, diff_*, topBarBlack, tardlingSpritesheet) | The results screen after a song |
| `data/players/*.json` and the results animations they name (`resultScreen/results-bf`, `results-pico`, `resultsPERFECT`) | Boy's and Pico's results animations for each rank |
| `music/results*/` | The results music for each rank, with its intro where there is one |
| `songs/<song>/Inst.ogg`, `Voices-*.ogg` | The music itself (150 files, 17 of them one mixed file per song; see Song audio in the README) |

With your assets folder, the upload folder now holds 1,275 files (1,091 pictures and 184 sounds,
150 of them song audio). File names there are the clean ones (see Clean names in the README).

If your remaster added more buttons, add them to `Config.MENU_ITEMS` and to
`tools/menu_manifest.json` with the same name as their spritesheet.
