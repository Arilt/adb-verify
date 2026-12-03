@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem adb-auth-b.bat - B
rem
rem TWRP recovery
rem twrp_auth.sh b ro.adb.secure 0
rem TWRP adbd setprop ro.*
rem resetprop
rem device root adb-mode.sh
rem su -c 'sh /data/adb/adb-mode.sh b'
rem ============================================================

title 切换 ADB 认证模式 B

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

call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

call "%~dp0..\..\lib\_twrp_common.bat" :pick_device
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)
if not defined TWRP_DEV (
    echo [ERROR] 目标设备编号为空，已中止。
    echo [ERROR] 请在手机上完成 adb 授权，或重启进 TWRP 并开启 Enable ADB。
    %ADB% devices
    if not defined WF_NOPAUSE pause
    exit /b 1
)

if /i "%TWRP_STATE%"=="recovery" (
    echo [*] TWRP 环境：使用 twrp_auth.sh（无需 su）
    call "%~dp0..\..\lib\_twrp_common.bat" :check_decrypted
    if errorlevel 1 (
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    call "%~dp0..\..\lib\_twrp_common.bat" :push_helper
    if errorlevel 1 (
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    %ADB% -s %TWRP_DEV% shell "sh /data/local/tmp/twrp_auth.sh b"
) else (
    echo [*] 系统环境：调用设备端 adb-mode.sh（需 root）
    %ADB% -s %TWRP_DEV% shell "su -c 'sh /data/adb/adb-mode.sh b'"
)

echo.
echo [*] adbd is restarting, waiting 12s ...
timeout /t 12 /nobreak >nul

set "IP="
for /f "tokens=2" %%a in ('%ADB% -s %TWRP_DEV% shell ip -4 addr show wlan0 2^>nul ^| findstr inet') do set "RAW=%%a"
for /f "tokens=1 delims=/" %%b in ("!RAW!") do set "IP=%%b"
if defined IP (
    %ADB% connect !IP!:5555 >nul 2>&1
    echo [*] Reconnected to !IP!:5555
)

echo.
%ADB% devices
echo.
echo [i] To go back to the safe mode, run adb-auth-a.bat
if not defined WF_NOPAUSE pause
