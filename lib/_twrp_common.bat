@echo off
rem ============================================================
rem _twrp_common.bat - TWRP 相关脚本的公共逻辑
rem
rem 由其他 bat 通过 `call "%~dp0_twrp_common.bat" :LABEL [args]` 调用：
rem   :pick_device     回传 %TWRP_DEV% 与 %TWRP_STATE%（recovery/device/sideload）
rem   :get_password    回传 %TWRP_PASS%（命令行参数 > twrp_secret.json > 交互输入）
rem   :check_decrypted 校验 data 已解密（boot_completed 视环境而定），失败 exit /b 1
rem   :push_helper     把 twrp_auth.sh + 本机公钥 push 到 /data/local/tmp
rem
rem 依赖调用方已先 call _ensure_adb.bat 得到 %ADB%。
rem 本文件刻意不使用 setlocal，以便变量回传（与 _ensure_adb.bat 同样约定）。
rem ============================================================
goto :eof


rem ------------------------------------------------------------
:pick_device
rem 从 adb devices 里挑第一台状态为 recovery 的设备（TWRP 的标准状态）。
rem 若没有 recovery，退而求其次挑第一台 device，便于对已开机的 root 设备复用。
set "TWRP_DEV="
set "TWRP_STATE="
for /f "skip=1 tokens=1,2" %%a in ('%ADB% devices 2^>nul') do (
    if /i "%%b"=="recovery" if not defined TWRP_DEV (
        set "TWRP_DEV=%%a"
        set "TWRP_STATE=recovery"
    )
)
if not defined TWRP_DEV (
    for /f "skip=1 tokens=1,2" %%a in ('%ADB% devices 2^>nul') do (
        if /i "%%b"=="device" if not defined TWRP_DEV (
            set "TWRP_DEV=%%a"
            set "TWRP_STATE=device"
        )
    )
)
if not defined TWRP_DEV (
    echo.
    echo [ERROR] 未找到可用的 adb 设备（需要状态为 recovery 或 device）。
    echo [ERROR] 当前 `adb devices` 输出：
    %ADB% devices
    echo.
    echo [提示] 若显示 offline：ADB 通道未建立。请确认手机在 TWRP 中、
    echo         USB 线为数据线、驱动正常，并在 TWRP 里勾选
    echo         Mount ^> Enable ADB（部分 TWRP 需手动开启）。
    echo [提示] 若你是无线 adb：先用 wifi-adb.bat 连接，或确认 5555 端口。
    exit /b 1
)
echo [i] 目标设备: %TWRP_DEV%  状态: %TWRP_STATE%
exit /b 0


rem ------------------------------------------------------------
:get_password
rem 密码获取优先级：
rem   1) 调用方传入的 %1（命令行即时输入；bootstrap 会把第 1 个参数透传进来）
rem   2) 同目录 twrp_secret.json 中的 password 字段
rem   3) 交互式隐藏输入（_twrp_secret.ps1），失败退回明文 set /p
rem 回传：%TWRP_PASS%
rem 注：PowerShell 逻辑放在独立 .ps1，密码经临时文件传递，避免 cmd 括号转义陷阱。
set "TWRP_PASS="
set "PASS_SOURCE="
set "PWD_TMP=%TEMP%\_twrp_pwd_%RANDOM%.tmp"

rem --- 1) 命令行参数 ---
if not "%~1"=="" (
    set "TWRP_PASS=%~1"
    set "PASS_SOURCE=命令行参数"
    goto :pwd_ok
)

rem --- 2) twrp_secret.json ---
set "TWRP_DIR=%~dp0..\scripts\twrp"
set "SECRET_FILE=%TWRP_DIR%\twrp_secret.json"
if exist "%SECRET_FILE%" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Path "%SECRET_FILE%" -Out "%PWD_TMP%" >nul 2>&1
    if not errorlevel 1 if exist "%PWD_TMP%" (
        set /p "TWRP_PASS="<"%PWD_TMP%"
        set "PASS_SOURCE=twrp_secret.json"
        del "%PWD_TMP%" >nul 2>&1
        goto :pwd_ok
    )
    del "%PWD_TMP%" >nul 2>&1
    echo [WARN] twrp_secret.json 存在但未读到 password 字段，将改为交互输入。
)

