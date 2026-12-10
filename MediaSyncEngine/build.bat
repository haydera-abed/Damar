@echo off
setlocal EnableDelayedExpansion
title MediaSyncEngine Build

echo.
echo ============================================================
echo   MediaSyncEngine v2 -- Build Script
echo ============================================================
echo.

:: ── Detect Visual Studio 2022 ──────────────────────────────────────────────
set "VSWHERE=%ProgramFiles(x86)%\Microsoft Visual Studio\Installer\vswhere.exe"
if not exist "%VSWHERE%" (
    echo [ERROR] vswhere.exe not found.
    echo         Install Visual Studio 2022 with "Desktop development with C++" workload.
    goto :fail
)

for /f "usebackq tokens=*" %%i in (
    `"%VSWHERE%" -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath`
) do set "VS_PATH=%%i"

if not defined VS_PATH (
    echo [ERROR] Visual Studio 2022 with C++ tools not found.
    goto :fail
)

set "VCVARS=%VS_PATH%\VC\Auxiliary\Build\vcvars64.bat"
if not exist "%VCVARS%" (
    echo [ERROR] vcvars64.bat not found at: %VCVARS%
    goto :fail
)

echo [OK] Visual Studio: %VS_PATH%
call "%VCVARS%" >nul 2>&1

:: ── Locate ONNX Runtime ────────────────────────────────────────────────────
if not defined ONNXRUNTIME_ROOT (
    :: Auto-detect: look for a local onnxruntime folder next to this script
    if exist "%~dp0onnxruntime\include\onnxruntime_cxx_api.h" (
        set "ONNXRUNTIME_ROOT=%~dp0onnxruntime"
    ) else (
        echo.
        echo [ERROR] ONNXRUNTIME_ROOT is not set.
        echo.
        echo   Option 1 -- Set the variable before running this script:
        echo     set ONNXRUNTIME_ROOT=C:\path\to\onnxruntime
        echo     build.bat
        echo.
        echo   Option 2 -- Place the extracted onnxruntime folder here:
        echo     %~dp0onnxruntime\
        echo.
        echo   Download from:
        echo     https://github.com/microsoft/onnxruntime/releases
        echo     Choose: onnxruntime-win-x64-directml-*.zip
        goto :fail
    )
)
echo [OK] ONNX Runtime: %ONNXRUNTIME_ROOT%

:: ── Locate OpenCV ──────────────────────────────────────────────────────────
if not defined OpenCV_DIR (
    :: Auto-detect common install locations
    for %%P in (
        "C:\opencv\build"
        "C:\tools\opencv\build"
        "%USERPROFILE%\opencv\build"
        "%~dp0opencv\build"
    ) do (
        if exist "%%~P\OpenCVConfig.cmake" (
            set "OpenCV_DIR=%%~P"
            goto :opencv_found
        )
    )
    echo.
    echo [ERROR] OpenCV_DIR is not set and OpenCV was not found automatically.
    echo.
    echo   Option 1 -- Set the variable:
    echo     set OpenCV_DIR=C:\opencv\build
    echo     build.bat
    echo.
    echo   Option 2 -- Place OpenCV next to this script:
    echo     %~dp0opencv\build\OpenCVConfig.cmake
    echo.
    echo   Download prebuilt OpenCV 4.x from:
    echo     https://github.com/opencv/opencv/releases
    goto :fail
    :opencv_found
)
echo [OK] OpenCV: %OpenCV_DIR%

:: ── CMake ──────────────────────────────────────────────────────────────────
where cmake >nul 2>&1
if errorlevel 1 (
    echo [ERROR] cmake not found in PATH.
    echo         Install CMake from https://cmake.org/download/ and add to PATH.
    goto :fail
)
for /f "tokens=*" %%v in ('cmake --version 2^>nul ^| findstr /i "cmake version"') do echo [OK] %%v

:: ── Configure ─────────────────────────────────────────────────────────────
set "BUILD_DIR=%~dp0build"
echo.
echo [1/3] Configuring (Release x64)...
echo.

cmake -B "%BUILD_DIR%" ^
      -DCMAKE_BUILD_TYPE=Release ^
      -G "Visual Studio 17 2022" -A x64 ^
      -DONNXRUNTIME_ROOT="%ONNXRUNTIME_ROOT%" ^
      -DOpenCV_DIR="%OpenCV_DIR%" ^
      "%~dp0"

if errorlevel 1 (
    echo.
    echo [ERROR] CMake configuration failed.
    goto :fail
)

:: ── Build ──────────────────────────────────────────────────────────────────
echo.
echo [2/3] Building (Release)...
echo.

cmake --build "%BUILD_DIR%" --config Release --parallel

if errorlevel 1 (
    echo.
    echo [ERROR] Build failed. See output above.
    goto :fail
)

:: ── Verify output ─────────────────────────────────────────────────────────
set "EXE=%BUILD_DIR%\Release\mediasync.exe"
if not exist "%EXE%" (
    echo [ERROR] mediasync.exe not found after build.
    goto :fail
)

echo.
echo [3/3] Build succeeded.
echo.
echo   Output: %EXE%
echo   Size  :
for %%F in ("%EXE%") do echo           %%~zF bytes

:: ── Copy model if present ──────────────────────────────────────────────────
if exist "%~dp0model.onnx" (
    copy /Y "%~dp0model.onnx" "%BUILD_DIR%\Release\model.onnx" >nul
    echo   Copied model.onnx to build\Release\
)
if exist "%~dp0config.json" (
    copy /Y "%~dp0config.json" "%BUILD_DIR%\Release\config.json" >nul
    echo   Copied config.json to build\Release\
)

:: ── dry_run ────────────────────────────────────────────────────────────────
echo.
echo ============================================================
echo   Running dry_run test (Ctrl+C to stop)
echo ============================================================
echo.

:: Confirm dry_run is enabled in config
findstr /C:"\"dry_run\": true" "%BUILD_DIR%\Release\config.json" >nul 2>&1
if errorlevel 1 (
    echo [WARN] dry_run is not set to true in config.json.
    echo        Edit config.json and set "dry_run": true before testing.
    echo.
)

cd /d "%BUILD_DIR%\Release"
mediasync.exe

goto :end

:fail
echo.
echo ============================================================
echo   BUILD FAILED
echo ============================================================
echo.
endlocal
exit /b 1

:end
echo.
endlocal
exit /b 0
