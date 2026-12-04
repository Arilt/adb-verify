@echo off
rem Ensure the local adb public key is persisted in both permanent adb_keys
rem and the boot-time public key source. Usage: _ensure_local_auth.bat <serial>
setlocal
set "SERIAL=%~1"
if "%SERIAL%"=="" exit /b 1
set "PY=python"
where python >nul 2>&1
if errorlevel 1 (
    where py >nul 2>&1
    if errorlevel 1 (
        echo [WARN] Python not found; skip local key persistence check.
        exit /b 0
    )
    set "PY=py -3"
)
%PY% "%~dp0..\scripts\tools\adb_auth_mgr.py" --serial "%SERIAL%" ensure-local
exit /b %ERRORLEVEL%
