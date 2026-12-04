@echo off
rem ============================================================
rem _twrp_common.bat - TWRP
rem
rem bat `call "%~dp0_twrp_common.bat" :LABEL [args]`
rem :pick_device %TWRP_DEV% %TWRP_STATE% recovery/device/sideload
rem :get_password %TWRP_PASS% > twrp_secret.json >
rem :check_decrypted data boot_completed exit /b 1
rem :push_helper twrp_auth.sh + push /data/local/tmp
rem :wait_device <sec> poll until TWRP_DEV back online (recovery/device/sideload)
rem
rem call _ensure_adb.bat %ADB%
rem setlocal _ensure_adb.bat
rem ============================================================
if "%~1"=="" exit /b 0
goto %~1


rem ------------------------------------------------------------
:pick_device
rem adb devices recovery TWRP
rem recovery device root
set "TWRP_DEV="
set "TWRP_STATE="
rem Reuse the serial already resolved by workflow.bat (avoids rescanning).
if defined WF_DEV (
    for /f "skip=1 tokens=1,2" %%a in ('%ADB% devices 2^>nul') do (
        if /i "%%a"=="%WF_DEV%" if /i "%%b"=="device" set "TWRP_DEV=%%a"
        if /i "%%a"=="%WF_DEV%" if /i "%%b"=="device" set "TWRP_STATE=device"
        if /i "%%a"=="%WF_DEV%" if /i "%%b"=="recovery" set "TWRP_DEV=%%a"
        if /i "%%a"=="%WF_DEV%" if /i "%%b"=="recovery" set "TWRP_STATE=recovery"
    )
)
if defined TWRP_DEV goto :pick_done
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
    echo [提示] 若显示 unauthorized：本机未获手机授权（换电脑后常见）。
    echo         请在手机上确认「允许 USB 调试」弹窗；TWRP 里可先在
    echo         Mount 中 Enable ADB 再重插 USB 触发弹窗。
    echo [提示] 若显示 offline：ADB 通道未建立。请确认手机在 TWRP 中、
    echo         USB 线为数据线、驱动正常，并在 TWRP 里勾选
    echo         Mount ^> Enable ADB（部分 TWRP 需手动开启）。
    echo [提示] 若你是无线 adb：先用 wifi-adb.bat 连接，或确认 5555 端口。
    exit /b 1
)
:pick_done
echo [i] 目标设备: %TWRP_DEV%  状态: %TWRP_STATE%
exit /b 0


rem ------------------------------------------------------------
:get_password
rem (see README.md) main password -> TWRP_PASS
set "TWRP_PASS="
set "PASS_SOURCE="
set "PWD_TMP=%TEMP%\_twrp_pwd_%RANDOM%.tmp"
if not "%~2"=="" (
    set "TWRP_PASS=%~2"
    set "PASS_SOURCE=命令行参数"
    goto :pwd_ok
)
set "TWRP_DIR=%~dp0..\scripts\twrp"
set "SECRET_FILE=%TWRP_DIR%\twrp_secret.json"
if exist "%SECRET_FILE%" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Path "%SECRET_FILE%" -Field password -Out "%PWD_TMP%" >nul 2>&1
    if not errorlevel 1 if exist "%PWD_TMP%" (
        set /p "TWRP_PASS="<"%PWD_TMP%"
        set "PASS_SOURCE=twrp_secret.json"
        del "%PWD_TMP%" >nul 2>&1
        goto :pwd_ok
    )
    del "%PWD_TMP%" >nul 2>&1
    echo [WARN] twrp_secret.json 未读到 password 字段，改为交互输入。
)
echo [*] 请输入 TWRP 解密密码（输入时不显示，回车结束）：
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Prompt -Out "%PWD_TMP%" >nul 2>&1
if not errorlevel 1 if exist "%PWD_TMP%" (
    set /p "TWRP_PASS="<"%PWD_TMP%"
    set "PASS_SOURCE=交互输入（隐藏）"
    del "%PWD_TMP%" >nul 2>&1
    goto :pwd_ok
)
del "%PWD_TMP%" >nul 2>&1
echo [WARN] 隐藏输入不可用，改为明文输入（密码会显示在屏幕上）。
set /p "TWRP_PASS=密码: "
if not defined TWRP_PASS goto :pwd_fail
set "PASS_SOURCE=交互输入（明文）"
goto :pwd_ok

