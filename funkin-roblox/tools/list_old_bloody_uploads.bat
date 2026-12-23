@echo off
cd /d "%~dp0"
where py >nul 2>nul
if %errorlevel%==0 (
  py -3 "%~dp0list_asset_ids.py" characters_SONIC_X_ characters_specialAnims_sonicexe_gotcha_ > "%~dp0..\upload\old_bloody_asset_ids.txt"
) else (
  python "%~dp0list_asset_ids.py" characters_SONIC_X_ characters_specialAnims_sonicexe_gotcha_ > "%~dp0..\upload\old_bloody_asset_ids.txt"
)
echo The list is in upload\old_bloody_asset_ids.txt
pause
