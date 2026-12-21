@echo off
title Funkin Roblox: share assets with your game
cd /d "%~dp0"
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0share_assets_with_game.py" %*
) else (
  python "%~dp0share_assets_with_game.py" %*
)
echo.
pause
