# Song tester

This plays one song of the port on autoplay, with no window, and saves pictures of a few moments. It
runs the game's own code with stand-ins for Roblox and reads the files in this folder, so you don't
have to upload anything first. You can't play it yourself. Use Roblox Studio for that.

## What to install (once)

1. **Lune**, which runs the game code. Download the Windows zip from
   https://github.com/lune-org/lune/releases (version 0.8 or newer), unzip `lune.exe`, and put it
   in a folder that's on your PATH. You can also put it right in this `funkin-roblox` folder.
2. **Python 3** from https://www.python.org/downloads/. Tick "Add Python to PATH" in the installer.
3. **Pillow**, which makes the pictures. Open Command Prompt and run:

   ```
   python -m pip install pillow
   ```

## Test a song

Open Command Prompt in the `funkin-roblox` folder and run:

```
tools\test\test_song.bat bopeebo
```

It takes a minute or two. Then the pictures open in `test-output\bopeebo-default`.

You can also name a variation and a difficulty:

```
tools\test\test_song.bat dissonance-remake default hard
tools\test\test_song.bat tormentor harder harder
```

- **Song ids** are the folder names in `src\shared\Data\Charts`.
- **Variations** are the folders inside a song's folder (`default`, `harder`, `pico`, ...).
- **Difficulties** are the file names inside a variation's folder (`easy`, `normal`, `hard`, ...).

## What you get

- `start.png`, `middle.png` and `late.png`: the song at steps 64, 256 and 512 (4 steps = 1 beat).
- `test-output\<song>-<variation>-log.txt`: what happened. The score, misses and characters are
  on the lines that start with `start`, `middle` and `late`, and any errors or warnings are at the end.

To save other moments, set `SHOTS` first. Each item is a name and a step:

```
set SHOTS=intro:16,drop:640
tools\test\test_song.bat bopeebo
```

## Good to know

- The autoplayer hits most notes and misses some on purpose, so you see ratings and misses too.
- The pictures are a close preview, not exact. Text uses a stand-in font, and blend effects look
  plainer than in Roblox.
- There's no sound. Songs play silently.
- It uses the pictures in `upload\images`, the same files the uploader sends to Roblox.
