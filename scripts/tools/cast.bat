@echo off
setlocal enabledelayedexpansion
rem scrcpy on Windows may switch the console output code page to UTF-8.
rem Save the caller's code page and restore it after scrcpy exits.
for /f "tokens=*" %%C in ('chcp') do for %%D in (%%C) do set "_CAST_OLD_CP=%%D"
if not defined _CAST_OLD_CP set "_CAST_OLD_CP=936"
call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)
set "SCRCPY=%~dp0..\..\platform-tools\scrcpy.exe"
if not exist "%SCRCPY%" (
    echo [!] scrcpy.exe not found at: %SCRCPY%
    echo     scrcpy is NOT part of the adb auto-download.
    echo     Please copy scrcpy.exe plus its DLLs into the platform-tools folder.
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
        echo     Or run: cast.bat ^<phone IP^>
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
)

:have_ip
echo [*] Phone IP: %IP%
%ADB% connect %IP%:%PORT% >nul 2>&1
echo [*] Starting scrcpy on %IP%:%PORT% ...
"%SCRCPY%" -s %IP%:%PORT% --max-size=1080 --stay-awake
rem Restore the caller's console code page after scrcpy exits.
chcp %_CAST_OLD_CP% >nul 2>&1
