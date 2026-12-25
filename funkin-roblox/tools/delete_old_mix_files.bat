@echo off
title Funkin: remove the one-file audio of the songs that go back to separate files
cd /d "%~dp0..\upload\audio"
rem These songs play from their separate music and vocals again (already on your account).
if exist "songs_chaos_Mix.ogg" del "songs_chaos_Mix.ogg"
if exist "songs_cycles_Mix.ogg" del "songs_cycles_Mix.ogg"
if exist "songs_darnell_Mix-boy.ogg" del "songs_darnell_Mix-boy.ogg"
if exist "songs_darnell_Mix-harder.ogg" del "songs_darnell_Mix-harder.ogg"
if exist "songs_darnell_Mix.ogg" del "songs_darnell_Mix.ogg"
if exist "songs_dpz_beathoven_Mix.ogg" del "songs_dpz_beathoven_Mix.ogg"
if exist "songs_dpz_hairball_Mix-harder.ogg" del "songs_dpz_hairball_Mix-harder.ogg"
if exist "songs_dpz_hairball_Mix.ogg" del "songs_dpz_hairball_Mix.ogg"
if exist "songs_hide-and-seek-v5_Mix.ogg" del "songs_hide-and-seek-v5_Mix.ogg"
if exist "songs_improbable-outset_Mix.ogg" del "songs_improbable-outset_Mix.ogg"
if exist "songs_milf_Mix.ogg" del "songs_milf_Mix.ogg"
if exist "songs_too-slow_Mix-harder.ogg" del "songs_too-slow_Mix-harder.ogg"
if exist "songs_too-slow_Mix.ogg" del "songs_too-slow_Mix.ogg"
if exist "songs_triple-trouble_Mix.ogg" del "songs_triple-trouble_Mix.ogg"
if exist "songs_triple-trouble_Mix_part2.ogg" del "songs_triple-trouble_Mix_part2.ogg"
if exist "songs_smoke-and-mirrors_Mix.ogg" del "songs_smoke-and-mirrors_Mix.ogg"
if exist "songs_hellclown_Mix.ogg" del "songs_hellclown_Mix.ogg"
echo Done.
pause