rem --- 3) 交互隐藏输入 ---
echo [*] 请输入 TWRP 解密密码（输入时不显示，回车结束）：
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Prompt -Out "%PWD_TMP%" >nul 2>&1
if not errorlevel 1 if exist "%PWD_TMP%" (
    set /p "TWRP_PASS="<"%PWD_TMP%"
    set "PASS_SOURCE=交互输入（隐藏）"
    del "%PWD_TMP%" >nul 2>&1
    goto :pwd_ok
)
del "%PWD_TMP%" >nul 2>&1

rem --- 3b) 隐藏输入不可用时的明文兜底 ---
echo [WARN] 隐藏输入不可用，改为明文输入（密码会显示在屏幕上）。
set /p "TWRP_PASS=密码: "
if not defined TWRP_PASS goto :pwd_fail
set "PASS_SOURCE=交互输入（明文）"
goto :pwd_ok

:pwd_fail
echo.
echo [ERROR] 未获得 TWRP 密码，无法解密。
echo [ERROR] 请通过以下任一方式提供：
echo [ERROR]   1、命令行：twrp-bootstrap.bat 你的密码
echo [ERROR]   2、文件：复制 twrp_secret.example.json 为 twrp_secret.json
echo [ERROR]      并填写 password 字段
echo [ERROR]   3、运行时按提示交互输入
exit /b 1

:pwd_ok
echo [i] 密码来源: %PASS_SOURCE%
exit /b 0


rem ------------------------------------------------------------
:check_decrypted
rem TWRP 中 data 解密后 /data/misc/adb 可见；未解密则是 FBE 乱码目录。
rem 用 shell 直接判断，避免把乱码文件名回传到 Windows。
if /i "%TWRP_STATE%"=="recovery" (
    %ADB% -s %TWRP_DEV% shell "[ -d /data/misc/adb ] && echo DECRYPTED || echo LOCKED" > "%TEMP%\_twrp_dec.tmp" 2>nul
) else (
    %ADB% -s %TWRP_DEV% shell "true; echo DECRYPTED" > "%TEMP%\_twrp_dec.tmp" 2>nul
)
set "DEC="
for /f "usebackq tokens=* delims=" %%v in ("%TEMP%\_twrp_dec.tmp") do set "DEC=%%v"
del "%TEMP%\_twrp_dec.tmp" >nul 2>&1
if /i not "%DEC%"=="DECRYPTED" (
    echo.
    echo [ERROR] data 分区未解密（或无法读取 /data/misc/adb）。
    echo [ERROR] 请先执行解密：twrp-bootstrap.bat 会调用
    echo [ERROR]   adb shell twrp decrypt ^<密码^>
    echo [ERROR] 解密是会话级的，重启进 TWRP 后需要重新执行。
    exit /b 1
)
echo [i] data 已解密
exit /b 0


rem ------------------------------------------------------------
:push_helper
rem 把 twrp_auth.sh 与本机公钥推到 /data/local/tmp。
rem 公钥路径优先级：%ADB_PUB% > %USERPROFILE%\.android\adbkey.pub
set "PUB_SRC="
if defined ADB_PUB if exist "%ADB_PUB%" set "PUB_SRC=%ADB_PUB%"
if not defined PUB_SRC if exist "%USERPROFILE%\.android\adbkey.pub" set "PUB_SRC=%USERPROFILE%\.android\adbkey.pub"
if not defined PUB_SRC (
    echo [ERROR] 找不到本机 adb 公钥。
    echo [ERROR] 默认查找 %%USERPROFILE%%\.android\adbkey.pub
    echo [ERROR] 或用环境变量 ADB_PUB 指定：set ADB_PUB=路径\adbkey.pub
    exit /b 1
)

%ADB% -s %TWRP_DEV% shell "mkdir -p /data/local/tmp" >nul 2>&1
set "TWRP_DIR=%~dp0..\scripts\twrp"
%ADB% -s %TWRP_DEV% push "%TWRP_DIR%\twrp_auth.sh" /data/local/tmp/twrp_auth.sh
if errorlevel 1 (
    echo [ERROR] push twrp_auth.sh 失败。
    exit /b 1
)
%ADB% -s %TWRP_DEV% push "%PUB_SRC%" /data/local/tmp/twrp_adb_pubkey.txt
if errorlevel 1 (
    echo [ERROR] push 本机公钥失败：%PUB_SRC%
    exit /b 1
)
%ADB% -s %TWRP_DEV% shell "chmod 755 /data/local/tmp/twrp_auth.sh" >nul 2>&1
echo [i] 辅助脚本与公钥已推送
echo [i] 本机公钥: %PUB_SRC%
exit /b 0
