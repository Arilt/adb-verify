@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem workflow.bat TWRP
rem
rem (see README.md)
rem [1/6] TWRP scripts\twrp\twrp-bootstrap.bat + + usb config + A
rem [2/6] adb reboot
rem [3/6] USB scripts\system\usb-mtp-adb.bat mtp,adb + 99-adb-auto.sh
rem [4/6] scripts\system\adb-auth-a.bat A
rem [5/6] scripts\tools\wifi-adb.bat 5555 adb
rem [6/6] ( ) scripts\tools\cast.bat scrcpy
rem
rem (see README.md)
rem - 1/2 3
rem - WF_NOPAUSE
rem ============================================================

title adb-verify 一键完整工作流

set "WF_NOPAUSE=1"

echo ============================================================
echo  adb-verify 一键完整工作流
echo ============================================================
echo.

rem ---- 0) adb ----
call "%~dp0lib\_ensure_adb.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

rem ---- ----
set "STATE="
set "DEV="
set "UNAUTH="
for /f "tokens=1,2 skip=1" %%a in ('%ADB% devices 2^>nul') do (
    if "%%b"=="recovery" set "STATE=recovery"
    if "%%b"=="device"   set "STATE=device"
    if not "%%b"=="unauthorized" if not "%%b"=="offline" set "DEV=%%a"
    if "%%b"=="unauthorized" set "UNAUTH=1"
)
if not defined STATE (
    echo [ERROR] 未检测到可用设备（无 recovery / device 状态）。
    echo [ERROR] 请检查 USB 连接，或先让手机进入 TWRP / 系统后重试。
    if defined UNAUTH (
        echo [ERROR] 设备当前为 unauthorized：请在手机上点“确定”授权本机 adb。
        echo [ERROR] 本次只需点“确定”，工作流阶段 3.5 会自动固化公钥，重启后无需再点。
    )
    %ADB% devices
    pause
    exit /b 1
)
echo [i] 设备 %DEV% 当前状态: %STATE%
echo.

rem ================= 1 + 2 TWRP =================
if "%STATE%"=="device" (
    echo [i] 设备已在系统态，跳过阶段 1/2，直接进入系统态固化。
    goto :phase3
)

echo ------------------------------------------------------------
echo  [阶段 1/6] TWRP 引导：解密 + 写公钥 + usb config + 模式 A
echo ------------------------------------------------------------
echo.
call "%~dp0scripts\twrp\twrp-bootstrap.bat"
if errorlevel 1 (
    echo.
    echo [ERROR] 阶段 1 失败，工作流中止。请根据上方输出排查后重跑本脚本。
    pause
    exit /b 1
)

echo.
echo ------------------------------------------------------------
echo  [阶段 2/6] 重启进系统并等待 adb 就绪
echo ------------------------------------------------------------
echo [*] 发送 reboot（进入系统）...
%ADB% reboot

rem 5 unauthorized
set /a TRIES=0
:wait_loop
set /a TRIES+=1
if %TRIES% GTR 100 (
    echo [ERROR] 等待超时（约 5 分钟）。请确认手机已开机并解锁后，单独重跑阶段 3~5：
    echo [ERROR]   scripts\system\usb-mtp-adb.bat
    echo [ERROR]   scripts\system\adb-auth-a.bat
    echo [ERROR]   scripts\tools\wifi-adb.bat
    pause
    exit /b 1
)
timeout /t 3 /nobreak >nul
for /f "tokens=1,2 skip=1" %%a in ('%ADB% devices 2^>nul') do (
    if "%%b"=="device" (
        echo [OK] 设备 %%a 已就绪（系统态）。
        set "DEV=%%a"
        goto :wait_done
    )
)
< NUL set /p =. 
goto :wait_loop
:wait_done
echo.

