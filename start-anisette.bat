@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Anisette v3 - Start

rem ============================================================
rem  Anisette v3 self-hosted - start server + Cloudflare tunnel
rem  + local catalog server for downloading anisette-servers.json.
rem  Docker volumes are never removed. All logic is in lib\start.ps1.
rem ============================================================

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\start.ps1"
set "EXITCODE=%ERRORLEVEL%"

if /i not "%ANISETTE_NO_PAUSE%"=="1" (
    echo %CMDCMDLINE% | find /i "%~nx0" >nul 2>&1
    if not errorlevel 1 (
        echo.
        pause
    )
)
exit /b %EXITCODE%
