@echo off
setlocal enabledelayedexpansion

REM ===========================================================================
REM tapm-test.bat - run this package's test suite through `tapm test`.
REM
REM The script has exactly one job: find the two binaries `tapm test` needs and
REM hand over. Test discovery, isolation, pass/fail counting all stay in tapm -
REM there is no per-package runner to keep in sync.
REM
REM   TAPM  the tapm executable (test cases shell out to it)
REM   TAP   the tap compiler    (tapm builds every case with it)
REM
REM During development both are in-repo build outputs, i.e. not on PATH, which
REM is why running `tapm test` by hand needs two env vars. This script does it.
REM
REM Usage:
REM   tapm-test.bat            run every case under tests\
REM   tapm-test.bat new        only cases whose name contains "new"
REM   tapm-test.bat /?         this text
REM
REM Environment (all optional):
REM   TAPM         path to tapm       default: <repo>\tapm\build\tapm.exe, then PATH
REM   TAP          path to tap        default: <repo>\tap\build\tap.exe,   then PATH
REM   TEST_FILTER  case name filter   (same as the positional argument)
REM
REM Exit code is `tapm test`'s own: 0 = everything passed.
REM
REM Kept ASCII-only on purpose: cmd.exe reads .bat files in the OEM code page,
REM so UTF-8 Chinese text would come out as mojibake on a default console.
REM ===========================================================================

set "SCRIPT_DIR=%~dp0"

if /i "%~1"=="/?"   goto :usage
if /i "%~1"=="/h"   goto :usage
if /i "%~1"=="-h"   goto :usage
if /i "%~1"=="--help" goto :usage

if not "%~1"=="" set "TEST_FILTER=%~1"

REM --- locate tapm: TAPM env var > <ancestor>\tapm\build\tapm.exe > PATH ------
if not defined TAPM call :search_up tapm build\tapm.exe
if not defined TAPM for %%I in (tapm.exe) do if not "%%~$PATH:I"=="" set "TAPM=%%~$PATH:I"
if not defined TAPM goto :no_tapm

REM --- locate tap: TAP env var > <ancestor>\tap\build\tap.exe > PATH ---------
if not defined TAP call :search_up tap build\tap.exe
if not defined TAP for %%I in (tap.exe) do if not "%%~$PATH:I"=="" set "TAP=%%~$PATH:I"
if not defined TAP goto :no_tap

echo [tapm-test] TAPM = %TAPM%
echo [tapm-test] TAP  = %TAP%
if defined TEST_FILTER echo [tapm-test] only cases matching "%TEST_FILTER%"
echo.

"%TAPM%" test
set "STATUS=%ERRORLEVEL%"

echo.
if "%STATUS%"=="0" (
    echo [tapm-test] all cases passed
) else (
    echo [tapm-test] failed with exit code %STATUS%
)
exit /b %STATUS%


REM ===========================================================================
REM :search_up <variable> <path below the repo root>
REM
REM Walks from this script's directory up to the drive root, looking for
REM   <dir>\<variable>\<path>   e.g. <repo>\tapm\build\tapm.exe
REM   <dir>\<path>              e.g. the scratch\build\ layout of an unpacked dist
REM Stops after 12 levels so a weird cwd can never spin forever.
REM ===========================================================================
:search_up
set "DIR=%SCRIPT_DIR%"
set /a DEPTH=0

:search_up_loop
if exist "%DIR%%1\%2" (
    set "%1=%DIR%%1\%2"
    goto :eof
)
if exist "%DIR%%2" (
    set "%1=%DIR%%2"
    goto :eof
)

set /a DEPTH+=1
if !DEPTH! GEQ 12 goto :eof

for %%I in ("%DIR%..") do set "PARENT=%%~fI"
if "!PARENT:~-1!"=="\" set "PARENT=!PARENT:~0,-1!"
if /i "!PARENT!"=="%DIR:~0,-1%" goto :eof
set "DIR=!PARENT!\"
goto :search_up_loop


:no_tapm
echo [tapm-test] cannot find tapm.exe
echo   set TAPM=^<path to tapm^>, or build it: cd ..\tapm ^&^& tap build
exit /b 2

:no_tap
echo [tapm-test] cannot find tap.exe
echo   set TAP=^<path to tap^>, or build it: cd ..\tap ^&^& make
exit /b 2

:usage
echo Usage: tapm-test.bat [case-name-filter]
echo.
echo   tapm-test.bat            run tests\*.tp
echo   tapm-test.bat new        only cases whose name contains "new"
echo.
echo Environment:
echo   TAPM         path to tapm  (default: find tapm\build\tapm.exe, then PATH)
echo   TAP          path to tap   (default: find tap\build\tap.exe, then PATH)
echo   TEST_FILTER  same as the positional argument
exit /b 0
