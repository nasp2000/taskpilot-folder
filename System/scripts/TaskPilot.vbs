' TaskPilot.vbs - start the hidden TaskPilot local bridge (no console window, no admin).
' The bridge serves System/index.html on http://127.0.0.1:47800/ and opens it in your browser;
' from that page you edit settings/tasks and it applies the Windows Task Scheduler tasks.
Option Explicit
Dim fso, sh, dir, script, cmd
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
dir = fso.GetParentFolderName(WScript.ScriptFullName)
script = dir & "\TaskPilot-Bridge.ps1"
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File """ & script & """ -Open"
sh.Run cmd, 0, False
