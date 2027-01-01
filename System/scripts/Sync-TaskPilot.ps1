# Sync the clean TaskPilot source folder into an in-use TaskPilot folder.
# Preserves the target board tasks/settings, Work/Done, state, logs, Archive, Software, skills and other runtime data.
# Usage: pwsh -NoProfile -File System/scripts/Sync-TaskPilot.ps1 -SourceDir <repo> -TargetDir <in-use folder> [-DryRun]
param(
  [string]$SourceDir = "",
  [Parameter(Mandatory = $true)][string]$TargetDir,
  [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($SourceDir)) { $SourceDir = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) } else { $SourceDir = [System.IO.Path]::GetFullPath($SourceDir) }
$TargetDir = [System.IO.Path]::GetFullPath($TargetDir)
if (-not (Test-Path -LiteralPath (Join-Path $SourceDir "System/index.html") -PathType Leaf)) { throw ("source System/index.html not found in " + $SourceDir) }

function Read-Text([string]$Path) { return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) }
function Write-Text([string]$Path, [string]$Text) { [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false))) }
function Get-Sha([string]$Path) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($sha.ComputeHash([System.IO.File]::ReadAllBytes($Path))).Replace('-', '').ToLowerInvariant()) } finally { $sha.Dispose() }
}
function Get-Block([string]$Html) { return [regex]::Match($Html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>') }
function Test-SyncRel([string]$Rel) {
  $r = $Rel.Replace('\', '/')
  if ($r -match '(^|/)\.\.(/|$)' -or $r.StartsWith('/')) { return $false }
  if ($r -eq 'System/index.html' -or $r -eq 'README.md' -or $r -eq 'CONTRIBUTING.md' -or $r -eq 'LICENSE' -or $r -eq '.gitignore' -or $r -eq '.gitattributes' -or $r -eq 'TaskPilot-Windows.vbs' -or $r -eq 'TaskPilot-Linux.sh') { return $true }
  if ($r -eq 'System/task_templates.json' -or $r -eq 'System/task_templates.md' -or $r -eq 'System/agents.json' -or $r -eq 'System/runner.json' -or $r -eq 'System/permissions.json') { return $true }
  if ($r -match '^System/(AGENT|CLONE|DOCGEN|PILOT|PORTABILITY|README|SETUP|plan_3_weeks|prompts|prompt_start)\.md$') { return $true }
  if ($r -match '^System/(scripts|automations|Skills|pilot|tests|models)/') { return $true }
  return $false
}
function Copy-Safe([string]$Source, [string]$Destination) {
  $parent = Split-Path -Parent $Destination
  if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $parent) }
  if (Test-Path -LiteralPath $Destination -PathType Leaf) {
    try {
      $attrs = [int][System.IO.File]::GetAttributes($Destination)
      $mask = [int][System.IO.FileAttributes]::ReadOnly -bor [int][System.IO.FileAttributes]::Hidden -bor [int][System.IO.FileAttributes]::System
      $newAttrs = $attrs -band (-bnot $mask)
      if ($newAttrs -ne $attrs) { [System.IO.File]::SetAttributes($Destination, [System.IO.FileAttributes]$newAttrs) }
    } catch { }
  }
  [System.IO.File]::Copy($Source, $Destination, $true)
}

if (-not (Test-Path -LiteralPath $TargetDir -PathType Container)) {
  if ($DryRun) { Write-Output ("Would create " + $TargetDir); return }
  [void](New-Item -ItemType Directory -Force -Path $TargetDir)
}
if (-not $DryRun) {
  foreach ($d in @("Work","Done")) {
    $dp = Join-Path $TargetDir $d
    if (-not (Test-Path -LiteralPath $dp -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dp) }
  }
}
$stamp = (Get-Date).ToString("yyyyMMdd-HHmmss", $Inv)
$backupDir = Join-Path (Join-Path (Join-Path (Join-Path $TargetDir "System") "Archive") "sync-backups") $stamp
$changed = New-Object System.Collections.ArrayList
$all = New-Object System.Collections.ArrayList

# Source project files (only whitelisted paths; no .git, runtime, Work/Done, state, Archive, Software, tools binaries).
foreach ($f in @(Get-ChildItem -LiteralPath $SourceDir -Recurse -File -Force -ErrorAction SilentlyContinue)) {
  $rel = $f.FullName.Substring($SourceDir.Length).TrimStart([char[]]@('\','/')).Replace('\','/')
  if (-not (Test-SyncRel $rel)) { continue }
  if ($f.Name.EndsWith('.tmp') -or $f.Name.EndsWith('.bak')) { continue }
  if ($rel -eq 'System/runner.json' -and (Test-Path -LiteralPath (Join-Path $TargetDir 'System/runner.json') -PathType Leaf)) { continue }
  if ($rel -ne 'System/index.html') { [void]$all.Add($rel) }
}

# System/index.html merge (source HTML + target local task/settings block).
$srcIndex = Join-Path $SourceDir "System/index.html"
$dstIndex = Join-Path $TargetDir "System/index.html"
$mergedIndex = Read-Text $srcIndex
if (Test-Path -LiteralPath $dstIndex -PathType Leaf) {
  $localHtml = Read-Text $dstIndex
  $lm = Get-Block $localHtml
  $nm = Get-Block $mergedIndex
  if (-not $lm.Success) { throw "target System/index.html has no taskpilot-tasks JSON block" }
  if (-not $nm.Success) { throw "source System/index.html has no taskpilot-tasks JSON block" }
  try { $obj = $lm.Groups[1].Value | ConvertFrom-Json } catch { throw "target taskpilot-tasks block is not valid JSON" }
  $obj | Add-Member -NotePropertyName "_sourceSync" -NotePropertyValue $stamp -Force
  $block = ConvertTo-Json -InputObject $obj -Depth 12
  $lg = $nm.Groups[1]
  $mergedIndex = $mergedIndex.Substring(0, $lg.Index) + $block + $mergedIndex.Substring($lg.Index + $lg.Length)
  $tmpStage = Join-Path ([System.IO.Path]::GetTempPath()) ("taskpilot-sync-index-" + [guid]::NewGuid().ToString("N") + ".html")
  try { Write-Text $tmpStage $mergedIndex; $srcIndex = $tmpStage } finally { }
}
[void]$all.Add("System/index.html")

foreach ($rel in @($all | Sort-Object -Unique)) {
  $src = if ($rel -eq 'System/index.html') { $srcIndex } else { Join-Path $SourceDir $rel }
  if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }
  $dst = Join-Path $TargetDir $rel
  $same = $false
  if (Test-Path -LiteralPath $dst -PathType Leaf) {
    try { $same = ((Get-Sha $src) -eq (Get-Sha $dst)) } catch { $same = $false }
  }
  if ($same) { continue }
  [void]$changed.Add($rel)
  if ($DryRun) { Write-Output ("Would update " + $rel); continue }
  if (Test-Path -LiteralPath $dst -PathType Leaf) {
    $bpath = Join-Path $backupDir $rel
    Copy-Safe $dst $bpath
  }
  Copy-Safe $src $dst
  if ($rel.EndsWith('.sh')) { try { & chmod +x $dst 2>$null } catch { } }
}
if ($srcIndex -like "*taskpilot-sync-index-*") { try { Remove-Item -LiteralPath $srcIndex -Force -ErrorAction SilentlyContinue } catch { } }
if ($DryRun) { Write-Output ("Would sync " + $changed.Count + " file(s) from " + $SourceDir + " to " + $TargetDir + " (backup " + $backupDir + ")"); return }
Write-Output ("Synced " + $changed.Count + " file(s) from " + $SourceDir + " to " + $TargetDir)
if ($changed.Count -gt 0) { Write-Output ("Backup: " + $backupDir) }
