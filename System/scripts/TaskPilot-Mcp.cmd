@echo off
setlocal
for %%I in ("%~dp0..\..") do set "TP_ROOT=%%~fI"
where pwsh >nul 2>&1
if %errorlevel%==0 (
  pwsh -NoProfile -File "%~dp0TaskPilot-Mcp.ps1" -Root "%TP_ROOT%" -Mcp %*
) else (
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0TaskPilot-Mcp.ps1" -Root "%TP_ROOT%" -Mcp %*
)
exit /b %errorlevel%