rem ================= 2.5 验收：开机兜底是否已自动固化 =================
rem TWRP 阶段已安装 99-adb-auto.sh（install-autoboot）；开机后由 Magisk 自动完成
rem adb_enabled=1 / persist=mtp,adb / 5555。此处只读验收：三项全达标则跳过阶段 3/4。
set "SYS_OK=1"
set "P1=" & set "P2=" & set "P3="
for /f "delims=" %%a in ('%ADB% -s %DEV% shell getprop persist.sys.usb.config 2^>nul') do set "P1=%%a"
for /f "delims=" %%a in ('%ADB% -s %DEV% shell getprop service.adb.tcp.port 2^>nul') do set "P2=%%a"
for /f "delims=" %%a in ('%ADB% -s %DEV% shell getprop sys.usb.state 2^>nul') do set "P3=%%a"
echo !P1! | find /i "mtp" >nul || set "SYS_OK=0"
echo !P2! | find "5555" >nul || set "SYS_OK=0"
echo !P3! | find /i "adb" >nul || set "SYS_OK=0"
if "%SYS_OK%"=="1" (
    echo [OK] 开机兜底已自动完成固化：persist.sys.usb.config=!P1!  5555=!P2!  sys.usb.state=!P3!
    echo [i] 跳过阶段 3/4（如需强制重固化，单独运行 scripts\system\usb-mtp-adb.bat）。
    echo.
    echo [*] 阶段 3.5：确认本机公钥已固化（重启后免确认连接的关键）
    call "%~dp0lib\_ensure_local_auth.bat" "!DEV!"
    if errorlevel 1 (
        echo [WARN] 本机公钥固化失败，重启后可能无法直接 adb 连接。
    ) else (
        echo [OK] 本机公钥已固化到 adb_keys 与开机公钥源。
    )
    goto :phase5
)
echo [i] 开机兜底未完全生效（persist=!P1!  port=!P2!  state=!P3!），执行阶段 3/4 幂等修复。

rem ================= 3 USB =================
:phase3
echo ------------------------------------------------------------
echo  [阶段 3/6] USB 固化：mtp,adb + 安装 Magisk 开机脚本
echo ------------------------------------------------------------
echo.
call "%~dp0scripts\system\usb-mtp-adb.bat"
if errorlevel 1 (
    echo.
    echo [ERROR] 阶段 3 失败，工作流中止。
    pause
    exit /b 1
)

rem ================= 3.5 本机公钥固化（必须在模式 A 重启 adbd 之前）=================
echo.
echo ------------------------------------------------------------
echo  [阶段 3.5/6] 认证固化：写入本机公钥到 adb_keys 与开机公钥源
echo ------------------------------------------------------------
echo.
echo [i] 场景：手机弹窗只点“确定”、未勾“一律允许”时，MIUI/HyperOS 只在内存中放行，
echo [i]       adb_keys 不落盘，adbd 一重启就变 unauthorized。此处先固化再切模式。
call "%~dp0lib\_ensure_local_auth.bat" "%DEV%"
if errorlevel 1 (
    echo.
    echo [ERROR] 阶段 3.5 失败：本机公钥未固化。
    echo [ERROR] 若继续切模式 A 并重启 adbd，当前电脑将变成 unauthorized。
    echo [ERROR] 请先确认手机已授权本机 adb，再重跑本工作流。
    pause
    exit /b 1
)
echo [OK] 本机公钥已固化，后续 adbd 重启不会丢失授权。

rem ================= 4 =================
echo.
echo ------------------------------------------------------------
echo  [阶段 4/6] 认证固化：模式 A（密钥认证）
echo ------------------------------------------------------------
echo.
call "%~dp0scripts\system\adb-auth-a.bat"
if errorlevel 1 (
    echo.
    echo [ERROR] 阶段 4 失败，工作流中止（不影响阶段 3 已完成的固化）。
    pause
    exit /b 1
)

rem ================= 5 =================
:phase5
echo.
echo ------------------------------------------------------------
echo  [阶段 5/6] 无线连接：adb connect 5555
echo ------------------------------------------------------------
echo.
call "%~dp0scripts\tools\wifi-adb.bat"
if errorlevel 1 (
    echo.
    echo [WARN] 阶段 5 失败（无线 adb 未连上），继续最后验证。
)

rem ================= 6 =================
echo.
echo ------------------------------------------------------------
echo  [阶段 6/6] 投屏验证（可选）
echo ------------------------------------------------------------
choice /c YN /m "是否立即启动 scrcpy 投屏"
if errorlevel 2 goto :finish
call "%~dp0scripts\tools\cast.bat"

:finish
chcp 936 >nul
echo.
echo ============================================================
echo  工作流结束。当前设备状态：
echo ============================================================
%ADB% devices
echo.
echo [i] 已固化的内容：
echo [i]   - persist.sys.usb.config = mtp,adb（USB 同时提供 MTP 与 adb）
echo [i]   - /data/adb/service.d/99-adb-auto.sh（开机自动恢复公钥/补 adb/5555 常驻）
echo [i]   - 本机公钥已写入 adb_keys 与 /data/adb/adb_pubkey.txt（无需再点“一律允许”）
echo [i]   - 认证模式 A（仅 adb_keys 中的公钥可连接）
echo [i] 以后日常使用：双击 scripts\tools\wifi-adb.bat 连接，cast.bat 投屏。
pause
