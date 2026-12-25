@echo off
setlocal EnableExtensions EnableDelayedExpansion
rem Standalone BarryBgRemover entry point.  The existing tools script
rem retains its export checks, uninstall mode, and Resolve cache handling.
set "PROJ=%~dp0"
if "%PROJ:~-1%"=="\" set "PROJ=%PROJ:~0,-1%"
if /I "%~1"=="uninstall" (
    call "%PROJ%\tools\build-install.bat" uninstall
) else (
    call "%PROJ%\tools\build-install.bat" %*
)
exit /b %ERRORLEVEL%
