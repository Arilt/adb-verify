@echo off
setlocal enabledelayedexpansion
title TWRP 公钥管理
rem ============================================================
rem twrp-keys.bat - TWRP 环境下读取/导出/移除设备公钥
rem 设备需处于 TWRP（recovery）且 data 已解密。
rem 系统态请直接使用：python scripts\tools\adb_auth_mgr.py
rem ============================================================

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
    if not defined WF_NOPAUSE pause
    exit /b 1
)
if not "%TWRP_STATE%"=="recovery" (
    echo [ERROR] 设备 %TWRP_DEV% 当前为系统态 device，本脚本仅用于 TWRP 环境。
    echo [i] 系统态请直接使用：python scripts\tools\adb_auth_mgr.py %*
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set "PY_SCRIPT=%~dp0..\tools\adb_auth_mgr.py"
if "%~1"=="" (
    echo 用法: twrp-keys.bat list ^| export ^<输出文件^> ^| remove ^<序号^|指纹^> ^| purge all^|指纹
    echo.
    echo   list                        列出设备公钥（永久 + 临时）
    echo   export ^<输出文件^>           导出永久授权公钥到本地文件
    echo   export ^<输出文件^> --temp    导出临时授权公钥
    echo   remove ^<序号^|指纹前缀^>      移除指定公钥（含临时层与公钥源，谨慎）
    echo   purge all                   清除全部非本机公钥（谨慎）
    echo   purge ^<指纹前缀^>            清除指定公钥（谨慎）
    echo   purge 追加: --dry-run 预览 / --include-local 连本机一起清 / --reboot 清后重启
    echo.
    echo [i] 未指定参数，默认执行 list。
    set "ARGS=list"
) else (
    set "ARGS=%*"
)

echo.
python "%PY_SCRIPT%" --twrp --serial %TWRP_DEV% %ARGS%
set "RC=%errorlevel%"
echo.
if not "%RC%"=="0" echo [WARN] 命令退出码 %RC%。
if not defined WF_NOPAUSE pause
exit /b %RC%
