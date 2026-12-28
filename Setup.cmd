@echo off
setlocal
where.exe pwsh.exe >nul 2>&1
if errorlevel 1 (
    echo PowerShell 7 is required. See README.md or https://aka.ms/powershell
    pause
    exit /b 1
)
pwsh.exe -NoLogo -NoProfile -STA -File "%~dp0ArcFix.ps1"
if errorlevel 1 (
    pause
    exit /b 1
)
