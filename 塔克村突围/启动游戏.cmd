@echo off
cd /d "%~dp0"
if exist "builds\TuckerVillage.exe" (
    start "" /D "%~dp0builds" "%~dp0builds\TuckerVillage.exe"
    exit /b
)
if exist ".tools\godot\Godot_v4.6.2-stable_win64.exe" (
    start "" "%~dp0.tools\godot\Godot_v4.6.2-stable_win64.exe" --path "%~dp0game"
    exit /b
)
echo Game runtime not found. See README.md for setup instructions.
pause
