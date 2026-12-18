@echo off
title Funkin Roblox uploader
cd /d "%~dp0"
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" %*
) else (
  python "%~dp0upload_to_roblox.py" %*
)
echo.
pause
