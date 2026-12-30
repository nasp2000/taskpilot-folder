@echo off
rem TaskPilot housekeeping launcher (no admin required). Pass -DryRun to preview.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Maintain-TaskPilot.ps1" %*
if errorlevel 1 pause
