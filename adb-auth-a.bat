@echo off
setlocal enabledelayedexpansion
call "%~dp0_ensure_adb.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

echo [*] Switching adb auth mode --^> A  (key auth, default / safe)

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
%ADB% -s %DEV% shell "su -c 'sh /data/adb/adb-mode.sh a'"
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
echo [i] Mode A active: only PCs whose key is in adb_keys can connect.
echo [i] No confirmation dialog needed for authorized PCs.
pause
