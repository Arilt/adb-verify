@echo off
setlocal enabledelayedexpansion
rem scrcpy on Windows may switch the console output code page to UTF-8.
rem Save the caller's code page and restore it after scrcpy exits.
for /f "tokens=*" %%C in ('chcp') do for %%D in (%%C) do set "_CAST_OLD_CP=%%D"
if not defined _CAST_OLD_CP set "_CAST_OLD_CP=936"
call "%~dp0..\..\lib\_ensure_adb.bat"
if errorlevel 1 (
    if not defined WF_NOPAUSE pause
    exit /b 1
)

rem ==== locate scrcpy: standalone scrcpy\ folder, separated from platform-tools ====
set "SCRCPY_DIR=%~dp0..\..\scrcpy"
set "SCRCPY=%SCRCPY_DIR%\scrcpy.exe"
set "LEGACY_DIR=%~dp0..\..\platform-tools"
if exist "%LEGACY_DIR%\scrcpy.exe" (
    if not exist "%SCRCPY_DIR%" mkdir "%SCRCPY_DIR%"
    if not exist "%SCRCPY%" (
        echo [i] Found legacy scrcpy in platform-tools, migrating to standalone folder...
        copy /Y "%LEGACY_DIR%\scrcpy.exe" "%SCRCPY_DIR%\" >nul 2>&1
    )
    rem A scrcpy.exe alone is not runnable: copy missing runtime DLLs and server.
    rem Only missing files are copied so a newer downloaded DLL is never overwritten.
    set "_MIGRATED_FILES=0"
    for %%F in ("%LEGACY_DIR%\SDL*.dll" "%LEGACY_DIR%\av*.dll" "%LEGACY_DIR%\sw*.dll" "%LEGACY_DIR%\libusb*.dll" "%LEGACY_DIR%\libwinpthread*.dll") do if not exist "%SCRCPY_DIR%\%%~nxF" (
        copy /Y "%%~fF" "%SCRCPY_DIR%\" >nul 2>&1
        set /a _MIGRATED_FILES+=1
    )
    for %%F in ("%LEGACY_DIR%\scrcpy-server*") do if not exist "%SCRCPY_DIR%\%%~nxF" (
        copy /Y "%%~fF" "%SCRCPY_DIR%\" >nul 2>&1
        set /a _MIGRATED_FILES+=1
    )
    if !_MIGRATED_FILES! GTR 0 echo [i] Migrated !_MIGRATED_FILES! missing runtime files from platform-tools.
)
if not exist "%SCRCPY%" (
    echo.
    echo [i] 未找到投屏软件 Scrcpy。
    echo [i] 输入 Y 后将自动下载最新版 Scrcpy 到独立目录：
    echo     %SCRCPY_DIR%
    choice /c YN /m "是否现在下载"
    if errorlevel 2 (
        echo [E] 已取消。请手动下载 scrcpy-win64 zip 并解压到上述目录。
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    echo [*] 正在下载最新版 Scrcpy ...
    powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\..\lib\_download_scrcpy.ps1" -OutDir "%SCRCPY_DIR%"
    if errorlevel 1 (
        echo [E] Scrcpy 下载失败，请检查网络或手动下载。
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
)
if not exist "%SCRCPY%" (
    echo [E] Scrcpy 仍不可用，无法投屏。
    if not defined WF_NOPAUSE pause
    exit /b 1
)

set PORT=5555
set "IP=%~1"

rem ==== pick device: wired USB first, unless an IP was given explicitly ====
if "%IP%"=="" (
    set "USB_DEV="
    for /f "tokens=1,2" %%a in ('%ADB% devices 2^>nul ^| findstr "device$" ^| findstr /v ":5555"') do set "USB_DEV=%%a"
    if not "!USB_DEV!"=="" (
        echo [i] 优先使用有线设备投屏: !USB_DEV!
        if not defined WF_KEY_ENSURED call "%~dp0..\..\lib\_ensure_local_auth.bat" "!USB_DEV!"
        echo [*] Starting scrcpy on wired device !USB_DEV! ...
        "%SCRCPY%" -s !USB_DEV! --max-size=1080 --stay-awake
        chcp %_CAST_OLD_CP% >nul 2>&1
        exit /b 0
    )
    rem no wired device: reuse an existing wireless connection
    set "CONNECTED="
    for /f "tokens=1,2" %%a in ('%ADB% devices 2^>nul ^| findstr ":5555"') do if "%%b"=="device" set "CONNECTED=%%a"
    if not "!CONNECTED!"=="" (
        for /f "tokens=1 delims=:" %%c in ("!CONNECTED!") do set "IP=%%c"
        echo [i] Found existing wireless device !CONNECTED! - using it.
        goto :have_ip
    )
    echo [*] Detecting phone IP via USB adb...
    set RAW=
    for /f "tokens=2" %%a in ('%ADB% -d shell ip -4 addr show wlan0 ^| findstr inet') do set RAW=%%a
    if "!RAW!"=="" (
        echo [E] No IP found. Make sure USB is connected and phone is on WiFi.
        echo     Or run: cast.bat ^<phone IP^>
        if not defined WF_NOPAUSE pause
        exit /b 1
    )
    for /f "tokens=1 delims=/" %%b in ("!RAW!") do set IP=%%b
)

:have_ip
echo [*] Phone IP: %IP%
%ADB% connect %IP%:%PORT% >nul 2>&1
if not defined WF_KEY_ENSURED call "%~dp0..\..\lib\_ensure_local_auth.bat" "%IP%:%PORT%"
echo [*] Starting scrcpy on %IP%:%PORT% ...
"%SCRCPY%" -s %IP%:%PORT% --max-size=1080 --stay-awake
chcp %_CAST_OLD_CP% >nul 2>&1
