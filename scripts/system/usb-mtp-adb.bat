@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem usb-mtp-adb.bat - 将 USB 复合设备设置为 mtp,adb 并固化（2026-11-10 22:17 方案）
rem
rem 适用环境：系统运行态（状态 device）+ Magisk root。
rem 核心动作（与 11月10日 实测成功的写法完全一致）：
rem   1) su -c 'setprop persist.sys.usb.config mtp,adb;   持久声明，开机后 init 读取
rem              setprop sys.usb.config mtp,adb'          运行期触发 USB 立即重配置
rem   2) 安装 Magisk 开机脚本 /data/adb/service.d/99-adb-auto.sh
rem      （boot_completed 后补 adb_enabled=1、兜底 mtp,adb、5555 无线 adb）
rem
rem 注意：TWRP（状态 recovery）下本方法不可用 —— TWRP 的精简 init
rem       既无 su，setprop persist.* 也不落盘。TWRP 场景请用 twrp-bootstrap.bat。
rem ============================================================

title USB 复合设备配置为 mtp,adb

echo [*] Setting USB config to mtp,adb (persist + runtime, Magisk root)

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

if /i not "%TWRP_STATE%"=="device" (
    echo [ERROR] 当前设备状态为 %TWRP_STATE%，不是系统运行态。
    echo [ERROR] 本脚本需要系统已启动 + Magisk root（11月10日方案的前提）。
    echo [ERROR] TWRP 环境请改用 twrp-bootstrap.bat。
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set "SER=%TWRP_DEV%"

rem --- root 检查 ---
%ADB% -s %SER% shell "su -c id" | findstr /c:"uid=0" >nul
if errorlevel 1 (
    echo [ERROR] 未获得 root（su -c id 失败）。Magisk 授权弹窗可能待确认。
    if not defined WF_NOPAUSE pause
    exit /b 1
)
echo [OK] root 可用

echo.
echo === 改前属性 ===
%ADB% -s %SER% shell "getprop sys.usb.config; getprop persist.sys.usb.config"

rem --- 核心写入：persist（持久）+ sys（运行期立即生效），与 11月10日一致 ---
%ADB% -s %SER% shell "su -c 'setprop persist.sys.usb.config mtp,adb; setprop sys.usb.config mtp,adb'"
if errorlevel 1 (
    echo [ERROR] setprop 写入失败。
    if not defined WF_NOPAUSE pause
    exit /b 1
)

echo [*] 等待 USB 重配置（4s）...
timeout /t 4 /nobreak >nul

rem --- 验证运行期生效 ---
%ADB% -s %SER% shell "getprop sys.usb.state" | findstr /i "adb" >nul
if errorlevel 1 (
    echo [ERROR] sys.usb.state 中没有 adb，USB 重配置未生效。当前：
    %ADB% -s %SER% shell "getprop sys.usb.state"
    if not defined WF_NOPAUSE pause
    exit /b 1
)
echo [OK] sys.usb.state 已含 adb（USB 复合设备立即生效）

rem --- 验证持久值 ---
for /f "delims=" %%v in ('%ADB% -s %SER% shell "getprop persist.sys.usb.config"') do set "PERSIST_VAL=%%v"
if /i not "!PERSIST_VAL!"=="mtp,adb" (
    echo [ERROR] persist.sys.usb.config 回读为 "!PERSIST_VAL!"，应为 mtp,adb。
    if not defined WF_NOPAUSE pause
    exit /b 1
)
echo [OK] persist.sys.usb.config = mtp,adb（已落盘）

rem --- 安装 Magisk 开机脚本（固化：开机自动兜底） ---
echo.
echo [*] 安装开机脚本 99-adb-auto.sh -^> /data/adb/service.d/ ...
%ADB% -s %SER% push "%~dp099-adb-auto.sh" /data/local/tmp/99-adb-auto.sh >nul
%ADB% -s %SER% shell "su -c 'mkdir -p /data/adb/service.d && cp /data/local/tmp/99-adb-auto.sh /data/adb/service.d/ && chmod 755 /data/adb/service.d/99-adb-auto.sh && chown root:root /data/adb/service.d/99-adb-auto.sh && rm -f /data/local/tmp/99-adb-auto.sh'"
if errorlevel 1 (
    echo [ERROR] 开机脚本安装失败（属性已生效，但开机兜底未安装）。
    if not defined WF_NOPAUSE pause
    exit /b 1
)
%ADB% -s %SER% shell "su -c 'sh -n /data/adb/service.d/99-adb-auto.sh'" >nul
if errorlevel 1 (
    echo [ERROR] 开机脚本语法校验失败，请检查 99-adb-auto.sh。
    if not defined WF_NOPAUSE pause
    exit /b 1
)
echo [OK] /data/adb/service.d/99-adb-auto.sh 已安装（语法校验通过）

echo.
echo === 改后属性 ===
%ADB% -s %SER% shell "getprop sys.usb.config; getprop sys.usb.state; getprop persist.sys.usb.config"
echo.
%ADB% devices
echo.
echo [i] mtp,adb 已生效：USB 同时提供 MTP 与 adb；开机后由 99-adb-auto.sh 自动兜底。
if not defined WF_NOPAUSE pause
