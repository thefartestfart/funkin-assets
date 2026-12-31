@echo off
title Funkin Roblox uploader: Vs Sonic.exe Unofficial only
cd /d "%~dp0"
rem Uploads only the Vs Sonic.exe Unofficial pictures and sounds (names with "unoff" in them), to any
rem account you pick. It keeps its own progress file and writes upload\AssetIds_unofficial.luau:
rem paste that into ReplicatedStorage > Funkin > AssetIdsUnofficial in FunkinMenu.rbxlx, then publish.
rem Add --check to have Roblox check the uploads first. The regular uploader still sends everything.
set ARGS=--match unoff --ask-account --progress upload_progress_unofficial.json --luau AssetIds_unofficial.luau --rejected-out rejected_assets_unofficial.txt
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" %ARGS% %*
) else (
  python "%~dp0upload_to_roblox.py" %ARGS% %*
)
echo.
pause
