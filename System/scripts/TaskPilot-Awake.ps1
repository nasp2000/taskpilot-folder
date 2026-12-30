<#
.SYNOPSIS
  TaskPilot keep-awake: tiny invisible mouse nudge while idle (no admin, Windows user session).

.DESCRIPTION
  Every -IntervalSeconds (default 50) it asks Windows to stay awake (SetThreadExecutionState:
  ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED, so sleep/display-off are held off)
  and checks how long the user has been idle. When the session is unlocked and the user has not
  touched mouse/keyboard for at least -IdleSeconds (default 30), it moves the cursor 1 pixel
  right and 1 pixel back (takes ~50 ms): imperceptible, but it counts as user input so Windows
  does not reach the idle timeout that puts the PC to sleep / turns the display off.
  When the user is active it only holds the execution state; when the session is locked (secure
  desktop) the mouse nudge is skipped (it cannot reach the desktop) but the keep-awake request
  remains. It cannot unlock a Win+L session or override a company lock policy.

  Runs hidden (powershell.exe -WindowStyle Hidden) from Task Scheduler at logon ("TaskPilot-Awake",
  installed from System/index.html / Install-TaskPilotScheduler.ps1 -Awake) or a Startup shortcut.
  Single instance (mutex Local\TaskPilotAwake).

.PARAMETER IntervalSeconds
  Time between checks (default 50; minimum 5).

.PARAMETER IdleSeconds
  Only nudge when user idle time is at least this many seconds (default 30).

.PARAMETER Once
  Do one check/nudge and exit (test/run-on-demand).

.PARAMETER DryRun
  Print what it would do (works on Linux/macOS too); never moves the mouse.

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Awake.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [int]$IntervalSeconds = 50,
  [int]$IdleSeconds = 30,
  [switch]$Once,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"
if ($IntervalSeconds -lt 5) { $IntervalSeconds = 5 }
if ($IdleSeconds -lt 1) { $IdleSeconds = 1 }
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)

if ($DryRun -or -not $onWindows) {
  Write-Output ("TaskPilot-Awake dry run: Windows only. Would hold sleep/display off (SetThreadExecutionState) and nudge the mouse 1px +1/-1 when idle >= " + $IdleSeconds + "s, checking every " + $IntervalSeconds + "s (no sleep/display idle; no nudge while locked).")
  return
}

Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class TaskPilotNative {
  [StructLayout(LayoutKind.Sequential)]
  public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
  [DllImport("user32.dll")]
  public static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
  [DllImport("user32.dll")]
  public static extern void mouse_event(uint dwFlags, int dx, int dy, uint dwData, UIntPtr dwExtraInfo);
  [DllImport("kernel32.dll")]
  public static extern uint SetThreadExecutionState(uint esFlags);
  [DllImport("user32.dll", SetLastError = true)] static extern IntPtr OpenInputDesktop(uint dwFlags, bool fInherit, uint dwDesiredAccess);
  [DllImport("user32.dll", SetLastError = true)] static extern bool CloseDesktop(IntPtr hDesktop);
  [DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] static extern bool GetUserObjectInformation(IntPtr hObj, int nIndex, StringBuilder pvInfo, int nLength, out int lpnLengthNeeded);
  const uint ES_CONTINUOUS = 0x80000000;
  const uint ES_SYSTEM_REQUIRED = 0x00000001;
  const uint ES_DISPLAY_REQUIRED = 0x00000002;
  public static bool KeepAwake() {
    return SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED) != 0;
  }
  public static void Release() {
    SetThreadExecutionState(ES_CONTINUOUS);
  }
  public static bool IsLocked() {
    IntPtr h = OpenInputDesktop(0, false, 0x0001);
    if (h == IntPtr.Zero) return true;
    try {
      StringBuilder sb = new StringBuilder(256);
      int needed;
      if (!GetUserObjectInformation(h, 2, sb, sb.Capacity, out needed)) return true;
      return !string.Equals(sb.ToString(), "Default", StringComparison.OrdinalIgnoreCase);
    } finally {
      CloseDesktop(h);
    }
  }
  public static uint IdleMs() {
    LASTINPUTINFO lii = new LASTINPUTINFO();
    lii.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
    if (!GetLastInputInfo(ref lii)) return 0;
    return unchecked((uint)Environment.TickCount - lii.dwTime);
  }
  public static void Nudge() {
    mouse_event(0x0001, 1, 0, 0, UIntPtr.Zero);
    System.Threading.Thread.Sleep(50);
    mouse_event(0x0001, -1, 0, 0, UIntPtr.Zero);
  }
}
"@

function Invoke-Check {
  [void][TaskPilotNative]::KeepAwake()
  if ([TaskPilotNative]::IsLocked()) {
    if ($Once -or $DryRun) { Write-Output "kept awake (session locked; mouse nudge skipped)" }
    return $false
  }
  $idleMs = [uint32][TaskPilotNative]::IdleMs()
  if ($idleMs -ge ([uint32]$IdleSeconds * 1000)) {
    [TaskPilotNative]::Nudge()
    if ($Once -or $DryRun) { Write-Output ("nudged (was idle " + [int]($idleMs / 1000) + "s)") }
    return $true
  }
  if ($Once -or $DryRun) { Write-Output ("skipped (user active, idle " + [int]($idleMs / 1000) + "s)") }
  return $false
}

if ($Once) {
  try { [void](Invoke-Check) } finally { [void][TaskPilotNative]::Release() }
  return
}

$created = $false
$mutex = New-Object System.Threading.Mutex($true, "Local\TaskPilotAwake", [ref]$created)
if (-not $created) {
  Write-Output "TaskPilot-Awake is already running."
  return
}
try {
  while ($true) {
    Start-Sleep -Seconds $IntervalSeconds
    try { [void](Invoke-Check) } catch { }
  }
} finally {
  try { [TaskPilotNative]::Release() } catch { }
  try { $mutex.ReleaseMutex() } catch { }
}
