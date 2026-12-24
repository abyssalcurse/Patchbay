@echo off
rem Installs, updates and removes Patchbay. All of the work is done by patchbay_setup.ps1 next to this file, which is plain text to read.
title Patchbay setup
if exist "%~dp0patchbay_setup.ps1" goto go
echo.
echo   The other files of Patchbay are not here.
echo   Close this, right-click the zip file, choose "Extract All...", and start SETUP from the folder that opens.
echo.
pause
exit /b 1
:go
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0patchbay_setup.ps1" %* && exit /b 0 || exit /b 1
