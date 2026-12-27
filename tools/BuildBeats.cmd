@echo off
setlocal DisableDelayedExpansion
set "BEATLAB_INTERACTIVE=1"
call "%~dp0BeatLab.cmd" --build "%~1"
set "BUILD_RESULT=%errorlevel%"
pause
exit /b %BUILD_RESULT%
