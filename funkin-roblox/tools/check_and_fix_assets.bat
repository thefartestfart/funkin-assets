@echo off
title Funkin Roblox: check every picture and sound
cd /d "%~dp0"
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" --check %*
) else (
  python "%~dp0upload_to_roblox.py" --check %*
)
echo.
pause
