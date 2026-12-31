@echo off
setlocal EnableExtensions EnableDelayedExpansion
cd /d "%~dp0"

if not exist "sljit_src\sljitLir.c" (
    echo [ERROR] Missing vendored SLJIT sources under native\avm2_sljit\sljit_src.
    exit /b 1
)

rem 1. Auto-discover HashLink installation (HL_DIR, HL_INCLUDE, HL_LIB)
if not defined HL_DIR if defined HASHLINK_BIN set "HL_DIR=%HASHLINK_BIN%"
if not defined HL_DIR if defined HASHLINK_DIR set "HL_DIR=%HASHLINK_DIR%"
if not defined HL_DIR if defined HASHLINK set "HL_DIR=%HASHLINK%"
if not defined HL_DIR (
    for %%I in (hl.exe) do if not "%%~$PATH:I"=="" set "HL_DIR=%%~dp$PATH:I"
)
if not defined HL_DIR (
    for %%D in (
        "C:\HaxeToolkit\hashlink"
        "C:\HashLink"
        "C:\tools\hashlink"
        "%USERPROFILE%\scoop\apps\hashlink\current"
        "%LOCALAPPDATA%\hashlink"
    ) do (
        if not defined HL_DIR if exist "%%~D\hl.exe" set "HL_DIR=%%~D"
    )
)
if defined HL_DIR (
    for %%I in ("%HL_DIR%\.") do set "HL_DIR=%%~fI\"
)

if not defined HL_INCLUDE if defined HL_DIR (
    if exist "%HL_DIR%include\hl.h" (
        set "HL_INCLUDE=%HL_DIR%include"
    ) else if exist "%HL_DIR%src\hl.h" (
        set "HL_INCLUDE=%HL_DIR%src"
    ) else if exist "%HL_DIR%hl.h" (
        set "HL_INCLUDE=%HL_DIR%."
    )
)
if not exist "%HL_INCLUDE%\hl.h" (
    echo [ERROR] Could not locate hl.h. Put hl.exe on PATH or set HL_INCLUDE to the directory containing hl.h.
    exit /b 1
)

if not defined HL_LIB if defined HL_DIR (
    if exist "%HL_DIR%libhl.lib" (
        set "HL_LIB=%HL_DIR%libhl.lib"
    ) else if exist "%HL_DIR%lib\libhl.lib" (
        set "HL_LIB=%HL_DIR%lib\libhl.lib"
    )
)

set "REPO_ROOT=..\.."
set "OUT=%REPO_ROOT%\bin\hl\jit"
set "OUT_WIN=%REPO_ROOT%\bin\hl\win-x64"
set "OBJ=%REPO_ROOT%\dump\avm2-sljit"
if not exist "%OUT%" mkdir "%OUT%"
if not exist "%OUT_WIN%" mkdir "%OUT_WIN%"
if not exist "%OBJ%" mkdir "%OBJ%"

rem 2. Select compiler: active x64 MSVC prompt -> vswhere vcvars64 -> MinGW-w64 gcc
if /I "%VSCMD_ARG_TGT_ARCH%"=="x64" (
    where cl.exe >nul 2>&1
    if not errorlevel 1 goto msvc
)

set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" set "VSWHERE=%ProgramFiles%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" (
    for /f "usebackq delims=" %%I in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSROOT=%%I"
)
if defined VSROOT if exist "%VSROOT%\VC\Auxiliary\Build\vcvars64.bat" (
    call "%VSROOT%\VC\Auxiliary\Build\vcvars64.bat" >nul
)
where cl.exe >nul 2>&1
if not errorlevel 1 if defined INCLUDE if defined LIB goto msvc

where gcc.exe >nul 2>&1
if not errorlevel 1 goto mingw

echo [ERROR] No x64 C compiler found. Install Visual Studio C++ Build Tools ^(MSVC x64^) or put MinGW-w64 gcc.exe on PATH.
exit /b 1

:msvc
if not defined HL_LIB (
    echo [ERROR] Missing libhl.lib. Set HL_LIB=C:\path\to\libhl.lib ^(comes with HashLink Windows binary release^).
    exit /b 1
)
echo [avm2_sljit] Building Win64 avm2_sljit.hdll with MSVC cl.exe ^(HL_INCLUDE=%HL_INCLUDE%^)...
cl.exe /nologo /std:c11 /O2 /LD /MD /utf-8 /I . /I sljit_src /I "%HL_INCLUDE%" /Fo"%OBJ%\avm2_sljit.obj" avm2_sljit.c "%HL_LIB%" /link /DEF:avm2_sljit.def /OUT:"%OUT%\avm2_sljit.hdll" /IMPLIB:"%OBJ%\avm2_sljit.lib"
if errorlevel 1 exit /b %ERRORLEVEL%
goto sync_outputs

:mingw
set "MINGW_LIB_DIR=%HL_DIR%."
if defined HL_LIB for %%L in ("%HL_LIB%") do set "MINGW_LIB_DIR=%%~dpL."
echo [avm2_sljit] Building Win64 avm2_sljit.hdll with MinGW-w64 gcc.exe ^(HL_INCLUDE=%HL_INCLUDE%^)...
gcc.exe -std=gnu11 -O3 -shared -static-libgcc -s -I . -I sljit_src -I "%HL_INCLUDE%" avm2_sljit.c avm2_sljit.def -L"%MINGW_LIB_DIR%" -lhl -Wl,--out-implib,"%OBJ%\libavm2_sljit.dll.a" -o "%OUT%\avm2_sljit.hdll"
if errorlevel 1 exit /b %ERRORLEVEL%
goto sync_outputs

:sync_outputs
copy /Y "%OUT%\avm2_sljit.hdll" "%REPO_ROOT%\avm2_sljit.hdll" >nul
if errorlevel 1 exit /b %ERRORLEVEL%
copy /Y "%OUT%\avm2_sljit.hdll" "%OUT_WIN%\avm2_sljit.hdll" >nul
echo [avm2_sljit] Built "%OUT%\avm2_sljit.hdll" and synced "%REPO_ROOT%\avm2_sljit.hdll" successfully.
exit /b 0
