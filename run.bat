@echo off
set "FOLDER=%~dp0\extracted_frames"
set "FILE=FlattenFolders.bat"

if exist "%FOLDER%\" (
    if not exist "%FOLDER%\%FILE%" (
        powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0batrebuildtool.ps1" %*
    )
) else (
    mkdir "%FOLDER%"
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0batrebuildtool.ps1" %*
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0ScrubVideos.ps1" %*
echo.
pause