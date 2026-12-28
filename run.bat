@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ScrubVideos.ps1" %*
echo.
pause