@echo off
setlocal enabledelayedexpansion
call "%~dp0_ensure_adb.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

echo ==========================================================
echo  WARNING
echo  Plan B disables adb authentication via
echo    resetprop ro.adb.secure 0
echo.
echo  TESTED RESULT ON THIS PHONE (Android 17 / MIUI):
echo  IT DOES NOT BYPASS AUTH. A fresh key is still rejected.
echo  The switch itself works, the bypass does not.
echo  Keep mode A unless you have verified B works for you.
echo ==========================================================
echo.
choice /c YN /m "Continue switching to mode B"
if errorlevel 2 goto :eof

echo [*] Switching adb auth mode --^> B  (auth bypass attempt)

rem Pick the first authorized device (USB serial or WiFi IP:port)
set DEV=
for /f "skip=1 tokens=1,2" %%a in ('%ADB% devices 2^>nul') do (
    if /i "%%b"=="device" if not defined DEV set DEV=%%a
)
if not defined DEV (
    echo [!] No authorized adb device found. Connect USB or WiFi first.
    pause
    exit /b 1
)
echo [*] Using device: %DEV%
%ADB% -s %DEV% shell "su -c 'sh /data/adb/adb-mode.sh b'"
echo.
echo [*] adbd is restarting, waiting 12s ...
timeout /t 12 /nobreak >nul

set IP=
for /f "tokens=2" %%a in ('%ADB% -d shell ip -4 addr show wlan0 2^>nul ^| findstr inet') do set RAW=%%a
for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
if not "!IP!"=="" (
    %ADB% connect !IP!:5555 >nul 2>&1
    echo [*] Reconnected to !IP!:5555
)

echo.
%ADB% devices
echo.
echo [i] To go back to the safe mode, run adb-auth-a.bat
pause