:pwd_fail
echo.
echo [ERROR] 未获得 TWRP 密码，无法解密。
echo [ERROR] 请通过以下任一方式提供：
echo [ERROR]   1、命令行：twrp-bootstrap.bat 密码
echo [ERROR]   2、文件：twrp_secret.json 的 password 字段
echo [ERROR]   3、运行时按提示交互输入
exit /b 1

:pwd_ok
echo [i] 密码来源: %PASS_SOURCE%
exit /b 0


:get_password2
rem (see README.md) second user password -> TWRP_PASS2
set "TWRP_PASS2="
set "PASS2_SOURCE="
set "PWD2_TMP=%TEMP%\_twrp_pwd2_%RANDOM%.tmp"
if not "%~2"=="" (
    set "TWRP_PASS2=%~2"
    set "PASS2_SOURCE=命令行参数"
    goto :pwd2_ok
)
set "TWRP_DIR=%~dp0..\scripts\twrp"
set "SECRET_FILE=%TWRP_DIR%\twrp_secret.json"
if exist "%SECRET_FILE%" (
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Path "%SECRET_FILE%" -Field password2 -Out "%PWD2_TMP%" >nul 2>&1
    if not errorlevel 1 if exist "%PWD2_TMP%" (
        set /p "TWRP_PASS2="<"%PWD2_TMP%"
        set "PASS2_SOURCE=twrp_secret.json"
        del "%PWD2_TMP%" >nul 2>&1
        goto :pwd2_ok
    )
    del "%PWD2_TMP%" >nul 2>&1
)
echo [*] 请输入第二用户（用户10）解密密码（输入时不显示，回车结束）：
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_twrp_secret.ps1" -Prompt -Out "%PWD2_TMP%" >nul 2>&1
if not errorlevel 1 if exist "%PWD2_TMP%" (
    set /p "TWRP_PASS2="<"%PWD2_TMP%"
    set "PASS2_SOURCE=交互输入（隐藏）"
    del "%PWD2_TMP%" >nul 2>&1
    goto :pwd2_ok
)
del "%PWD2_TMP%" >nul 2>&1
echo [WARN] 隐藏输入不可用，改为明文输入。
set /p "TWRP_PASS2=第二用户密码: "
if not defined TWRP_PASS2 goto :pwd2_fail
set "PASS2_SOURCE=交互输入（明文）"
goto :pwd2_ok

:pwd2_fail
echo [ERROR] 未获得第二用户密码，无法解锁第二用户。
exit /b 1

:pwd2_ok
echo [i] 第二用户密码来源: %PASS2_SOURCE%
exit /b 0


:check_decrypted
rem (see README.md) data mounted -> DECRYPTED
rem decrypt/storage rescan may drop adbd or delay /data visibility; retry before failing.
set /a DEC_TRIES=3
:dec_retry
set "DEC="
if /i "%TWRP_STATE%"=="recovery" (
    %ADB% -s %TWRP_DEV% shell "if [ -d /data/misc/adb ] || [ -d /data/data ] || [ -d /data/user/0 ] || [ -d /data/app ]; then echo DECRYPTED; else echo LOCKED; fi" > "%TEMP%\_twrp_dec.tmp" 2>nul
) else (
    %ADB% -s %TWRP_DEV% shell "true; echo DECRYPTED" > "%TEMP%\_twrp_dec.tmp" 2>nul
)
for /f "usebackq tokens=* delims=" %%v in ("%TEMP%\_twrp_dec.tmp") do set "DEC=%%v"
del "%TEMP%\_twrp_dec.tmp" >nul 2>&1
if /i "%DEC%"=="DECRYPTED" (
    echo [i] data 已解密
    exit /b 0
)
set /a DEC_TRIES-=1
if %DEC_TRIES% LEQ 0 goto :dec_fail
echo [WARN] 校验未通过（结果: %DEC%），等待设备恢复后重试...
timeout /t 2 /nobreak >nul
call :wait_device 30
goto :dec_retry
:dec_fail
echo.
echo [ERROR] data 分区未解密（无法读取 /data 下的目录）。
echo [ERROR] 请先执行解密：adb shell twrp decrypt ^<密码^>
echo [ERROR] 解密是会话级的，重启进 TWRP 后需重新执行。
exit /b 1


