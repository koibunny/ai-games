@echo off
chcp 65001 >nul
cd /d "%~dp0"
if exist ".venv\Scripts\python.exe" (
  ".venv\Scripts\python.exe" "bullet_rogue.py"
) else (
  python "bullet_rogue.py"
)
if errorlevel 1 pause
