@echo off
setlocal
rem Windows PowerShell builds its own module path, including when called through PowerShell 7.
set "PSModulePath="
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0Start-RumbleTest.ps1" %*
if errorlevel 1 (
    echo.
    pause
    exit /b 1
)