:check_user2
rem (see README.md) detect user 10 -> HAS_USER2
rem an empty/unresponsive result is NOT a reliable "no second user"; retry first.
set "HAS_USER2=0"
set "U2="
set /a U2_TRIES=3
:u2_retry
set "U2="
if /i "%TWRP_STATE%"=="recovery" (
    %ADB% -s %TWRP_DEV% shell "if [ -f /data/system/users/10.xml ] || [ -d /data/user/10 ]; then echo USER2_YES; else echo USER2_NO; fi" > "%TEMP%\_twrp_u2.tmp" 2>nul
) else (
    echo USER2_NO > "%TEMP%\_twrp_u2.tmp"
)
for /f "usebackq tokens=* delims=" %%v in ("%TEMP%\_twrp_u2.tmp") do set "U2=%%v"
del "%TEMP%\_twrp_u2.tmp" >nul 2>&1
if /i "%U2%"=="USER2_YES" (
    set "HAS_USER2=1"
    exit /b 0
)
if /i "%U2%"=="USER2_NO" exit /b 0
set /a U2_TRIES-=1
if %U2_TRIES% LEQ 0 (
    echo [WARN] 第二用户检测无有效结果，按“无第二用户”继续。
    exit /b 0
)
echo [WARN] 第二用户检测无响应，等待设备恢复后重试...
timeout /t 2 /nobreak >nul
call :wait_device 30
goto :u2_retry


rem ------------------------------------------------------------
:push_helper
rem twrp_auth.sh /data/local/tmp
rem %ADB_PUB% > %USERPROFILE%\.android\adbkey.pub
set "PUB_SRC="
if defined ADB_PUB if exist "%ADB_PUB%" set "PUB_SRC=%ADB_PUB%"
if not defined PUB_SRC if exist "%USERPROFILE%\.android\adbkey.pub" set "PUB_SRC=%USERPROFILE%\.android\adbkey.pub"
if not defined PUB_SRC (
    echo [ERROR] 找不到本机 adb 公钥。
    echo [ERROR] 默认查找 %%USERPROFILE%%\.android\adbkey.pub
    echo [ERROR] 或用环境变量 ADB_PUB 指定：set ADB_PUB=路径\adbkey.pub
    exit /b 1
)

