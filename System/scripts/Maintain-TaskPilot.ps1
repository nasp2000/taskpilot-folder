<#
.SYNOPSIS
  TaskPilot housekeeping: keep logs and System files small and organised (no admin required).

.DESCRIPTION
  Deterministic housekeeping run by the Windows watcher when the weekly maintenance audit is due,
  or manually. It never deletes user files and never edits System/index.html/tasks/Work/Done.
    - Rotates System/logs/execution.md (> 256 KB) to System/logs/archive/execution-YYYY-MM.md and starts a new log.
    - Rotates System/logs/watch.log (> 1 MB) to System/logs/archive/watch-YYYY-MM.log.
    - Keeps the newest 40 files in System/Archive/index-snapshots and newest 60 in System/Archive/state-snapshots;
      older ones are moved into YYYY-MM subfolders (not deleted).
    - Validates the JSON state files (read-only) and reports sizes of logs, System, System/Software, System/Archive, System/Temp, DB and System/index.html.
    - Appends a one-line summary to System/logs/watch.log.

.PARAMETER Root
  TaskPilot folder. Default: two levels above this script.

.PARAMETER DryRun
  Show what would be rotated/moved and the report; change nothing.

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Maintain-TaskPilot.ps1 -DryRun
#>
[CmdletBinding()]
param(
  [string]$Root = "",
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
}
$Root = (Resolve-Path -LiteralPath $Root).Path
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
$now = Get-Date
$nowText = $now.ToString("yyyy-MM-dd HH:mm", $Inv)
$stamp = $now.ToString("yyyyMMdd-HHmmss", $Inv)
$month = $now.ToString("yyyy-MM", $Inv)
$notes = New-Object System.Collections.ArrayList

