@echo off
rem Builds the game into build\blockscape.exe. Options: --tests --run
title Blockscape build
where py >nul 2>nul
if %errorlevel%==0 (py -3 "%~dp0scripts\build.py" %*) else (python "%~dp0scripts\build.py" %*)
set "RESULT=%errorlevel%"
echo.
pause
exit /b %RESULT%