rem --- decrypt/storage rescan may drop adbd briefly; wait for the device first ---
call :wait_device 30
if errorlevel 1 (
    echo [ERROR] 设备 %TWRP_DEV% 未重新上线，中止推送。
    exit /b 1
)
%ADB% -s %TWRP_DEV% shell "mkdir -p /data/local/tmp" >nul 2>&1
set "TWRP_DIR=%~dp0..\scripts\twrp"
rem --- ensure LF line endings: CRLF breaks Android/TWRP sh (unexpected 'in' / inaccessible) ---
set "SH_SRC=%TWRP_DIR%\twrp_auth.sh"
set "SH_PUSH=%SH_SRC%"
set "SH_LF_TMP=%TEMP%\twrp_auth_lf_%RANDOM%.sh"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$b=[IO.File]::ReadAllBytes('%SH_SRC%'); $o=New-Object System.Collections.Generic.List[byte]; for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -ne 13){ $o.Add($b[$i]) } }; [IO.File]::WriteAllBytes('%SH_LF_TMP%',$o.ToArray())" >nul 2>&1
if not errorlevel 1 if exist "%SH_LF_TMP%" set "SH_PUSH=%SH_LF_TMP%"
call :_push_file "%SH_PUSH%" /data/local/tmp/twrp_auth.sh
set "SH_RC=%errorlevel%"
if exist "%SH_LF_TMP%" del "%SH_LF_TMP%" >nul 2>&1
if not "%SH_RC%"=="0" (
    echo [ERROR] push twrp_auth.sh 失败。
    exit /b 1
)
call :_push_file "%PUB_SRC%" /data/local/tmp/twrp_adb_pubkey.txt
if errorlevel 1 (
    echo [ERROR] push 本机公钥失败：%PUB_SRC%
    exit /b 1
)
rem --- push Magisk autoboot script (LF enforced, same guard as above) ---
set "AUTO_SRC=%~dp0..\scripts\system\99-adb-auto.sh"
set "AUTO_PUSH=%AUTO_SRC%"
set "AUTO_LF_TMP=%TEMP%\adb_auto_lf_%RANDOM%.sh"
powershell -NoProfile -ExecutionPolicy Bypass -Command "$b=[IO.File]::ReadAllBytes('%AUTO_SRC%'); $o=New-Object System.Collections.Generic.List[byte]; for($i=0;$i -lt $b.Length;$i++){ if($b[$i] -ne 13){ $o.Add($b[$i]) } }; [IO.File]::WriteAllBytes('%AUTO_LF_TMP%',$o.ToArray())" >nul 2>&1
if not errorlevel 1 if exist "%AUTO_LF_TMP%" set "AUTO_PUSH=%AUTO_LF_TMP%"
call :_push_file "%AUTO_PUSH%" /data/local/tmp/99-adb-auto.sh
set "AUTO_RC=%errorlevel%"
if exist "%AUTO_LF_TMP%" del "%AUTO_LF_TMP%" >nul 2>&1
if not "%AUTO_RC%"=="0" (
    echo [WARN] push 99-adb-auto.sh 失败，跳过开机兜底脚本安装。
)
%ADB% -s %TWRP_DEV% shell "chmod 755 /data/local/tmp/twrp_auth.sh" >nul 2>&1
echo [i] 辅助脚本与公钥已推送
echo [i] 本机公钥: %PUB_SRC%
exit /b 0


rem ------------------------------------------------------------
:wait_device
rem Wait until %TWRP_DEV% reappears in `adb devices` (recovery/device/sideload).
rem %~1 = max wait seconds (default 60). Exit 0 when online, 1 on timeout.
rem Silent when the device is already present; prints one line after recovery.
set "WD_WAIT=%~1"
if not defined WD_WAIT set "WD_WAIT=60"
set /a WD_TRIES=%WD_WAIT% / 2
if %WD_TRIES% LSS 5 set "WD_TRIES=5"
set "WD_RECOVERED="
:wd_loop
set "WD_STATE="
for /f "skip=1 tokens=1,2" %%a in ('%ADB% devices 2^>nul') do (
    if /i "%%a"=="%TWRP_DEV%" (
        if /i "%%b"=="recovery" set "WD_STATE=%%b"
        if /i "%%b"=="device" set "WD_STATE=%%b"
        if /i "%%b"=="sideload" set "WD_STATE=%%b"
    )
)
if not defined WD_STATE goto :wd_missing
if defined WD_RECOVERED echo [i] 设备 %TWRP_DEV% 已重新上线（状态: %WD_STATE%）。
exit /b 0
:wd_missing
set "WD_RECOVERED=1"
set /a WD_TRIES-=1
if %WD_TRIES% LEQ 0 (
    echo.
    echo [ERROR] 等待设备 %TWRP_DEV% 重新上线超时（约 %WD_WAIT% 秒）。
    echo [ERROR] 当前 `adb devices` 输出：
    %ADB% devices
    exit /b 1
)
timeout /t 2 /nobreak >nul
goto :wd_loop


rem ------------------------------------------------------------
:_push_file
rem Push one file; on failure wait for the device and retry once.
rem %~1 = local source, %~2 = device destination.
%ADB% -s %TWRP_DEV% push "%~1" "%~2"
if not errorlevel 1 exit /b 0
echo [WARN] push 失败，等待设备重新上线后自动重试...
call :wait_device 60
if errorlevel 1 exit /b 1
%ADB% -s %TWRP_DEV% push "%~1" "%~2"
exit /b %errorlevel%