function Ensure-Dir([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) {
    if ($DryRun) { [void]$notes.Add("would create " + $Path.Substring($Root.Length).TrimStart('\', '/')); return }
    [void](New-Item -ItemType Directory -Path $Path -Force)
    [void]$notes.Add("created " + $Path.Substring($Root.Length).TrimStart('\', '/'))
  }
}
function Write-Utf8([string]$Path, [string]$Text) {
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $Text, $enc)
}
function Append-Utf8([string]$Path, [string]$Text) {
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::AppendAllText($Path, $Text, $enc)
}
function Dir-Size([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return 0 }
  $sum = 0
  try { $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum } catch { $sum = 0 }
  if ($null -eq $sum) { return 0 }
  return [int64]$sum
}
function Fmt-Size([int64]$Bytes) {
  if ($Bytes -ge 1048576) { return [string]::Format($Inv, "{0:N1} MB", ($Bytes / 1048576.0)) }
  if ($Bytes -ge 1024) { return [string]::Format($Inv, "{0:N1} KB", ($Bytes / 1024.0)) }
  return ([string]$Bytes + " B")
}
function Move-WithAppend([string]$From, [string]$To) {
  if ($DryRun) { [void]$notes.Add("would rotate " + $From.Substring($Root.Length).TrimStart('\', '/') + " -> " + $To.Substring($Root.Length).TrimStart('\', '/')) ; return }
  $toDir = Split-Path -Parent $To
  if (-not (Test-Path -LiteralPath $toDir)) { [void](New-Item -ItemType Directory -Path $toDir -Force) }
  $srcText = [System.IO.File]::ReadAllText($From, [System.Text.Encoding]::UTF8)
  if (Test-Path -LiteralPath $To) { Append-Utf8 $To ("`r`n`r`n--- rotated " + $stamp + " ---`r`n`r`n" + $srcText) }
  else { Write-Utf8 $To $srcText }
  [System.IO.File]::WriteAllText($From, "", (New-Object System.Text.UTF8Encoding($false)))
  [void]$notes.Add("rotated " + $From.Substring($Root.Length).TrimStart('\', '/') + " -> " + $To.Substring($Root.Length).TrimStart('\', '/'))
}

$logsDir = Join-Path $Root "System/logs"
$logsArchive = Join-Path $logsDir "archive"
$indexSnap = Join-Path $Root "System/Archive/index-snapshots"
$stateSnap = Join-Path $Root "System/Archive/state-snapshots"
$tempDir = Join-Path $Root "System/Temp"

Ensure-Dir $logsArchive
Ensure-Dir $stateSnap

# Rotate execution.md (> 256 KB) and watch.log (> 1 MB)
$execLog = Join-Path $logsDir "execution.md"
if ((Test-Path -LiteralPath $execLog) -and ((Get-Item -LiteralPath $execLog).Length -gt 262144)) {
  $target = Join-Path $logsArchive ("execution-" + $month + ".md")
  Move-WithAppend $execLog $target
  if (-not $DryRun) {
    Write-Utf8 $execLog ("# Execution log`r`n`r`nRotated " + $nowText + " -> System/logs/archive/" + [System.IO.Path]::GetFileName($target) + "`r`n`r`n")
  }
}
$watchLog = Join-Path $logsDir "watch.log"
if ((Test-Path -LiteralPath $watchLog) -and ((Get-Item -LiteralPath $watchLog).Length -gt 1048576)) {
  $target = Join-Path $logsArchive ("watch-" + $month + ".log")
  Move-WithAppend $watchLog $target
}

# Keep snapshot roots tidy: newest N stay; older move to YYYY-MM subfolders
function Tidy-Snapshots([string]$Dir, [int]$Keep) {
  if (-not (Test-Path -LiteralPath $Dir)) { return }
  $files = @(Get-ChildItem -LiteralPath $Dir -File -Force -ErrorAction SilentlyContinue | Sort-Object LastWriteTimeUtc -Descending)
  if ($files.Count -le $Keep) { return }
  $old = $files | Select-Object -Skip $Keep
  foreach ($f in $old) {
    $ym = $f.LastWriteTimeUtc.ToString("yyyy-MM", $Inv)
    $sub = Join-Path $Dir $ym
    if ($DryRun) { [void]$notes.Add("would move snapshot " + $f.Name + " -> " + $ym + "/") ; continue }
    if (-not (Test-Path -LiteralPath $sub)) { [void](New-Item -ItemType Directory -Path $sub -Force) }
    $dest = Join-Path $sub $f.Name
    if (-not (Test-Path -LiteralPath $dest)) { Move-Item -LiteralPath $f.FullName -Destination $dest }
  }
  if ($old.Count -gt 0) { [void]$notes.Add("snapshots " + $Dir.Substring($Root.Length).TrimStart('\', '/') + ": kept newest " + $Keep + ", moved " + ($old.Count) + " to YYYY-MM folders") }
}
Tidy-Snapshots $indexSnap 40
Tidy-Snapshots $stateSnap 60

# Validate JSON state (read-only) and report sizes
$invalid = New-Object System.Collections.ArrayList
function Check-Json([string]$Path, [string]$Label) {
  if (-not (Test-Path -LiteralPath $Path)) { return }
  try { [void]([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) | ConvertFrom-Json) }
  catch { [void]$invalid.Add($Label + " JSON invalid") }
}
Check-Json (Join-Path $Root "System/state/work-ledger.json") "work-ledger.json"
Check-Json (Join-Path $Root "System/state/maintenance-state.json") "maintenance-state.json"
Check-Json (Join-Path $Root "System/state/watch-state.json") "watch-state.json"
Check-Json (Join-Path $Root "System/task_templates.json") "task_templates.json"

$indexPath = Join-Path $Root "System/index.html"
$indexSize = 0
if (Test-Path -LiteralPath $indexPath) {
  $indexSize = (Get-Item -LiteralPath $indexPath).Length
  try {
    $html = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)
    $m = [regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
    if ($m.Success) { [void]($m.Groups[1].Value | ConvertFrom-Json) } else { [void]$invalid.Add("System/index.html task JSON block missing") }
  } catch { [void]$invalid.Add("System/index.html task JSON invalid") }
}
$dbPath = Join-Path $Root "System/database/TaskPilot_Database.xlsx"
$dbSize = 0; if (Test-Path -LiteralPath $dbPath) { $dbSize = (Get-Item -LiteralPath $dbPath).Length }
$tempSize = Dir-Size $tempDir
$tempCount = 0
if (Test-Path -LiteralPath $tempDir) { $tempCount = @(Get-ChildItem -LiteralPath $tempDir -Recurse -File -Force -ErrorAction SilentlyContinue).Count }
$sysSize = Dir-Size (Join-Path $Root "System")
$toolsSize = Dir-Size (Join-Path $Root "System/Software")
$sysDataSize = $sysSize - $toolsSize
if ($sysDataSize -lt 0) { $sysDataSize = 0 }
$logsSize = Dir-Size $logsDir
$archiveSize = Dir-Size (Join-Path $Root "System/Archive")

$warn = New-Object System.Collections.ArrayList
if ($invalid.Count -gt 0) { foreach ($x in $invalid) { [void]$warn.Add($x) } }
if ($indexSize -gt 2097152) { [void]$warn.Add("System/index.html over 2 MB - click Archive completed / clean tasks or remove old task images") }
if ($dbSize -gt 5242880) { [void]$warn.Add("TaskPilot_Database.xlsx over 5 MB - propose archive/cleanup to owner") }
if ($tempSize -gt 52428800) { [void]$warn.Add("System/Temp over 50 MB - check checkpoints, clean unused scratch") }
if ($logsSize -gt 5242880) { [void]$warn.Add("System/logs over 5 MB - review archives/retention") }
if ($sysDataSize -gt 26214400) { [void]$warn.Add("System (without System/Software) over 25 MB - review files (keep templates/housekeeping)") }

$report = "housekeeping " + $nowText + ": index=" + (Fmt-Size $indexSize) + " db=" + (Fmt-Size $dbSize) + " logs=" + (Fmt-Size $logsSize) + " system=" + (Fmt-Size $sysSize) + " software=" + (Fmt-Size $toolsSize) + " archive=" + (Fmt-Size $archiveSize) + " temp=" + (Fmt-Size $tempSize) + " (" + $tempCount + " files)"
if ($notes.Count -gt 0) { $report += " | actions: " + ($notes -join "; ") }
if ($warn.Count -gt 0) { $report += " | warnings: " + ($warn -join "; ") }
Write-Output $report
if (-not $DryRun) {
  try { Append-Utf8 $watchLog ("- " + $report + "`r`n") } catch { }
} else {
  Write-Output ("DRY RUN - nothing changed. " + ($notes -join "; "))
}
