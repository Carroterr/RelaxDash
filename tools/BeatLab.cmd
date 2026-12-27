@echo off
setlocal DisableDelayedExpansion
if not defined GODOT_EXE set "GODOT_EXE=%~dp0..\..\..\..\GameEngine\Godot\Godot_v4.8-stable_mono_win64\Godot_v4.8-stable_mono_win64_console.exe"
if not exist "%GODOT_EXE%" (
    where godot.exe >nul 2>nul
    if errorlevel 1 (
        echo Set GODOT_EXE to your Godot 4.8 console executable.
        pause
        exit /b 1
    )
    set "GODOT_EXE=godot.exe"
)
if /i "%~1"=="--build" goto build
if /i "%~1"=="--analyze" (
    "%GODOT_EXE%" --no-header --headless --audio-driver Dummy --log-file "%~dp0..\.godot\beat-scan.log" --path "%~dp0.." --script res://tools/beat_lab/main.gd -- --analyze "%~f2"
) else (
    "%GODOT_EXE%" --resolution 1080x700 --log-file "%~dp0..\.godot\beat-lab.log" --path "%~dp0.." --script res://tools/beat_lab/main.gd -- "%~f1"
)
exit /b %errorlevel%

:build
set "BEAT_FOLDER=%~2"
if not defined BEAT_FOLDER set "BEAT_FOLDER=res://demo/Music"
if /i not "%BEAT_FOLDER:~0,6%"=="res://" set "BEAT_FOLDER=%~f2"
"%GODOT_EXE%" --no-header --headless --audio-driver Dummy --log-file "%~dp0..\.godot\beat-build.log" --path "%~dp0.." --script res://tools/beat_lab/main.gd -- --build "%BEAT_FOLDER:\=/%"
exit /b %errorlevel%
