@echo off
rem TaskPilot local watcher manual launcher (no admin required; shows this console).
rem Hidden/automatic local setup: run TaskPilot.vbs, then save Copilot settings in System/index.html
rem (it installs the hidden Task Scheduler tasks). This .cmd is for manual tests / logs.
rem Optional: set TASKPILOT_FLOW_URL to POST the prompt to an HTTP endpoint instead of Copilot UI.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TaskPilot-Watch.ps1" %*
if errorlevel 1 pause
