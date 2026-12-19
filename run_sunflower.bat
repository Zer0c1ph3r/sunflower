@echo off
rem SUNFLOWER.EXE - terminal edition. Uses the PowerShell that ships with Windows.
mode con: cols=120 lines=36 >nul 2>&1
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0sunflower_matrix.ps1"
