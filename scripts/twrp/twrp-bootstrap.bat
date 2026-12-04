@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem twrp-bootstrap.bat - TWRP(recovery) ADB bootstrap
rem (see README.md)
rem ============================================================

title TWRP ADB Bootstrap

echo ============================================================
echo  TWRP ADB Bootstrap
echo ============================================================

rem --- 1) locate adb ---
call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 2) pick device ---
call "%~dp0..\..\lib\_twrp_common.bat" :pick_device
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

if not defined TWRP_DEV (
    echo [ERROR] 目标设备编号为空，已中止。
    %ADB% devices
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem --- 3) main password (arg1 / json / prompt) ---
call "%~dp0..\..\lib\_twrp_common.bat" :get_password "%~1"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

echo.
echo [*] 正在解密 data 主用户（twrp decrypt）...
%ADB% -s %TWRP_DEV% shell twrp decrypt %TWRP_PASS%
rem --- decrypt triggers a storage rescan that can drop adbd briefly; stabilize ---
call "%~dp0..\..\lib\_twrp_common.bat" :wait_device 30
if errorlevel 1 (
    echo [ERROR] 解密后设备未重新上线，已中止。
    if not defined WF_NOPAUSE pause
    exit /b 1
)
rem --- 4) second user check + optional unlock (before strict check) ---
echo.
echo [*] 检测是否存在第二用户（用户10 / 分身空间）...
call "%~dp0..\..\lib\_twrp_common.bat" :check_user2
if "%HAS_USER2%"=="1" (
    echo [i] 检测到第二用户（用户10）。其解锁密码与主用户不同。
    set "UNLOCK2="
    set /p "UNLOCK2=是否需要解锁第二用户？[Y/N，默认 N]: "
    if /i "!UNLOCK2!"=="Y" (
        call "%~dp0..\..\lib\_twrp_common.bat" :get_password2 "%~2"
        if errorlevel 1 (
            echo [WARN] 未取得第二用户密码，跳过第二用户解锁。
        ) else (
            echo [*] 正在解密第二用户（twrp decrypt）...
            %ADB% -s %TWRP_DEV% shell twrp decrypt %TWRP_PASS2%
            echo [i] 第二用户解锁命令已执行。
            call "%~dp0..\..\lib\_twrp_common.bat" :wait_device 30
        )
    ) else (
        echo [i] 已跳过第二用户解锁，继续后续流程。
    )
) else (
    echo [i] 未检测到第二用户，跳过。
)

rem --- 5) check decrypted (dual-user tolerant) ---
echo.
echo [*] 校验解密状态...
call "%~dp0..\..\lib\_twrp_common.bat" :check_decrypted
if errorlevel 1 (
    echo.
    if "%HAS_USER2%"=="1" (
        echo [WARN] 目录级校验未通过。若 TWRP 屏幕显示 Data 分区已成功解密，
        echo [WARN] 多为双用户场景：用户0成功、用户10失败造成的视图判定偏差。
        echo [WARN] 也可能是密码错误，或 TWRP 对 FBE 支持不佳。
    )
    set "CONTINUE_ANYWAY="
    set /p "CONTINUE_ANYWAY=是否仍继续写入公钥等后续步骤？[Y/N，默认 N]: "
    if /i "!CONTINUE_ANYWAY!"=="Y" (
        echo [i] 继续后续步骤。
    ) else (
        echo [ERROR] 已中止。若确为密码错误，请用正确密码重跑本脚本。
        echo [i] 也可用 adb shell sh /data/local/tmp/twrp_auth.sh status 观察。
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
)

rem --- 6) push helper ---
echo.
echo [*] 推送辅助脚本与本机公钥...
call "%~dp0..\..\lib\_twrp_common.bat" :push_helper
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set "SH=/data/local/tmp/twrp_auth.sh"

echo.
echo [*] 写入本机公钥到 /data/misc/adb/adb_keys ...
%ADB% -s %TWRP_DEV% shell "sh %SH% install-key"

echo.
echo [*] 设置 USB=adb 与 adb 5555 ...
%ADB% -s %TWRP_DEV% shell "sh %SH% config"

echo.
echo [*] 切换认证模式 A ...
%ADB% -s %TWRP_DEV% shell "sh %SH% a"

echo.
echo [*] 安装开机兜底脚本到 Magisk service.d（不依赖系统态 adb）...
%ADB% -s %TWRP_DEV% shell "sh %SH% install-autoboot"

echo.
echo [*] 状态校验：
%ADB% -s %TWRP_DEV% shell "sh %SH% status"

echo.
echo ============================================================
echo  完成，请查看 adb 设备列表：
echo ============================================================
%ADB% devices
echo.
echo [i] 若仍未授权，重启前请确认本机公钥已写入；
echo [i] 模式切换见 adb-auth-a.bat / adb-auth-b.bat
echo [i] 更多说明见 README.md
if not defined WF_NOPAUSE pause