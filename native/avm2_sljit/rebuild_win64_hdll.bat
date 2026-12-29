@echo off
setlocal
cd /d "%~dp0"
if not exist "sljit_src\sljitLir.c" (
    echo [ERROR] Missing vendored SLJIT sources. Check the runtime checkout.
    exit /b 1
)
if not defined HL_DIR for %%I in (hl.exe) do set "HL_DIR=%%~dp$PATH:I"
if defined HL_DIR for %%I in ("%HL_DIR%\.") do set "HL_DIR=%%~fI\"
if not defined HL_INCLUDE if defined HL_DIR set "HL_INCLUDE=%HL_DIR%include"
if not exist "%HL_INCLUDE%\hl.h" (
    echo [ERROR] Put hl.exe on PATH or set HL_INCLUDE to the folder containing hl.h.
    exit /b 1
)
if not defined HL_LIB (
    if exist "%HL_DIR%libhl.lib" set "HL_LIB=%HL_DIR%libhl.lib"
)
set "OUT=..\..\bin\hl\jit"
set "OBJ=..\..\dump\avm2-sljit"
if not exist "%OUT%" mkdir "%OUT%"
if not exist "%OBJ%" mkdir "%OBJ%"

if /I "%VSCMD_ARG_TGT_ARCH%"=="x64" goto msvc
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if exist "%VSWHERE%" for /f "usebackq delims=" %%I in (`"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`) do set "VSROOT=%%I"
if defined VSROOT call "%VSROOT%\VC\Auxiliary\Build\vcvars64.bat"
where cl.exe >nul 2>&1
if not errorlevel 1 if defined INCLUDE if defined LIB goto msvc
where gcc.exe >nul 2>&1
if not errorlevel 1 goto mingw
echo [ERROR] Use an x64 Visual Studio Developer Prompt or put MinGW-w64 on PATH.
exit /b 1

:msvc
cl.exe /nologo /std:c11 /O2 /LD /MD /utf-8 /I . /I sljit_src /I "%HL_INCLUDE%" /Fo"%OBJ%\avm2_sljit.obj" avm2_sljit.c "%HL_LIB%" /link /DEF:avm2_sljit.def /OUT:"%OUT%\avm2_sljit.hdll" /IMPLIB:avm2_sljit.lib
exit /b %ERRORLEVEL%

:mingw
gcc.exe -std=gnu11 -O3 -shared -static-libgcc -s -I . -I sljit_src -I "%HL_INCLUDE%" avm2_sljit.c -L"%HL_DIR%." -lhl -Wl,--out-implib,libavm2_sljit.dll.a -o "%OUT%\avm2_sljit.hdll"
exit /b %ERRORLEVEL%
