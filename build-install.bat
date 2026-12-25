@echo off
setlocal EnableExtensions EnableDelayedExpansion
rem Build every plugin selected by BARRY_ENABLED_PLUGINS, run CTest, and install
rem every resulting bundle.  Run from an x64 Native Tools Command Prompt for
rem Visual Studio 2022 (or set BARRY_CMAKE_GENERATOR to another VS generator).

set "PROJ=%~dp0"
rem %~dp0 ends in a backslash.  Strip it before using "%PROJ%" in quoted paths.
if "%PROJ:~-1%"=="\" set "PROJ=%PROJ:~0,-1%"
set "BUILD_DIR=%PROJ%\build"
set "BUNDLE_ROOT=%BUILD_DIR%\bundle"
if not defined OFX_PLUGIN_DIR set "OFX_PLUGIN_DIR=%CommonProgramFiles%\OFX\Plugins"
if not defined BARRY_CMAKE_GENERATOR set "BARRY_CMAKE_GENERATOR=Visual Studio 17 2022"

rem Clean staging before configuring. CMake generates Info.plist during
rem configure; deleting the bundle afterward would remove it before the build.
if exist "%BUNDLE_ROOT%" rmdir /s /q "%BUNDLE_ROOT%"

echo [1/5] Configuring the DaVinciPlugins workspace...
if defined OFX_SDK_DIR (
    cmake -S "%PROJ%" -B "%BUILD_DIR%" -G "%BARRY_CMAKE_GENERATOR%" -A x64 "-DOFX_SDK_DIR=%OFX_SDK_DIR%"
) else (
    cmake -S "%PROJ%" -B "%BUILD_DIR%" -G "%BARRY_CMAKE_GENERATOR%" -A x64
)
if errorlevel 1 goto fail

echo [2/5] Building Release...
cmake --build "%BUILD_DIR%" --config Release --parallel
if errorlevel 1 goto fail

echo [3/5] Running tests...
ctest --test-dir "%BUILD_DIR%" -C Release --output-on-failure
if errorlevel 1 goto fail

echo [4/5] Installing every staged bundle into "%OFX_PLUGIN_DIR%"...
if not exist "%OFX_PLUGIN_DIR%" mkdir "%OFX_PLUGIN_DIR%"
if errorlevel 1 goto fail
set "INSTALLED="
for /d %%D in ("%BUNDLE_ROOT%\*.ofx.bundle") do (
    if exist "%%D\" (
        echo      installing %%~nxD
        set "DEST=%OFX_PLUGIN_DIR%\%%~nxD"
        if exist "%DEST%" rmdir /s /q "%DEST%"
        xcopy /E /I /Y "%%D" "%DEST%" >nul
        if errorlevel 1 goto fail
        set "INSTALLED=1"
    )
)
if not defined INSTALLED (
    echo ERROR: no .ofx.bundle was staged under "%BUNDLE_ROOT%".
    goto fail
)

echo [5/5] Done.
echo Restart DaVinci Resolve completely so it rescans the OFX plugins.
exit /b 0

:fail
echo.
echo FAILED. Read the message above. Later steps were not run.
echo If the generator is wrong, remove "%BUILD_DIR%" and set BARRY_CMAKE_GENERATOR.
exit /b 1
