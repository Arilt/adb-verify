@echo off
setlocal enabledelayedexpansion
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
    echo [*] Detecting phone IP via USB adb...
    set RAW=
    for /f "tokens=2" %%a in ('%ADB% -d shell ip -4 addr show wlan0 ^| findstr inet') do set RAW=%%a
    if "!RAW!"=="" (
        echo [!] No IP found. Make sure USB is connected and phone is on WiFi.
        echo     Or run: cast.bat 192.168.1.100
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
)

echo [*] Phone IP: %IP%
%ADB% connect %IP%:%PORT% >nul 2>&1
echo [*] Starting scrcpy on %IP%:%PORT% ...
"%SCRCPY%" -s %IP%:%PORT% --max-size=1080 --stay-awake
