@echo off
rem TaskPilot deterministic document generator CLI (native Windows PowerShell 5.1; no dependencies).
rem Usage: System\scripts\docgen.cmd learn|generate|verify|run [options]
setlocal
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%~dp0docgen.ps1" %*
exit /b %ERRORLEVEL%
