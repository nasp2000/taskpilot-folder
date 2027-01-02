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

function Get-IsoWeekText([datetime]$Date) {
  $d = $Date.Date
  $dow = [int]$d.DayOfWeek; if ($dow -eq 0) { $dow = 7 }
  $thu = $d.AddDays(4 - $dow)
  $year = $thu.Year
  $jan4 = New-Object datetime($year, 1, 4)
  $jan4Dow = [int]$jan4.DayOfWeek; if ($jan4Dow -eq 0) { $jan4Dow = 7 }
  $week1Mon = $jan4.AddDays(1 - $jan4Dow)
  $week = [int][Math]::Floor(($thu - $week1Mon).TotalDays / 7) + 1
  return ("{0}-W{1:00}" -f $year, $week)
}
$week = Get-IsoWeekText $now
$today = $now.ToString("yyyy-MM-dd", $Inv)
$statePath = Join-Path $Root "System/state/maintenance-state.json"
$periodStart = $now.Date.AddDays(-6).ToString("yyyy-MM-dd", $Inv)
if (Test-Path -LiteralPath $statePath) {
  try {
    $oldSt = [System.IO.File]::ReadAllText($statePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    $lastD = [string]$oldSt.lastAuditDate
    if ($lastD -match '^\d{4}-\d{2}-\d{2}$') { $periodStart = $lastD }
  } catch { }
}
$taskCounts = @{ DONE = 0; BLOCKED = 0; CANCELLED = 0; IN_PROGRESS = 0; STARTED = 0; NEW = 0; REOPEN = 0; REVIEW = 0 }
$taskTotal = 0; $taskFailures = 0; $blockedLines = New-Object System.Collections.ArrayList
try {
  $idxTxt = [System.IO.File]::ReadAllText($indexPath, [System.Text.Encoding]::UTF8)
  $im = [regex]::Match($idxTxt, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  if ($im.Success) {
    $idxObj = $im.Groups[1].Value | ConvertFrom-Json
    foreach ($t in @($idxObj.tasks)) {
      if ($null -eq $t) { continue }
      $taskTotal++
      $stName = ([string]$t.state).ToUpperInvariant()
      if ($taskCounts.ContainsKey($stName)) { $taskCounts[$stName]++ }
      if ([int]$t.failures -gt 0) { $taskFailures++ }
      if ($stName -eq 'BLOCKED') { [void]$blockedLines.Add("- " + [string]$t.id + " - " + [string]$t.title + ": " + [string]$t.missing) }
    }
  }
} catch { }
$ledgerTotal = 0; $ledgerDone = 0; $ledgerMissing = 0; $pendingLines = New-Object System.Collections.ArrayList
$ledgerPath = Join-Path $Root "System/state/work-ledger.json"
if (Test-Path -LiteralPath $ledgerPath) {
  try {
    $ldObj = [System.IO.File]::ReadAllText($ledgerPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($pr in $ldObj.files.PSObject.Properties) {
      $ledgerTotal++
      $e = $pr.Value; $est = ([string]$e.state).ToUpperInvariant()
      if ($est -eq 'DONE') {
        $ledgerDone++
        $missing = $false
        foreach ($o in @($e.outputs)) { if (-not [string]::IsNullOrWhiteSpace([string]$o) -and -not (Test-Path -LiteralPath (Join-Path (Join-Path $Root 'Done') ([string]$o).Replace('\','/')) -PathType Leaf)) { $missing = $true } }
        if (@($e.outputs).Count -eq 0) { $missing = $true }
        if ($missing) { $ledgerMissing++; [void]$pendingLines.Add("- " + $pr.Name + " (DONE output missing)") }
      } else {
        [void]$pendingLines.Add("- " + $pr.Name + " (" + [string]$e.state + " " + [string]$e.task + ")")
      }
    }
  } catch { }
}
$missingExamples = New-Object System.Collections.ArrayList
$workRoot = Join-Path $Root "Work"
if (Test-Path -LiteralPath $workRoot -PathType Container) {
  foreach ($exDir in @(Get-ChildItem -LiteralPath $workRoot -Recurse -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'Example' })) {
    $relEx = $exDir.FullName.Substring($workRoot.Length).TrimStart([char[]]@('\','/')).Replace('\','/')
    $folder = $relEx -replace '/?Example$', ''
    if (-not $folder) { continue }
    $ins = Join-Path $Root ("System/instructions/" + $folder + "/instructions.md")
    if (-not (Test-Path -LiteralPath $ins -PathType Leaf)) { [void]$missingExamples.Add($folder) }
  }
}
$openFollowUps = 0
$fuPath = Join-Path $Root "System/audits/FOLLOW-UP.md"
if (Test-Path -LiteralPath $fuPath) {
  try {
    $fuTxt = [System.IO.File]::ReadAllText($fuPath, [System.Text.Encoding]::UTF8)
    foreach ($ln in ($fuTxt -split "`r?`n")) { if ($ln -match '^\|' -and $ln -match '\|\s*(Open|In progress)\s*\|') { $openFollowUps++ } }
  } catch { }
}
$errorsCount = $warn.Count + $blockedLines.Count + $pendingLines.Count + $missingExamples.Count
$actionsForAudit = @($notes.ToArray())
$auditLines = New-Object System.Collections.ArrayList
[void]$auditLines.Add("<!-- taskpilot:auto-audit v1 -->")
[void]$auditLines.Add("# TaskPilot weekly audit - " + $week)
[void]$auditLines.Add("")
[void]$auditLines.Add("- Audited on: " + $nowText + " (local)")
[void]$auditLines.Add("- Period: " + $periodStart + " to " + $today)
[void]$auditLines.Add("- Generated by: System/scripts/Maintain-TaskPilot.ps1 (deterministic, no LLM)")
[void]$auditLines.Add("- Tasks: " + $taskCounts.DONE + " done, " + $taskCounts.BLOCKED + " blocked, " + $taskCounts.CANCELLED + " cancelled, " + ($taskCounts.IN_PROGRESS + $taskCounts.STARTED) + " in progress, " + $taskCounts.REOPEN + " reopen, " + $taskCounts.NEW + " new, " + $taskCounts.REVIEW + " review, " + $taskFailures + " with failures")
[void]$auditLines.Add("")
[void]$auditLines.Add("## Summary")
[void]$auditLines.Add("- Total tasks: " + $taskTotal + "; ledger inputs: " + $ledgerTotal + " (" + $ledgerDone + " done, " + $ledgerMissing + " done with missing outputs); missing folder skills: " + $missingExamples.Count + "; open follow-ups: " + $openFollowUps + ".")
[void]$auditLines.Add("")
[void]$auditLines.Add("## Size & organisation")
[void]$auditLines.Add("- index: " + (Fmt-Size $indexSize) + "; db: " + (Fmt-Size $dbSize) + "; logs: " + (Fmt-Size $logsSize) + "; system: " + (Fmt-Size $sysSize) + " (software " + (Fmt-Size $toolsSize) + "); archive: " + (Fmt-Size $archiveSize) + "; temp: " + (Fmt-Size $tempSize) + " (" + $tempCount + " files).")
[void]$auditLines.Add("")
[void]$auditLines.Add("## Warnings")
if ($warn.Count -eq 0) { [void]$auditLines.Add("- none") } else { foreach ($w in $warn) { [void]$auditLines.Add("- " + $w) } }
[void]$auditLines.Add("")
[void]$auditLines.Add("## Blocked tasks")
if ($blockedLines.Count -eq 0) { [void]$auditLines.Add("- none") } else { foreach ($bl in $blockedLines) { [void]$auditLines.Add($bl) } }
[void]$auditLines.Add("")
[void]$auditLines.Add("## Pending Work inputs")
if ($pendingLines.Count -eq 0) { [void]$auditLines.Add("- none") } else { foreach ($pl in $pendingLines) { [void]$auditLines.Add($pl) } }
[void]$auditLines.Add("")
[void]$auditLines.Add("## Safe housekeeping actions")
if ($actionsForAudit.Count -eq 0) { [void]$auditLines.Add("- none") } else { foreach ($a in $actionsForAudit) { [void]$auditLines.Add("- " + $a) } }
$auditDir = Join-Path $Root "System/audits"
$auditFile = "audit-" + $week + ".md"
$auditRel = "System/audits/" + $auditFile
$auditPath = Join-Path $auditDir $auditFile
if ($DryRun) {
  [void]$notes.Add("would write " + $auditRel + " and update maintenance-state/index")
} else {
  if (-not (Test-Path -LiteralPath $auditDir -PathType Container)) { [void](New-Item -ItemType Directory -Path $auditDir -Force) }
  if (-not (Test-Path -LiteralPath $auditPath -PathType Leaf)) {
    Write-Utf8 $auditPath (($auditLines -join "`r`n") + "`r`n")
    [void]$notes.Add("wrote " + $auditRel)
  } else {
    [void]$notes.Add("kept existing " + $auditRel)
  }
  $row = "| " + $week + " | " + $nowText + " | [" + $auditFile + "](" + $auditFile + ") | " + $taskCounts.DONE + "/" + $taskCounts.BLOCKED + "/" + $taskCounts.CANCELLED + " | " + $errorsCount + " | 0 | " + $openFollowUps + " |"
  $indexPathAudit = Join-Path $auditDir "INDEX.md"
  if (Test-Path -LiteralPath $indexPathAudit -PathType Leaf) {
    $idxLines = New-Object System.Collections.ArrayList
    foreach ($ln in [System.IO.File]::ReadAllLines($indexPathAudit, [System.Text.Encoding]::UTF8)) {
      if ($ln -match '^\|\s*\(no audits yet\)') { [void]$idxLines.Add($row) } else { [void]$idxLines.Add($ln) }
    }
    $hasRow = $false
    foreach ($ln in $idxLines) { if ($ln.Contains("(" + $auditFile + ")")) { $hasRow = $true; break } }
    if (-not $hasRow) {
      $lastTable = -1
      for ($i = 0; $i -lt $idxLines.Count; $i++) { if ($idxLines[$i].StartsWith('|')) { $lastTable = $i } }
      if ($lastTable -ge 0) { $idxLines.Insert($lastTable + 1, $row) } else { [void]$idxLines.Add($row) }
    }
    Write-Utf8 $indexPathAudit (($idxLines -join "`r`n") + "`r`n")
  } else {
    Write-Utf8 $indexPathAudit ("# Maintenance audits — index`r`n`r`n| Week | Audited on | Report | Tasks D/B/C | Errors | Proposals | Open follow-ups |`r`n|---|---|---|---|---|---|---|`r`n" + $row + "`r`n")
  }
  $stMap = [ordered]@{}
  if (Test-Path -LiteralPath $statePath) {
    try {
      $oldState = [System.IO.File]::ReadAllText($statePath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
      foreach ($p in $oldState.PSObject.Properties) { $stMap[$p.Name] = $p.Value }
    } catch { }
  }
  $stMap['schema'] = 'taskpilot.maintenance-state.v1'
  $stMap['lastAuditDate'] = $today
  $stMap['lastAuditWeek'] = $week
  $stMap['lastAuditReport'] = $auditRel
  $stMap['openFollowUps'] = $openFollowUps
  $stMap['updated'] = $nowText
  Write-Utf8 $statePath (ConvertTo-Json -InputObject $stMap -Depth 6)
  try {
    if (-not (Test-Path -LiteralPath $logsDir -PathType Container)) { [void](New-Item -ItemType Directory -Path $logsDir -Force) }
    Append-Utf8 $execLog ("- " + $nowText + " | maintenance | auto audit " + $week + " (deterministic housekeeping) | " + $auditRel)
  } catch { }
}
$report = "housekeeping " + $nowText + ": index=" + (Fmt-Size $indexSize) + " db=" + (Fmt-Size $dbSize) + " logs=" + (Fmt-Size $logsSize) + " system=" + (Fmt-Size $sysSize) + " software=" + (Fmt-Size $toolsSize) + " archive=" + (Fmt-Size $archiveSize) + " temp=" + (Fmt-Size $tempSize) + " (" + $tempCount + " files)"
if ($notes.Count -gt 0) { $report += " | actions: " + ($notes -join "; ") }
if ($warn.Count -gt 0) { $report += " | warnings: " + ($warn -join "; ") }
Write-Output $report
if (-not $DryRun) {
  try { Append-Utf8 $watchLog ("- " + $report + "`r`n") } catch { }
} else {
  Write-Output ("DRY RUN - nothing changed. " + ($notes -join "; "))
}
