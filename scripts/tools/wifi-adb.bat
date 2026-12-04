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
echo [*] Waiting for adb authorization if a confirmation dialog appears...
set "WIFI_DEV=%IP%:%PORT%"
set /a AUTH_TRIES=0
:wait_auth
%ADB% -s %WIFI_DEV% get-state >nul 2>&1
if not errorlevel 1 goto :auth_ok
set /a AUTH_TRIES+=1
if %AUTH_TRIES% GTR 20 (
    echo [WARN] Still unauthorized. Click Allow on the phone, then run wifi-adb.bat again.
    goto :auth_done
)
timeout /t 3 /nobreak >nul
goto :wait_auth
:auth_ok
if defined WF_KEY_ENSURED (
    echo [i] 本机公钥已由工作流固化，跳过重复检查。
) else (
    call "%~dp0..\..\lib\_ensure_local_auth.bat" "%WIFI_DEV%"
    if errorlevel 1 echo [WARN] Local key persistence check failed; see adb_auth_mgr.py output.
)
:auth_done
echo.
%ADB% devices
echo.
echo [i] Done. If you see "%IP%:%PORT%   device", wireless adb is ready.
if not defined WF_NOPAUSE pause
