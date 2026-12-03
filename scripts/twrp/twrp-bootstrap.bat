@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem twrp-bootstrap.bat - TWRP(recovery) ADB
rem
rem (see README.md)
rem 1. adb _ensure_adb.bat
rem 2. TWRP recovery
rem 3. > twrp_secret.json >
rem 4. twrp decrypt data
rem 5. push +
rem 6. adb_keys install-key
rem 7. USB=adb adb 5555 config
rem 8. A
rem (see README.md)
rem
rem (see README.md)
rem twrp-bootstrap.bat json /
rem twrp-bootstrap.bat 222222
rem ============================================================

title TWRP ADB Bootstrap

echo ============================================================
echo  TWRP ADB Bootstrap
echo ============================================================

rem --- 1) adb ---
call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 2) ---
call "%~dp0..\..\lib\_twrp_common.bat" :pick_device
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 3) 1 :get_password ---
call "%~dp0..\..\lib\_twrp_common.bat" :get_password "%~1"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 4) ---
echo.
echo [*] 正在解密 data（twrp decrypt）...
%ADB% -s %TWRP_DEV% shell twrp decrypt %TWRP_PASS%
echo.
echo [*] 校验解密状态...
call "%~dp0..\..\lib\_twrp_common.bat" :check_decrypted
if errorlevel 1 (
    echo.
    echo [ERROR] 解密失败。常见原因：
    echo [ERROR]   - 密码错误（注意：改过锁屏密码后 TWRP 密码会随之变化）
    echo [ERROR]   - 多用户：用户 10 / 分身空间可能与主用户密码不同
    echo [ERROR]   - TWRP 版本对 FBE 支持不佳
    echo [i] 可重跑本脚本并换一个密码；或用 adb shell sh /data/local/tmp/twrp_auth.sh status 观察。
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 5) push ---
echo.
echo [*] 推送认证辅助脚本与本机公钥...
call "%~dp0..\..\lib\_twrp_common.bat" :push_helper
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set "SH=/data/local/tmp/twrp_auth.sh"

rem --- 6) ---
echo.
echo [*] 写入本机公钥到 /data/misc/adb/adb_keys ...
%ADB% -s %TWRP_DEV% shell "sh %SH% install-key"

rem --- 7) USB / adb ---
echo.
echo [*] 设置 USB=adb、无线 adb 5555 ...
%ADB% -s %TWRP_DEV% shell "sh %SH% config"

rem --- 8) A ---
echo.
echo [*] 切换到模式 A（密钥认证，推荐默认）...
%ADB% -s %TWRP_DEV% shell "sh %SH% a"

rem --- 9) ---
echo.
echo [*] 回读状态校验：
%ADB% -s %TWRP_DEV% shell "sh %SH% status"

echo.
echo ============================================================
echo  完成。当前 adb 设备列表：
echo ============================================================
%ADB% devices
echo.
echo [i] 若你的电脑公钥已写入，重启进系统后应可免弹窗连接。
echo [i] 若需要切换认证模式：adb-auth-a.bat / adb-auth-b.bat
echo [i] 分辨率属硬件问题，本脚本不处理；如需基础修改命令见 README。
if not defined WF_NOPAUSE pause
