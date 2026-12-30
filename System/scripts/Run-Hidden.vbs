' Run-Hidden.vbs - run a command with no console window (used by Task Scheduler / Startup shortcuts).
' Usage: wscript.exe //Nologo Run-Hidden.vbs powershell.exe -NoProfile -File "C:\path\script.ps1" -Once
Option Explicit
Dim sh, cmd, i, a
Set sh = CreateObject("WScript.Shell")
cmd = ""
For i = 0 To WScript.Arguments.Count - 1
  a = WScript.Arguments(i)
  If a = "" Or InStr(a, " ") > 0 Or InStr(a, vbTab) > 0 Then
    a = """" & a & """"
  End If
  If i > 0 Then cmd = cmd & " "
  cmd = cmd & a
Next
If cmd <> "" Then sh.Run cmd, 0, False
