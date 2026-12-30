@echo off
rem TaskPilot portable tool downloader (Windows PowerShell 5.1; no admin, no installs).
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0Get-TaskPilotTools.ps1" %*
exit /b %ERRORLEVEL%
