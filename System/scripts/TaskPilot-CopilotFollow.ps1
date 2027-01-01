# TaskPilot Copilot follow-up chain: waits until the prompted browser-Copilot task closes,
# then immediately runs one TaskPilot-Watch scan to launch the next runnable Copilot task.
# Mirrors the OpenCode detached Runner chain for the browser Copilot agent (Windows).
param(
  [string]$Root = "",
  [string]$TaskId = "",
  [int]$PollSeconds = 5
)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
}
$Root = (Resolve-Path -LiteralPath $Root).Path
if ([string]::IsNullOrWhiteSpace($TaskId)) { exit 0 }
if ($PollSeconds -lt 1) { $PollSeconds = 5 }
$Inv = [System.Globalization.CultureInfo]::InvariantCulture

function Add-FollowLog([string]$Message) {
  try {
    $dir = Join-Path (Join-Path $Root "System") "logs"
    if (-not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
    $line = "- " + (Get-Date).ToString("yyyy-MM-dd HH:mm", $Inv) + " | COPILOT_FOLLOW " + $Message + "`n"
    [System.IO.File]::AppendAllText((Join-Path $dir "watch.log"), $line, (New-Object System.Text.UTF8Encoding($false)))
  } catch { }
}

$statePath = Get-TaskPilotCopilotFollowStatePath $Root
$myPid = [int]$PID
$stateObj = [ordered]@{
  schema = "taskpilot.copilot-follow.v1"
  pid = $myPid
  taskId = $TaskId
  startedAt = (Get-Date).ToString("yyyy-MM-dd HH:mm", $Inv)
}
try { Write-TaskPilotFileAtomic $statePath (ConvertTo-Json -InputObject $stateObj -Depth 4) } catch { }
Add-FollowLog ("watching " + $TaskId + " (pid=" + $myPid + ")")

$closed = $false
$seenActive = $false
try {
  while ($true) {
    $state = ""
    $exists = $false
    try {
      $board = Read-TaskPilotBoard $Root
      foreach ($t in @(Get-TaskPilotTasks $board.Data)) {
        if ($null -eq $t) { continue }
        if ([string](Get-TaskPilotProp $t "id" "") -ieq $TaskId) {
          $exists = $true
          $state = ([string](Get-TaskPilotProp $t "state" "")).ToUpperInvariant()
          break
        }
      }
    } catch {
      # Board may be mid-write/sync; retry on the next poll.
      $state = ""
    }
    if ($exists) {
      if (@("DONE", "REVIEW", "BLOCKED", "CANCELLED") -contains $state) { $closed = $true; break }
      if (@("STARTED", "IN_PROGRESS") -contains $state) { $seenActive = $true }
      elseif ($seenActive -and @("NEW", "REOPEN") -contains $state) { $closed = $true; break }
    } elseif ([string]::IsNullOrEmpty($state)) {
      # Task may have been archived/removed or the board was temporarily unreadable; try once more to distinguish.
      try {
        $board2 = Read-TaskPilotBoard $Root
        $found = $false
        foreach ($t2 in @(Get-TaskPilotTasks $board2.Data)) {
          if ($null -ne $t2 -and ([string](Get-TaskPilotProp $t2 "id" "") -ieq $TaskId)) { $found = $true; break }
        }
        if (-not $found) { $closed = $true; break }
      } catch { }
    }
    Start-Sleep -Seconds $PollSeconds
  }
} finally {
  # Only remove the state file if it still belongs to this follow-up process.
  try {
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
      $cur = Get-Content -Raw -LiteralPath $statePath | ConvertFrom-Json
      if ($null -ne $cur -and ([string]$cur.pid) -eq [string]$myPid -and ([string]$cur.taskId) -ieq $TaskId) {
        Remove-Item -LiteralPath $statePath -Force -ErrorAction SilentlyContinue
      }
    }
  } catch { }
}

if ($closed) {
  Add-FollowLog ($TaskId + " closed; pulling next task")
  $watch = Join-Path $PSScriptRoot "TaskPilot-Watch.ps1"
  if (Test-Path -LiteralPath $watch -PathType Leaf) {
    try {
      $ps = Get-TaskPilotPowerShellCommand
      $argsList = @()
      if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $argsList += @("-ExecutionPolicy", "Bypass") }
      $argsList += @("-NoProfile", "-File", $watch, "-Root", $Root, "-Once", "-WaitScan")
      [void](Invoke-TaskPilotProcess -FilePath $ps -Arguments $argsList -WorkingDirectory $Root -TimeoutSeconds 240)
    } catch {
      Add-FollowLog ($TaskId + " next-scan error: " + $_.Exception.Message)
    }
  }
}
