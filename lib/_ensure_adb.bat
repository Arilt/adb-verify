@echo off
rem ============================================================
rem _ensure_adb.bat - Locate adb, or download platform-tools automatically.
rem
rem Usage from another batch file:
rem   call "%~dp0_ensure_adb.bat"
rem   if errorlevel 1 exit /b 1
rem   rem %ADB% now holds the full path to adb.exe
rem
rem Returns:
rem   errorlevel 0 -> ADB is set to a working adb.exe path
rem   errorlevel 1 -> no adb found and auto-download failed (message printed)
rem
rem IMPORTANT: deliberately does NOT use setlocal, so ADB propagates
rem            back to the calling batch file.
rem ============================================================

rem Caller may already have resolved adb for the whole workflow.
if defined WF_ADB_READY if defined ADB exit /b 0

set "ADB="

rem --- 1) Explicit override: ADB_BIN (file path or directory) ----------
if defined ADB_BIN (
    for %%a in ("%ADB_BIN%") do (
        if /i "%%~xa"==".exe" (
            if exist "%ADB_BIN%" set "ADB=%ADB_BIN%"
        ) else (
            if exist "%ADB_BIN%\adb.exe" set "ADB=%ADB_BIN%\adb.exe"
        )
    )
)
if defined ADB goto :adb_found

rem --- 2) Bundled copy next to this script (preferred for distribution) ---
if exist "%~dp0..\platform-tools\adb.exe" (
    set "ADB=%~dp0..\platform-tools\adb.exe"
    goto :adb_found
)

rem --- 3) adb already installed on the system PATH ----------------------
for /f "delims=" %%a in ('where adb 2^>nul') do (
    if not defined ADB set "ADB=%%a"
)
if defined ADB goto :adb_found

rem --- 4) Legacy hard-coded location (original development environment) --
if exist "F:\platform-tools\adb.exe" (
    set "ADB=F:\platform-tools\adb.exe"
    goto :adb_found
)

rem --- 5) Nothing found: download platform-tools for Windows -------------
echo [*] adb not found. Trying to download Android platform-tools ...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0_download_adb.ps1" -OutDir "%~dp0..\platform-tools"
if errorlevel 1 (
    echo.
    echo [ERROR] adb is required but auto-download failed.
    echo [ERROR] Download manually:
    echo [ERROR]   https://dl.google.com/android/repository/platform-tools-latest-windows.zip
    echo [ERROR] Extract the "platform-tools" folder to:
    echo [ERROR]   %~dp0..\platform-tools
    echo [ERROR] Or set ADB_BIN to the full path of adb.exe and retry.
    exit /b 1
)
if not exist "%~dp0..\platform-tools\adb.exe" (
    echo [ERROR] Download reported success but adb.exe is missing.
    exit /b 1
)
set "ADB=%~dp0..\platform-tools\adb.exe"

:adb_found
echo [i] Using adb: %ADB%
exit /b 0
