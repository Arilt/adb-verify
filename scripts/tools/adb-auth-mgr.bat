@echo off
setlocal enabledelayedexpansion
title ADB 信任主机授权管理工具

call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

:menu
cls
echo ============================================================
echo   ADB 信任主机授权管理工具
echo   （仅在已获合法授权的设备上使用）
echo ============================================================
echo.
echo   1. 列出设备已信任的公钥
echo   2. 校验指定公钥是否已授权
echo   3. 写入公钥（永久免确认授权）
echo   4. 导出已信任公钥
echo   5. 移除指定公钥（谨慎）
echo   0. 退出
echo.
set /p CHOICE= 请选择:

if "%CHOICE%"=="1" goto do_list
if "%CHOICE%"=="2" goto do_verify
if "%CHOICE%"=="3" goto do_add
if "%CHOICE%"=="4" goto do_export
if "%CHOICE%"=="5" goto do_remove
if "%CHOICE%"=="0" exit /b
goto menu

:do_list
python "%~dp0adb_auth_mgr.py" list
echo.
if not defined WF_NOPAUSE pause
goto menu

:do_verify
set /p PUB= 请输入公钥文件路径（可直接拖入文件）:
python "%~dp0adb_auth_mgr.py" verify "%PUB%"
echo.
if not defined WF_NOPAUSE pause
goto menu

:do_add
set /p PUB= 请输入公钥文件路径（可直接拖入文件）:
set /p CMD= 备注名称（回车跳过）:
if "%CMD%"=="" (
    python "%~dp0adb_auth_mgr.py" add "%PUB%"
) else (
    python "%~dp0adb_auth_mgr.py" add "%PUB%" --comment "%CMD%"
)
echo.
if not defined WF_NOPAUSE pause
goto menu

:do_export
set /p OUT= 输出文件路径（回车用默认）:
if "%OUT%"=="" set OUT=%~dp0adb_trusted_keys_export.txt
python "%~dp0adb_auth_mgr.py" export "%OUT%"
echo.
if not defined WF_NOPAUSE pause
goto menu

:do_remove
echo   警告：移除后对应主机将失去免确认授权。
set /p IDX= 请输入序号或指纹前缀:
python "%~dp0adb_auth_mgr.py" remove "%IDX%"
echo.
if not defined WF_NOPAUSE pause
goto menu
