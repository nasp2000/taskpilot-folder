# Native TaskPilot model list updater (Windows + Linux, PowerShell only, no external Tarefas/Python dependency).
# Seeds/refreshes System/state/hermes/opencode_llms.md and hermes_fallback.md from System/models templates,
# preserving each user's Sel selections and refreshing dates/prices from the bundled native templates.
param([string]$Root = "", [string]$TemplateDir = "", [switch]$DryRun)
$ErrorActionPreference = "Stop"
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) } else { $Root = [System.IO.Path]::GetFullPath($Root) }
if (-not $TemplateDir) { $TemplateDir = Join-Path $Root "System/models" } else { $TemplateDir = [System.IO.Path]::GetFullPath($TemplateDir) }
$stateDir = Join-Path (Join-Path (Join-Path $Root "System") "state") "hermes"
if (-not (Test-Path -LiteralPath $stateDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $stateDir) }
function Read-Text([string]$Path) { return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8) }
function Write-Text([string]$Path, [string]$Text) { [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false))) }
function Read-Selections([string]$Path) {
  $map = @{}
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $map }
  foreach ($l in [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)) {
    $t = $l.Trim()
    if (-not $t.StartsWith("|")) { continue }
    $c = @($t.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    if ($c.Count -ge 4 -and $c[0] -match '^\d+$') { $id = $c[3].Trim('`').ToLowerInvariant(); if ($id) { $map[$id] = [int]$c[0] } }
  }
  return $map
}
function Merge-File([string]$Name) {
  $tpl = Join-Path $TemplateDir $Name
  if (-not (Test-Path -LiteralPath $tpl -PathType Leaf)) { throw ("missing model template: " + $tpl) }
  $dst = Join-Path $stateDir $Name
  $sel = Read-Selections $dst
  $lines = [System.IO.File]::ReadAllLines($tpl, [System.Text.Encoding]::UTF8)
  $out = @(); $updated = 0
  foreach ($l in $lines) {
    $t = $l.Trim()
    if ($t.StartsWith("|")) {
      $c = @($t.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
      if ($c.Count -ge 4 -and $c[0] -match '^(\d+|-)$') {
        $id = $c[3].Trim('`').ToLowerInvariant()
        $v = if ($sel.ContainsKey($id) -and [int]$sel[$id] -gt 0) { [string][int]$sel[$id] } else { "-" }
        $p2 = $l.IndexOf('|', $l.IndexOf('|') + 1)
        if ($p2 -gt 0) { $l = "| " + $v + " " + $l.Substring($p2) }
        if ($v -ne "-") { $updated++ }
      }
    }
    $out += $l
  }
  if (-not $DryRun) { Write-Text $dst (($out -join "`n") + "`n") }
  return $updated
}
$op = Merge-File "opencode_llms.md"
$hb = Merge-File "hermes_fallback.md"
# NVIDIA NIM list: seed from template or merge template models while preserving user selections.
$nvTpl = Join-Path $TemplateDir "nvidia_llms.json"
if (Test-Path -LiteralPath $nvTpl -PathType Leaf) {
  $nvDst = Join-Path $stateDir "nvidia_llms.json"
  $selMap = @{}
  if (Test-Path -LiteralPath $nvDst -PathType Leaf) {
    try { $old = Read-Text $nvDst | ConvertFrom-Json; foreach ($m in @($old.models)) { $selMap[([string]$m.id).ToLowerInvariant()] = [int]$m.sel } } catch { }
  }
  $tplObj = Read-Text $nvTpl | ConvertFrom-Json
  foreach ($m in @($tplObj.models)) { $k = ([string]$m.id).ToLowerInvariant(); if ($selMap.ContainsKey($k)) { $m.sel = [int]$selMap[$k] } }
  if (-not $DryRun) { Write-Text $nvDst (ConvertTo-Json -InputObject $tplObj -Depth 8) }
}
$hol = Join-Path $TemplateDir "feriados_cn.txt"
if (Test-Path -LiteralPath $hol -PathType Leaf) { if (-not $DryRun) { Copy-Item -LiteralPath $hol -Destination (Join-Path $stateDir "feriados_cn.txt") -Force } }
Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; opencodeSelected = $op; hermesSelected = $hb; stateDir = $stateDir; dryRun = [bool]$DryRun }) -Compress)
