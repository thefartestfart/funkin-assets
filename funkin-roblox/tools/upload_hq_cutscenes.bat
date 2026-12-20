@echo off
title Funkin Roblox uploader (high quality cutscenes)
cd /d "%~dp0"
echo Uploads the high quality cutscene pictures (upload\cutscenes_hq), for Options ^> HQ Cutscenes.
echo The normal uploader sends the light cutscene pictures; this one is only needed for the high quality ones.
echo.
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" --only cutscenes_hq %*
) else (
  python "%~dp0upload_to_roblox.py" --only cutscenes_hq %*
)
echo.
pause
