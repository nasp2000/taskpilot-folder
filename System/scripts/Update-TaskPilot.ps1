# TaskPilot self-update from the public GitHub repository (portable, no admin).
# Preserves user data (System/index.html tasks/settings, Work/, Done/, state, logs, archive, software, skills, templates)
# and backs up every replaced source file under System/Archive/update-backups/.
#
# Manual:
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Update-TaskPilot.ps1 -Root <root>
#   pwsh -NoProfile -File System/scripts/Update-TaskPilot.ps1 -Root <root>
# Preview: add -DryRun. Force reapply: -Force. Offline/test: -ArchivePath <zip> -CommitSha <id>.
param(
  [string]$Root = "",
  [switch]$DryRun,
  [switch]$Force,
  [string]$ArchivePath = "",
  [string]$CommitSha = "",
  [string]$SourceRepo = "nasp2000/taskpilot-folder",
  [string]$Branch = "main"
)
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
} else {
  $Root = [System.IO.Path]::GetFullPath($Root)
}
if (-not (Test-Path -LiteralPath (Join-Path $Root "System/index.html") -PathType Leaf)) { throw ("System/index.html not found in TaskPilot root: " + $Root) }
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)

function Read-Utf8([string]$Path) { return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) }
function Write-Utf8([string]$Path, [string]$Text) {
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
function Get-NowText { return (Get-Date).ToString("yyyy-MM-dd HH:mm", $Inv) }
function Copy-TaskPilotUpdateFile([string]$Source, [string]$Destination) {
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
function Get-BlockMatch([string]$Html) { return [regex]::Match($Html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>') }
function Get-FileSha([string]$Path) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $fs = [System.IO.File]::OpenRead($Path)
    try { return ([BitConverter]::ToString($sha.ComputeHash($fs)).Replace('-', '').ToLowerInvariant()) } finally { $fs.Dispose() }
  } finally { $sha.Dispose() }
}
function Test-SameFile([string]$A, [string]$B) {
  if (-not (Test-Path -LiteralPath $A -PathType Leaf) -or -not (Test-Path -LiteralPath $B -PathType Leaf)) { return $false }
  return ((Get-FileSha $A) -eq (Get-FileSha $B))
}
function Write-UpdateLog([string]$Line) {
  if ($DryRun) { return }
  $logPath = Join-Path (Join-Path (Join-Path $Root "System") "logs") "update.log"
  $dir = Split-Path -Parent $logPath
  if (-not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::AppendAllText($logPath, ($Line + "`n"), $enc)
}
function Test-IsUpdateRel([string]$Rel) {
  $r = $Rel.Replace('\', '/')
  if ($r -eq 'System/index.html' -or $r -eq 'README.md' -or $r -eq 'CONTRIBUTING.md' -or $r -eq 'LICENSE' -or $r -eq '.gitignore' -or $r -eq '.gitattributes' -or $r -eq 'TaskPilot-Windows.vbs' -or $r -eq 'TaskPilot-Linux.sh') { return $true }
  if ($r -eq 'System/task_templates.json' -or $r -eq 'System/task_templates.md' -or $r -eq 'System/agents.json' -or $r -eq 'System/runner.json' -or $r -eq 'System/permissions.json') { return $true }
  if ($r -match '^System/(AGENT|CLONE|DOCGEN|PILOT|PORTABILITY|README|SETUP|plan_3_weeks|prompts|prompt_start)\.md$') { return $true }
  if ($r -match '^System/(scripts|automations|Skills|pilot|tests|models)/') { return $true }
  return $false
}
function Get-UpdateStatePath { return (Join-Path (Join-Path (Join-Path $Root "System") "state") "update-state.json") }
function Read-UpdateState {
  $p = Get-UpdateStatePath
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
  try { return (Read-Utf8 $p | ConvertFrom-Json) } catch { return $null }
}
function Get-LatestCommitSha {
  $url = "https://api.github.com/repos/" + $SourceRepo + "/commits/" + $Branch
  $headers = @{ "User-Agent" = "TaskPilot-Updater"; "Accept" = "application/vnd.github+json" }
  $resp = Invoke-RestMethod -Uri $url -Headers $headers -TimeoutSec 60
  $sha = [string]$resp.sha
  if (-not $sha) { throw "GitHub API returned no commit sha" }
  return $sha.Trim()
}
function Download-UpdateArchive([string]$Sha, [string]$Dest) {
  $url = "https://codeload.github.com/" + $SourceRepo + "/zip/" + $Sha
  $headers = @{ "User-Agent" = "TaskPilot-Updater" }
  Invoke-WebRequest -Uri $url -Headers $headers -OutFile $Dest -TimeoutSec 120 -UseBasicParsing
}

function Test-UpdatesAllowed {
  try {
    $html = Read-Utf8 (Join-Path $Root "System/index.html")
    $m = Get-BlockMatch $html
    if (-not $m.Success) { return $true }
    $data = $m.Groups[1].Value | ConvertFrom-Json
    if ($null -eq $data -or $null -eq $data.settings -or $null -eq $data.settings.automation) { return $true }
    if ($data.settings.automation.PSObject.Properties.Name -contains "updates") { return [bool]$data.settings.automation.updates }
    return $true
  } catch { return $true }
}
if (-not (Test-UpdatesAllowed)) {
  Write-Output "TaskPilot-Update: updates are disabled in Settings."
  exit 0
}

$state = Read-UpdateState
$oldCommit = ""
if ($null -ne $state -and $state.PSObject.Properties.Name -contains "commit") { $oldCommit = [string]$state.commit }
$nowText = Get-NowText
$tempRoot = Join-Path (Join-Path $Root "System") "Temp"
if (-not (Test-Path -LiteralPath $tempRoot -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $tempRoot) }
$runId = [guid]::NewGuid().ToString("N")
$stageDir = Join-Path $tempRoot ("update-" + $runId)
$zipFile = ""
$downloadedZip = $false

try {
  if (-not [string]::IsNullOrWhiteSpace($ArchivePath)) {
    $zipFile = [System.IO.Path]::GetFullPath($ArchivePath)
    if (-not (Test-Path -LiteralPath $zipFile -PathType Leaf)) { throw ("archive not found: " + $ArchivePath) }
    if ([string]::IsNullOrWhiteSpace($CommitSha)) { $targetCommit = "local-archive" } else { $targetCommit = $CommitSha.Trim() }
  } elseif (-not [string]::IsNullOrWhiteSpace($CommitSha)) {
    $targetCommit = $CommitSha.Trim()
    $zipFile = Join-Path $tempRoot ("taskpilot-update-" + $runId + ".zip")
    Download-UpdateArchive $targetCommit $zipFile
    $downloadedZip = $true
  } else {
    $targetCommit = Get-LatestCommitSha
    if (-not $Force -and $oldCommit -and $oldCommit -eq $targetCommit) {
      Write-Output ("TaskPilot-Update: up to date (" + $targetCommit.Substring(0, [Math]::Min(7, $targetCommit.Length)) + ")")
      exit 0
    }
    $zipFile = Join-Path $tempRoot ("taskpilot-update-" + $runId + ".zip")
    Download-UpdateArchive $targetCommit $zipFile
    $downloadedZip = $true
  }
  if (-not $Force -and $oldCommit -and $oldCommit -eq $targetCommit) {
    Write-Output ("TaskPilot-Update: up to date (" + $targetCommit.Substring(0, [Math]::Min(7, $targetCommit.Length)) + ")")
    exit 0
  }

  if (-not (Test-Path -LiteralPath $stageDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $stageDir) }
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $zip = [System.IO.Compression.ZipFile]::OpenRead($zipFile)
  $stagedRels = New-Object System.Collections.ArrayList
  $rootPrefix = $null
  try {
    foreach ($entry in $zip.Entries) {
      if ($entry.FullName.EndsWith("/")) { continue }
      $name = $entry.FullName.Replace('\', '/')
      if ($name.StartsWith("/") -or $name -match '(^|/)\.\.(/|$)' -or $name -match '^[A-Za-z]:') {
        throw ("unsafe path in update archive: " + $entry.FullName)
      }
      $parts = $name.Split('/')
      if ($parts.Length -lt 2) { continue }
      $prefix = $parts[0]
      if ($null -eq $rootPrefix) { $rootPrefix = $prefix }
      elseif ($prefix -ne $rootPrefix) { throw ("update archive has multiple root folders") }
      $relParts = @()
      for ($i = 1; $i -lt $parts.Length; $i++) { if ($parts[$i]) { $relParts += $parts[$i] } }
      $rel = ($relParts -join '/')
      if (-not $rel) { continue }
      if (-not (Test-IsUpdateRel $rel)) { continue }
      $dest = [System.IO.Path]::GetFullPath((Join-Path $stageDir $rel))
      $stageFull = [System.IO.Path]::GetFullPath($stageDir)
      if (-not $dest.StartsWith($stageFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw ("unsafe extracted path: " + $rel)
      }
      $parent = Split-Path -Parent $dest
      if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $parent) }
      $inStream = $entry.Open()
      try {
        $outStream = [System.IO.File]::Create($dest)
        try { $inStream.CopyTo($outStream) } finally { $outStream.Dispose() }
      } finally { $inStream.Dispose() }
      [void]$stagedRels.Add($rel)
    }
  } finally { $zip.Dispose() }

  if (-not (Test-Path -LiteralPath (Join-Path $stageDir "System/index.html") -PathType Leaf)) { throw "update archive is missing System/index.html" }
  if (-not (Test-Path -LiteralPath (Join-Path $stageDir "System/scripts/TaskPilot-Watch.ps1") -PathType Leaf)) { throw "update archive is missing System/scripts/TaskPilot-Watch.ps1" }

  # Merge the new System/index.html source with the user's local task/settings block.
  $localIndex = Join-Path $Root "System/index.html"
  $legacyIndex = Join-Path $Root "index.html"
  $legacyUsed = $false
  if (-not (Test-Path -LiteralPath $localIndex -PathType Leaf) -and (Test-Path -LiteralPath $legacyIndex -PathType Leaf)) { $localIndex = $legacyIndex; $legacyUsed = $true }
  $localHtml = Read-Utf8 $localIndex
  $localMatch = Get-BlockMatch $localHtml
  if (-not $localMatch.Success) { throw "local System/index.html has no taskpilot-tasks JSON block" }
  try { $localObj = $localMatch.Groups[1].Value | ConvertFrom-Json } catch { throw "local taskpilot-tasks block is not valid JSON" }
  $localObj | Add-Member -NotePropertyName "_selfUpdate" -NotePropertyValue $targetCommit -Force
  $localBlock = ConvertTo-Json -InputObject $localObj -Depth 12
  $newIndexStage = Join-Path $stageDir "System/index.html"
  $newHtml = Read-Utf8 $newIndexStage
  $newMatch = Get-BlockMatch $newHtml
  if (-not $newMatch.Success) { throw "update System/index.html has no taskpilot-tasks JSON block" }
  try { $null = ($newMatch.Groups[1].Value | ConvertFrom-Json) } catch { throw "update taskpilot-tasks block is not valid JSON" }
  $lg = $newMatch.Groups[1]
  $mergedHtml = $newHtml.Substring(0, $lg.Index) + $localBlock + $newHtml.Substring($lg.Index + $lg.Length)
  $mergedMatch = Get-BlockMatch $mergedHtml
  if (-not $mergedMatch.Success) { throw "merged System/index.html lost the taskpilot-tasks block" }
  try { $null = ($mergedMatch.Groups[1].Value | ConvertFrom-Json) } catch { throw "merged taskpilot-tasks block is not valid JSON" }
  Write-Utf8 $newIndexStage $mergedHtml

  # Work out which files actually differ from the local copy.
  $changed = New-Object System.Collections.ArrayList
  foreach ($rel in @($stagedRels.ToArray() | Sort-Object)) {
    $src = Join-Path $stageDir $rel
    $dst = Join-Path $Root $rel
    if (-not (Test-SameFile $src $dst)) { [void]$changed.Add($rel) }
  }
  $shortNew = $targetCommit.Substring(0, [Math]::Min(7, $targetCommit.Length))
  $shortOld = if ($oldCommit) { $oldCommit.Substring(0, [Math]::Min(7, $oldCommit.Length)) } else { "initial" }
  if ($changed.Count -eq 0) {
    if (-not $DryRun) {
      $st = [ordered]@{ schema = "taskpilot.update.v1"; commit = $targetCommit; previousCommit = $oldCommit; updatedAt = $(if ($null -ne $state -and $state.PSObject.Properties.Name -contains "updatedAt") { [string]$state.updatedAt } else { "" }); lastChecked = $nowText; source = ("https://github.com/" + $SourceRepo); changedFiles = @() }
      Write-Utf8 (Get-UpdateStatePath) (ConvertTo-Json -InputObject $st -Depth 8)
    }
    Write-Output ("TaskPilot-Update: already up to date (content unchanged, " + $shortNew + ")")
    exit 0
  }
  if ($DryRun) {
    Write-Output ("TaskPilot-Update: would update " + $shortOld + " -> " + $shortNew + " (" + $changed.Count + " file(s))")
    foreach ($rel in $changed) { Write-Output ("  " + $rel) }
    exit 0
  }

  $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss", $Inv)
  $backupDir = Join-Path (Join-Path (Join-Path (Join-Path $Root "System") "Archive") "update-backups") $stamp
  $b = 2
  while (Test-Path -LiteralPath $backupDir) { $backupDir = Join-Path (Join-Path (Join-Path (Join-Path $Root "System") "Archive") "update-backups") ($stamp + "-" + $b); $b++ }
  $backedUp = @()
  $applied = @()
  try {
    foreach ($rel in $changed) {
      $src = Join-Path $stageDir $rel
      $dst = Join-Path $Root $rel
      $dstParent = Split-Path -Parent $dst
      if ($dstParent -and -not (Test-Path -LiteralPath $dstParent -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dstParent) }
      $existed = Test-Path -LiteralPath $dst -PathType Leaf
      if ($existed) {
        $bpath = Join-Path $backupDir $rel
        Copy-TaskPilotUpdateFile $dst $bpath
      }
      Copy-TaskPilotUpdateFile $src $dst
      if (-not $onWindows -and $rel.EndsWith(".sh")) { try { & chmod +x $dst 2>$null } catch { } }
      $applied += [pscustomobject]@{ Rel = $rel; Existed = $existed; Backup = $(if ($existed) { Join-Path $backupDir $rel } else { "" }) }
    }
  } catch {
    foreach ($item in $applied) {
      try {
        if ($item.Existed) { Copy-TaskPilotUpdateFile $item.Backup (Join-Path $Root $item.Rel) }
        else { Remove-Item -LiteralPath (Join-Path $Root $item.Rel) -Force -ErrorAction SilentlyContinue }
      } catch { }
    }
    throw
  }
  $backupRel = "System/Archive/update-backups/" + (Split-Path -Leaf $backupDir)
  $stOut = [ordered]@{
    schema = "taskpilot.update.v1"
    commit = $targetCommit
    previousCommit = $oldCommit
    updatedAt = $nowText
    lastChecked = $nowText
    source = ("https://github.com/" + $SourceRepo)
    changedFiles = @($changed.ToArray())
    backup = $backupRel
  }
  Write-Utf8 (Get-UpdateStatePath) (ConvertTo-Json -InputObject $stOut -Depth 8)
  if ($legacyUsed -and (Test-Path -LiteralPath (Join-Path $Root "System/index.html") -PathType Leaf) -and (Test-Path -LiteralPath $legacyIndex -PathType Leaf)) {
    try {
      $lb = Join-Path $backupDir "index.html.legacy"
      Copy-TaskPilotUpdateFile $legacyIndex $lb
      Remove-Item -LiteralPath $legacyIndex -Force
    } catch { }
  }
  Write-UpdateLog ("- " + $nowText + " | updated " + $shortOld + " -> " + $shortNew + " | " + $changed.Count + " file(s) | backup " + $backupRel)
  Write-Output ("TaskPilot-Update: updated " + $shortOld + " -> " + $shortNew + " (" + $changed.Count + " file(s); backup " + $backupRel + ")")
  exit 0
} catch {
  $msg = $_.Exception.Message
  try { Write-UpdateLog ("- " + (Get-NowText) + " | ERROR " + $msg) } catch { }
  [Console]::Error.WriteLine("TaskPilot-Update: ERROR: " + $msg)
  exit 1
} finally {
  try { if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue } } catch { }
  if ($downloadedZip -and $zipFile) { try { if (Test-Path -LiteralPath $zipFile) { Remove-Item -LiteralPath $zipFile -Force -ErrorAction SilentlyContinue } } catch { } }
}
