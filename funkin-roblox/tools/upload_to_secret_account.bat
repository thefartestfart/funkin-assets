@echo off
title Funkin Roblox uploader (secret account)
cd /d "%~dp0"
rem Uploads everything to the secret account 3692890386 with its own progress file and its own
rem AssetIds_secret.luau, so the main account's upload_progress.json and AssetIds.luau are never touched.
rem Files rejected on the main account (rejected_assets.txt) and the ones in secret_account_skip.txt are never sent.
set ARGS=--user 3692890386 --progress upload_progress_secret.json --luau AssetIds_secret.luau --rejected-out rejected_assets_secret.txt --skip-list rejected_assets.txt --skip-list secret_account_skip.txt
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0upload_to_roblox.py" %ARGS% %*
) else (
  python "%~dp0upload_to_roblox.py" %ARGS% %*
)
echo.
echo The secret account's IDs are in upload\AssetIds_secret.luau
pause
