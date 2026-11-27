@echo off
setlocal
title RUMBLE Patch Installer
set "PSModulePath="
if not exist "%~dp0payload\MelonLoader.dll" (
    echo Extract the whole Windows patch ZIP from Releases, then run Install RUMBLE Patch.cmd in that folder.
    if "%~1"=="" pause
    exit /b 1
)
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Compatibility\RumblePatch.ps1" %*
set "result=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %result%
