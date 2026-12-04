@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem adb-auth-a.bat - A
rem
rem TWRP recovery
rem _twrp_common / twrp_auth.sh a
rem adb_keys 640 system:shell + adb_keys_file
rem ro.adb.secure=1 TWRP root su / Magisk
rem device root adb-mode.sh
rem su -c 'sh /data/adb/adb-mode.sh a'
rem ============================================================

title 切换 ADB 认证模式 A

echo [*] Switching adb auth mode --^> A  (key auth, default / safe)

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
    %ADB% -s %TWRP_DEV% shell "sh /data/local/tmp/twrp_auth.sh a"
    %ADB% -s %TWRP_DEV% shell "sh /data/local/tmp/twrp_auth.sh install-autoboot"
) else (
    if defined WF_KEY_ENSURED (
        echo [*] 本机公钥已由工作流固化，跳过重复检查。
    ) else (
        echo [*] 系统环境：先固化本机公钥，再切模式 A
        echo [*] 原因：模式 A 会重启 adbd；若当前仅有弹窗“确定”的内存授权，重启后即 unauthorized。
        call "%~dp0..\..\lib\_ensure_local_auth.bat" "%TWRP_DEV%"
        if errorlevel 1 (
            echo [ERROR] 本机公钥固化失败，已中止切换模式 A，避免当前电脑失去 adb 授权。
            echo [ERROR] 请确认手机已授权本机 adb，或手动运行 adb_auth_mgr.py ensure-local。
            if not defined WF_NOPAUSE pause
            exit /b 1
        )
        set "WF_KEY_ENSURED=1"
    )
    echo [*] 调用设备端 adb-mode.sh（需 root）
    %ADB% -s %TWRP_DEV% shell "su -c 'sh /data/adb/adb-mode.sh a'"
)

echo.
echo [*] adbd is restarting, waiting 12s ...
timeout /t 12 /nobreak >nul

echo.
%ADB% devices
echo.
echo [i] Mode A active: only PCs whose key is in adb_keys can connect.
echo [i] No confirmation dialog needed for authorized PCs.

if /i "%TWRP_STATE%"=="recovery" (
    echo [*] TWRP 环境无 WiFi，跳过无线重连。
) else (
    echo [*] 自动恢复无线连接（调用 wifi-adb.bat，复用已有无线 IP）...
    set "_OLD_NOPAUSE=!WF_NOPAUSE!"
    set "WF_NOPAUSE=1"
    call "%~dp0..\tools\wifi-adb.bat"
    if errorlevel 1 (
        echo [WARN] 无线连接未自动恢复；可手动运行 scripts\tools\wifi-adb.bat。
    )
    set "WF_NOPAUSE=!_OLD_NOPAUSE!"
)

if not defined WF_NOPAUSE pause
