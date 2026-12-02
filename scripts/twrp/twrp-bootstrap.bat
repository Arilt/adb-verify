@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem twrp-bootstrap.bat - 在 TWRP(recovery) 中启用 ADB 的一键引导脚本
rem
rem 完整流程：
rem   1. 定位 adb（_ensure_adb.bat，含自动下载）
rem   2. 检测 TWRP 设备（状态 recovery）
rem   3. 获取解密密码（命令行参数 > twrp_secret.json > 交互输入）
rem   4. twrp decrypt 解密 data
rem   5. push 认证辅助脚本 + 本机公钥
rem   6. 写入公钥到 adb_keys（install-key）
rem   7. 设置 USB=adb、无线 adb 5555（config）
rem   8. 切到模式 A（密钥认证，安全默认）
rem   9. 回读状态校验
rem
rem 用法：
rem   twrp-bootstrap.bat              密码走 json / 交互输入
rem   twrp-bootstrap.bat 222222       命令行即时传入密码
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

rem --- 2) 设备 ---
call "%~dp0..\..\lib\_twrp_common.bat" :pick_device
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 3) 密码（第 1 个命令行参数透传给 :get_password） ---
call "%~dp0..\..\lib\_twrp_common.bat" :get_password "%~1"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 4) 解密 ---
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

rem --- 5) push 辅助脚本与公钥 ---
echo.
echo [*] 推送认证辅助脚本与本机公钥...
call "%~dp0..\..\lib\_twrp_common.bat" :push_helper
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set "SH=/data/local/tmp/twrp_auth.sh"

rem --- 6) 写入公钥 ---
echo.
echo [*] 写入本机公钥到 /data/misc/adb/adb_keys ...
%ADB% -s %TWRP_DEV% shell "sh %SH% install-key"

rem --- 7) USB / 无线 adb 配置 ---
echo.
echo [*] 设置 USB=adb、无线 adb 5555 ...
%ADB% -s %TWRP_DEV% shell "sh %SH% config"

rem --- 8) 默认切到模式 A（密钥认证，安全） ---
echo.
echo [*] 切换到模式 A（密钥认证，推荐默认）...
%ADB% -s %TWRP_DEV% shell "sh %SH% a"

rem --- 9) 校验 ---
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
