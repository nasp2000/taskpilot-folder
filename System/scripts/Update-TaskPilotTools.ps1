# Weekly updater for tools downloaded into System/Software (FreePlots, SolidCraft).
# Only updates tools that already exist locally in System/Software; never downloads a tool that is not there
# and never duplicates a system-installed application (see Get-TaskPilotTools.ps1).
# Scheduled weekly by Install-TaskPilotScheduler.ps1 (Windows task / Linux cron); safe to run manually.
param(
  [string]$Root = "",
  [switch]$DryRun
)
$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) }
$Root = [System.IO.Path]::GetFullPath($Root)
$softDir = Join-Path $Root 'System/Software'
$logDir = Join-Path $Root 'System/logs'
if (-not (Test-Path -LiteralPath $logDir)) { [void](New-Item -ItemType Directory -Force -Path $logDir) }
$logPath = Join-Path $logDir 'tools-update.log'
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)

function Write-UpdateLog([string]$Line) {
  try { Add-Content -LiteralPath $logPath -Value ("- " + (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') + " | " + $Line) -Encoding UTF8 } catch { }
}

$tools = New-Object 'System.Collections.Generic.List[string]'
if (Test-Path -LiteralPath $softDir -PathType Container) {
  $fpExe = if ($onWindows) { 'FreePlots.exe' } else { 'FreePlots' }
  $hasFp = (Test-Path -LiteralPath (Join-Path $softDir $fpExe) -PathType Leaf) -or
           (Test-Path -LiteralPath (Join-Path $softDir 'freeplots.json') -PathType Leaf)
  if ($hasFp) { [void]$tools.Add('FreePlots') }
  $hasSc = (Test-Path -LiteralPath (Join-Path $softDir 'solidcraft.json') -PathType Leaf) -or
           (Test-Path -LiteralPath (Join-Path $softDir 'solidcraft') -PathType Container)
  if ($hasSc) { [void]$tools.Add('SolidCraft') }
}
if ($tools.Count -eq 0) {
  $msg = 'no downloaded tools in System/Software; nothing to update'
  Write-Output $msg
  Write-UpdateLog $msg
  exit 0
}
$psExe = $null
try { $psExe = (Get-Process -Id $PID).Path } catch { }
if (-not $psExe) { $psExe = if ($onWindows) { 'powershell.exe' } else { 'pwsh' } }
$getter = Join-Path $PSScriptRoot 'Get-TaskPilotTools.ps1'
$argList = @('-NoProfile')
if ($onWindows -and ($psExe -match '(?i)powershell\.exe$')) { $argList += @('-ExecutionPolicy', 'Bypass') }
$argList += @('-File', $getter, '-Root', $Root, '-Force', '-Tool', ($tools -join ','))
if ($DryRun) { $argList += '-DryRun' }
Write-UpdateLog ("weekly tools update starting: " + ($tools -join ', ') + $(if ($DryRun) { ' (dry-run)' } else { '' }))
$out = @(& $psExe @argList 2>&1 | ForEach-Object { [string]$_ })
$code = $LASTEXITCODE
foreach ($line in $out) {
  Write-Output $line
  Write-UpdateLog $line
}
Write-UpdateLog ("weekly tools update finished exit=" + $code)
exit $code
