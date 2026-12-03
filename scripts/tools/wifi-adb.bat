@echo off
setlocal enabledelayedexpansion
call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)
set PORT=5555
set IP=%~1

if "%IP%"=="" (
    echo [*] Detecting phone IP via USB adb...
    set RAW=
    for /f "tokens=2" %%a in ('%ADB% -d shell ip -4 addr show wlan0 ^| findstr inet') do set RAW=%%a
    if "!RAW!"=="" (
        echo [!] No IP found. Make sure USB is connected and phone is on WiFi.
        echo     Or run: wifi-adb.bat 192.168.1.100
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
)

echo [*] Phone IP: %IP%
echo [*] Connecting %IP%:%PORT% ...
%ADB% connect %IP%:%PORT%
echo.
%ADB% devices
echo.
echo [i] Done. If you see "%IP%:%PORT%   device", wireless adb is ready.
if not defined WF_NOPAUSE pause
