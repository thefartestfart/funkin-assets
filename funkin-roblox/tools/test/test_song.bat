@echo off
rem Plays one song of the port on autoplay (no window) and saves pictures of it.
rem usage:  tools\test\test_song.bat <song id> [variation] [difficulty]
rem   e.g.  tools\test\test_song.bat bopeebo
rem         tools\test\test_song.bat dissonance-remake default hard
rem         tools\test\test_song.bat tormentor harder harder
rem See tools\test\README.md.
setlocal
cd /d "%~dp0..\.."
if "%~1"=="" (
  echo usage: tools\test\test_song.bat ^<song id^> [variation] [difficulty]
  exit /b 1
)
where lune >nul 2>nul || if not exist lune.exe (
  echo Lune isn't installed: put lune.exe in this funkin-roblox folder ^(see tools\test\README.md^).
  exit /b 1
)
where python >nul 2>nul || (
  echo Python isn't installed or isn't on PATH ^(see tools\test\README.md^).
  exit /b 1
)
set "PLAY_SONG=%~1"
set "PLAY_VAR=%~2"
if "%PLAY_VAR%"=="" set "PLAY_VAR=default"
set "PLAY_DIFF=%~3"
if not exist test-output mkdir test-output
set "OUT=test-output\%PLAY_SONG%-%PLAY_VAR%"
echo Playing %PLAY_SONG% (%PLAY_VAR%) on autoplay. This takes a minute or two...
lune run tools/test/song_test.luau . "%OUT%" > "%OUT%-log.txt" 2>&1
if errorlevel 1 (
  echo The song stopped with an error. The last lines of %OUT%-log.txt:
  powershell -NoProfile -Command "Get-Content -Tail 25 '%OUT%-log.txt'"
  exit /b 1
)
python tools\test\make_pictures.py "%OUT%"
if errorlevel 1 exit /b 1
echo Done. The pictures are in %OUT%
start "" "%OUT%"
