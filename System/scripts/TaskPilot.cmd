@echo off
rem Starts the TaskPilot local bridge hidden and opens System/index.html in the default browser (no admin).
rem Fully hidden launcher: double-click TaskPilot.vbs instead (or create a Startup shortcut to it).
start "" wscript.exe //Nologo "%~dp0TaskPilot.vbs"
