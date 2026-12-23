@echo off
chcp 65001 >nul 2>&1
title Office Laptop Setup v2.0

:: Admin elevation
net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Requesting administrator rights...
    powershell -Command "Start-Process cmd -ArgumentList '/c \"\"%~f0\"\" %*' -Verb RunAs"
    exit /b
)

echo.
echo  ===========================================================
echo   OFFICE LAPTOP SETUP v2.0
echo   Windows 11 Optimization for Office Workstations
echo  ===========================================================
echo.
echo   Usage:
echo     run.bat          Interactive menu (choose what to run)
echo     run.bat all      Run everything automatically
echo.

set "ARG="
if /i "%~1"=="all" set "ARG=-Mode all"

powershell -ExecutionPolicy Bypass -File "%~dp0office-setup.ps1" %ARG%

echo.
echo  Press any key to close...
pause >nul
