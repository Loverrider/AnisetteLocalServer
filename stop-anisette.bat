@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Anisette v3 - Stop

rem ============================================================
rem  Anisette v3 self-hosted - stop catalog server, tunnel and container.
rem  NEVER runs docker rm, docker volume rm or docker system prune.
rem  All logic is in lib\stop.ps1.
rem ============================================================

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0lib\stop.ps1"
set "EXITCODE=%ERRORLEVEL%"

if /i not "%ANISETTE_NO_PAUSE%"=="1" (
    echo %CMDCMDLINE% | find /i "%~nx0" >nul 2>&1
    if not errorlevel 1 (
        echo.
        pause
    )
)
exit /b %EXITCODE%
