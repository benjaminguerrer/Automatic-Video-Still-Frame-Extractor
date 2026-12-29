
$target = Join-Path $PSScriptRoot "extracted_frames\FlattenFolders.bat"

$content = @'
@echo off
setlocal EnableExtensions EnableDelayedExpansion
title Extracted Frames - Folder Flattening

:: Get the directory containing this script
set "ROOT=%~dp0"

:: Remove trailing backslash
if "%ROOT:~-1%"=="\" set "ROOT=%ROOT:~0,-1%"

:: SAFETY CHECK: Parent folder must be named extracted_frames
for %%A in ("%ROOT%") do set "FOLDER_NAME=%%~nxA"

if /i not "!FOLDER_NAME!"=="extracted_frames" (
    echo.
    echo ==========================================
    echo              ABORTED
    echo ==========================================
    echo.
    echo This script can only run inside the folder
    echo named extracted_frames.
    echo.
    echo Current folder: %ROOT%
    echo.
    pause
    exit /b 1
)

:: Operate inside extracted_frames
cd /d "%ROOT%"

echo.
echo ==========================================
echo       EXTRACTED FRAMES - FLATTENER
echo ==========================================
echo.
echo Working directory:
echo %ROOT%
echo.

:: Move all files recursively
echo ==========================================
echo MOVING FILES
echo ==========================================
echo.

for /r "%ROOT%" %%F in (*) do (
    if /i not "%%~dpF"=="%ROOT%\" (
        if exist "%%F" (
            if not exist "%ROOT%\%%~nxF" (
                move "%%F" "%ROOT%\" >nul
                if errorlevel 1 (
                    echo [ERROR] %%~nxF
                ) else (
                    echo [MOVED] %%~nxF
                )
            ) else (
                echo [SKIPPED] %%~nxF - filename conflict
            )
        )
    )
)


echo.
echo ==========================================
echo REMOVING EMPTY FOLDERS
echo ==========================================
echo.

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$root = $env:ROOT; " ^
 "$dirs = Get-ChildItem -LiteralPath $root -Directory -Recurse -Force | Sort-Object { $_.FullName.Length } -Descending; " ^
 "foreach ($dir in $dirs) { " ^
 "  $item = Get-ChildItem -LiteralPath $dir.FullName -Force -ErrorAction SilentlyContinue | Select-Object -First 1; " ^
 "  if ($null -eq $item) { " ^
 "    try { Remove-Item -LiteralPath $dir.FullName -Force -ErrorAction Stop; Write-Host ('[DELETED] ' + $dir.FullName) } " ^
 "    catch { Write-Host ('[ERROR] ' + $dir.FullName) } " ^
 "  } " ^
 "  else { Write-Host ('[KEPT] ' + $dir.FullName + ' (not empty)') } " ^
 "}"

echo.
echo ==========================================
echo FINAL FILE STRUCTURE
echo ==========================================
echo.

tree "%ROOT%" /F /A

echo.
echo ==========================================
echo           OPERATION COMPLETED
echo ==========================================
echo.
'@

[System.IO.Directory]::CreateDirectory((Split-Path -Parent $target)) | Out-Null

[System.IO.File]::WriteAllText(
    $target,
    $content,
    [System.Text.Encoding]::Default
)