@echo off
title TEST ONLY: Vs Sonic.exe Unofficial pictures on another account
cd /d "%~dp0"
rem TEST ONLY. This is for trying the Vs Sonic.exe Unofficial pictures and sounds on ANOTHER account
rem (names with "unoff" in them). Its IDs go into upload\AssetIds_test_account.luau, which the game
rem never uses: don't paste it anywhere. The game's uploads go through upload_to_roblox.bat --check.
set ARGS=--match unoff --ask-account --progress upload_progress_unofficial.json --luau AssetIds_test_account.luau --rejected-out rejected_assets_unofficial.txt
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" %ARGS% %*
) else (
  python "%~dp0upload_to_roblox.py" %ARGS% %*
)
echo.
pause
