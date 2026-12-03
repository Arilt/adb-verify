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
    rem 1) an already-connected :5555 device wins (USB may be temporarily
    rem    away right after adbd restart in workflow phase 4)
    set "CONNECTED="
    for /f "tokens=1,2" %%a in ('%ADB% devices 2^>nul ^| findstr ":5555"') do if "%%b"=="device" set "CONNECTED=%%a"
    if not "!CONNECTED!"=="" (
        for /f "tokens=1 delims=:" %%c in ("!CONNECTED!") do set "IP=%%c"
        echo [i] Found existing wireless device !CONNECTED! - using it.
        goto :have_ip
    )
    echo [*] Detecting phone IP via USB adb...
    set RAW=
    for /f "tokens=2" %%a in ('%ADB% -d shell ip -4 addr show wlan0 ^| findstr inet') do set RAW=%%a
    if "!RAW!"=="" (
        echo [!] No IP found. Make sure USB is connected and phone is on WiFi.
        echo     Or run: wifi-adb.bat ^<phone IP^>
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
)

:have_ip
echo [*] Phone IP: %IP%
echo [*] Connecting %IP%:%PORT% ...
%ADB% connect %IP%:%PORT%
echo.
%ADB% devices
echo.
echo [i] Done. If you see "%IP%:%PORT%   device", wireless adb is ready.
if not defined WF_NOPAUSE pause
