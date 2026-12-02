@echo off
setlocal enabledelayedexpansion
rem ============================================================
rem workflow.bat —— 一键完成「TWRP 救机 → 系统态固化 → 投屏可用」完整工作流
rem
rem 阶段总览：
rem   [1/6] TWRP 引导   scripts\twrp\twrp-bootstrap.bat  解密 + 写公钥 + usb config + 模式A
rem   [2/6] 重启进系统  自动 adb reboot 并轮询等待（解锁由用户完成，公钥开机自动恢复）
rem   [3/6] USB 固化    scripts\system\usb-mtp-adb.bat   mtp,adb + 安装开机脚本 99-adb-auto.sh
rem   [4/6] 认证固化    scripts\system\adb-auth-a.bat    模式A（密钥认证，安全默认）
rem   [5/6] 无线连接    scripts\tools\wifi-adb.bat       连接 5555 无线 adb
rem   [6/6] 投屏(可选)  scripts\tools\cast.bat           scrcpy 投屏
rem
rem 说明：
rem   - 设备已在系统态启动时，阶段 1/2 自动跳过，直接从阶段 3 开始（可重复执行）。
rem   - 子脚本设置 WF_NOPAUSE 后静默连续执行；各阶段失败即中止，错误信息见子脚本输出。
rem ============================================================

title adb-verify 一键完整工作流

set "WF_NOPAUSE=1"

echo ============================================================
echo  adb-verify 一键完整工作流
echo ============================================================
echo.

rem ---- 0) 定位 adb ----
call "%~dp0lib\_ensure_adb.bat"
if errorlevel 1 (
    pause
    exit /b 1
)

rem ---- 探测设备当前状态 ----
set "STATE="
set "DEV="
for /f "tokens=1,2 skip=1" %%a in ('%ADB% devices 2^>nul') do (
    if "%%b"=="recovery" set "STATE=recovery"
    if "%%b"=="device"   set "STATE=device"
    if not "%%b"=="unauthorized" if not "%%b"=="offline" set "DEV=%%a"
)
if not defined STATE (
    echo [ERROR] 未检测到可用设备（无 recovery / device 状态）。
    echo [ERROR] 请检查 USB 连接，或先让手机进入 TWRP / 系统后重试。
    %ADB% devices
    pause
    exit /b 1
)
echo [i] 设备 %DEV% 当前状态: %STATE%
echo.

rem ================= 阶段 1 + 2：TWRP 引导 → 重启进系统 =================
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

rem 轮询等待：最长 5 分钟；解锁期间可能短暂 unauthorized，开机脚本会自动恢复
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

rem ================= 阶段 3：USB 固化 =================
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

rem ================= 阶段 4：认证固化 =================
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

rem ================= 阶段 5：无线连接 =================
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

rem ================= 阶段 6：投屏（可选） =================
echo.
echo ------------------------------------------------------------
echo  [阶段 6/6] 投屏验证（可选）
echo ------------------------------------------------------------
choice /c YN /m "是否立即启动 scrcpy 投屏"
if errorlevel 2 goto :finish
call "%~dp0scripts\tools\cast.bat"

:finish
echo.
echo ============================================================
echo  工作流结束。当前设备状态：
echo ============================================================
%ADB% devices
echo.
echo [i] 已固化的内容：
echo [i]   - persist.sys.usb.config = mtp,adb（USB 同时提供 MTP 与 adb）
echo [i]   - /data/adb/service.d/99-adb-auto.sh（开机自动恢复公钥/补 adb/5555 常驻）
echo [i]   - 认证模式 A（仅 adb_keys 中的公钥可连接）
echo [i] 以后日常使用：双击 scripts\tools\wifi-adb.bat 连接，cast.bat 投屏。
pause
