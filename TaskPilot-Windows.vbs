' TaskPilot-Windows.vbs - root launcher for Windows: starts the hidden local bridge and opens the board in the browser.
' No console window is opened (wscript). Use this file instead of opening System\index.html directly.
Option Explicit
Dim fso, sh, here, target
Set fso = CreateObject("Scripting.FileSystemObject")
Set sh = CreateObject("WScript.Shell")
here = fso.GetParentFolderName(WScript.ScriptFullName)
target = fso.BuildPath(here, "System\scripts\TaskPilot.vbs")
If Not fso.FileExists(target) Then WScript.Quit 1
sh.Run "wscript.exe //Nologo """ & target & """", 0, False
