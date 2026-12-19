@echo off
rem SUNFLOWER.EXE - terminal edition. Uses the PowerShell that ships with Windows.

if not exist "%~dp0sunflower.ps1" (
    echo ERROR: sunflower.ps1 was not found in "%~dp0"
    echo Make sure sunflower.ps1 is in the same folder as this .bat file.
    pause
    exit /b 1
)

mode con: cols=120 lines=36 >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0sunflower.ps1"
if errorlevel 1 pause