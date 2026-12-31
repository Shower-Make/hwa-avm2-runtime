@echo off
setlocal EnableExtensions
cd /d "%~dp0"

where powershell.exe >nul 2>&1
if errorlevel 1 (
    echo [ERROR] powershell.exe not found on PATH.
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\package_windows.ps1" %*
set "RC=%ERRORLEVEL%"

rem If launched by double-clicking in Explorer and an error occurred, pause so user can read the message
echo %CMDCMDLINE% | findstr /I /C:"/c" >nul
if not errorlevel 1 if not "%RC%"=="0" (
    echo.
    echo [FAILED] package_windows.bat exited with code %RC%.
    pause
)
exit /b %RC%
