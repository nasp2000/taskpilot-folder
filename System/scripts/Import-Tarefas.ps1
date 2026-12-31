# Native TaskPilot importer for Tarefas files (no Tarefas/Python/hermes runtime).
# Reads <TarefasDir>/entrada.md (+ optional estado.md sessions, modelos/opencode_llms.md)
# and writes native TaskPilot tasks/agents via the standard board transaction/snapshot.
# Usage:
#   pwsh -NoProfile -File System/scripts/Import-Tarefas.ps1 -TarefasDir /path/to/Tarefas -Root <root> [-DryRun] [-IncludeClosed] [-Force]
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Import-Tarefas.ps1 -TarefasDir <dir> -Root <root>
param(
  [Parameter(Mandatory = $true)][string]$TarefasDir,
  [string]$Root = "",
  [string]$Folder = "Imported",
  [string]$Agent = "opencode",
  [switch]$IncludeClosed,
  [switch]$DryRun,
  [switch]$Force,
  [switch]$NoModels
)
$ErrorActionPreference = "Stop"
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) } else { $Root = [System.IO.Path]::GetFullPath($Root) }
$TarefasDir = [System.IO.Path]::GetFullPath($TarefasDir)
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")

function ConvertTo-AsciiLower([string]$Text) {
  if ($null -eq $Text) { return "" }
  $d = $Text.Normalize([System.Text.NormalizationForm]::FormD)
  $sb = New-Object System.Text.StringBuilder
  foreach ($ch in $d.ToCharArray()) {
    if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
  }
  return $sb.ToString().ToLowerInvariant()
}
function Clean-Cell([string]$Text) { return ($Text.Trim().Trim('`')).Trim() }

function Read-TarefasModels([string]$Dir) {
  $modelsPath = Join-Path (Join-Path $Dir "modelos") "opencode_llms.md"
  $result = [pscustomobject]@{ Recommended = @(); Map = @{}; Found = $false }
  if (-not (Test-Path -LiteralPath $modelsPath -PathType Leaf)) { return $result }
  $result.Found = $true
  $lines = [System.IO.File]::ReadAllLines($modelsPath, [System.Text.Encoding]::UTF8)
  $kind = ""
  $selected = New-Object System.Collections.ArrayList
  foreach ($line in $lines) {
    $trim = $line.Trim()
    if ($trim -match '^##\s+(.*)$') {
      $h = ConvertTo-AsciiLower $Matches[1]
      if ($h -match '^free\b') { $kind = "Free" } elseif ($h -match '^go\b') { $kind = "Go" } else { $kind = "" }
      continue
    }
    if (-not $kind -or -not $trim.StartsWith("|")) { continue }
    $cells = @($trim.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    if ($cells.Count -lt 4) { continue }
    $sel = $cells[0].Trim()
    if ($sel -notmatch '^\d+$') { continue }
    $id = Clean-Cell $cells[3]
    if (-not $id -or $id -match '\s') { continue }
    $source = ""
    if ($kind -eq "Free" -and $cells.Count -gt 4) { $source = ConvertTo-AsciiLower $cells[4] }
    $prefix = if ($kind -eq "Go") { "opencode-go/" } elseif ($source -eq "google") { "google/" } else { "opencode/" }
    $full = if ($id.Contains("/")) { $id } else { $prefix + $id }
    $result.Map[$id.ToLowerInvariant()] = $full
    if ([int]$sel -gt 0) { [void]$selected.Add([pscustomobject]@{ Kind = $kind; Sel = [int]$sel; Model = $full; Id = $id }) }
  }
  $rec = @()
  $ordered = @($selected | Sort-Object @{ Expression = { if ($_.Kind -eq "Free") { 0 } else { 1 } } }, Sel)
  foreach ($m in $ordered) { if ($rec -notcontains $m.Model) { $rec += $m.Model } }
  $result.Recommended = @($rec)
  return $result
}
function Resolve-ModelId([string]$Value, [hashtable]$Map) {
  $v = Clean-Cell $Value
  if (-not $v) { return "" }
  if ($v.Contains("/")) { return $v }
  $k = $v.ToLowerInvariant()
  if ($Map.ContainsKey($k)) { return [string]$Map[$k] }
  return $v
}
function Read-TarefasSessions([string]$Dir) {
  $map = @{}
  $p = Join-Path $Dir "estado.md"
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $map }
  $text = [System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)
  foreach ($m in [regex]::Matches($text, '(?im)\bT(\d+)\b[^\r\n]{0,160}?\b(ses_[A-Za-z0-9_-]+)')) {
    $k = [string]$m.Groups[1].Value
    if (-not $map.ContainsKey($k)) { $map[$k] = [string]$m.Groups[2].Value }
  }
  return $map
}
function Get-MetaValue([hashtable]$Meta, [string]$Pattern) {
  foreach ($k in @($Meta.Keys)) { if ($k -match $Pattern) { return [string]$Meta[$k] } }
  return ""
}
function Map-TarefasState([string]$Raw) {
  $r = " " + (ConvertTo-AsciiLower $Raw) + " "
  if ($r -match 'reabrir|reopen') { return "REOPEN" }
  if ($r -match 'cancelad|cancelled|canceled') { return "CANCELLED" }
  if ($r -match 'feito|\bdone\b|closed_no_change|\bclosed\b') { return "DONE" }
  if ($r -match 'bloquead|blocked') { return "BLOCKED" }
  if ($r -match 'em_andamento|in_progress|iniciado|\bready\b') { return "REOPEN" }
  return "NEW"
}
function Parse-TarefasTasks([string]$Dir, [hashtable]$ModelMap, [hashtable]$SessionMap, [string]$DefaultFolder, [string]$DefaultAgent) {
  $entrada = Join-Path $Dir "entrada.md"
  if (-not (Test-Path -LiteralPath $entrada -PathType Leaf)) { throw ("entrada.md not found in " + $Dir) }
  $text = [System.IO.File]::ReadAllText($entrada, [System.Text.Encoding]::UTF8)
  $items = New-Object System.Collections.ArrayList
  $rx = '(?ms)^###\s+(T(\d+))\s*(?:\u2014|\u2013|-|:)?\s*(.*?)\r?\n(.*?)(?=^###\s+T\d+\b|\z)'
  foreach ($m in [regex]::Matches($text, $rx)) {
    $srcId = [string]$m.Groups[1].Value
    $num = [int]$m.Groups[2].Value
    $head = [string]$m.Groups[3].Value
    $bodyRaw = [string]$m.Groups[4].Value
    $tags = @()
    foreach ($tm in [regex]::Matches($head, '\[([A-Z_]+)\]')) { $tags += [string]$tm.Groups[1].Value }
    $title = [regex]::Replace($head, '\[[A-Z_]+\]', '')
    $title = [regex]::Replace($title, '\s+', ' ').Trim()
    $title = $title.Trim([char[]]@('-', ':', ' '))
    if (-not $title) { $title = "Tarefas $srcId" }
    $meta = @{}
    $bodyLines = New-Object System.Collections.ArrayList
    foreach ($line in ($bodyRaw -split '\r?\n')) {
      if ($line -match '^\s*\*\*([^*]+?):\*\*\s*(.*)$') {
        $key = ConvertTo-AsciiLower $Matches[1].Trim()
        $val = $Matches[2].Trim()
        if ($key -match '^(sessao|etiqueta|politica|prioridade|estado|modelo free|modelo pago|modelo go|modelo|ultimo avanco|falta)') { $meta[$key] = $val; continue }
      }
      [void]$bodyLines.Add($line)
    }
    $request = ($bodyLines -join "`n").Trim()
    if (-not $request) { $request = $title }
    $rawState = (@($tags -join " ") + " " + (Get-MetaValue $meta '^(estado)$')).Trim()
    $state = Map-TarefasState $rawState
    $priorityRaw = ConvertTo-AsciiLower (Get-MetaValue $meta '^prioridade$')
    if ($priorityRaw -match 'alta|high') { $priority = "High" } elseif ($priorityRaw -match 'baixa|low') { $priority = "Low" } else { $priority = "Normal" }
    $session = Clean-Cell (Get-MetaValue $meta '^sessao$')
    if (-not $session -and $SessionMap.ContainsKey([string]$num)) { $session = [string]$SessionMap[[string]$num] }
    $modelFree = Get-MetaValue $meta '^modelo free$'
    $modelGo = Get-MetaValue $meta '^(modelo pago|modelo go)$'
    $modelAny = Get-MetaValue $meta '^modelo$'
    $modelUnlimited = Clean-Cell (Get-MetaValue $meta '^modelo ilimitado$')
    $modelRaw = if ($policyNorm -eq "normal") { if ($modelUnlimited) { $modelUnlimited } elseif ($modelFree) { $modelFree } elseif ($modelGo) { $modelGo } else { $modelAny } } else { $modelAny }
    $model = Resolve-ModelId $modelRaw $ModelMap
    $last = (Get-MetaValue $meta '^ultimo avanco$').Trim()
    $missingRaw = (Get-MetaValue $meta '^falta').Trim()
    $tag = (Get-MetaValue $meta '^etiqueta$').Trim()
    $policy = (Get-MetaValue $meta '^politica$').Trim()
    $policyNorm = "normal"
    $pl = $policy.ToLowerInvariant()
    if ($pl -match 'free.*ilimit|unlimited') { $policyNorm = "free_unlimited" }
    elseif ($pl -match 'free.*di|free_only|diario') { $policyNorm = "free_daily" }
    elseif ($pl -match '^pago$|^paid$|^go$') { $policyNorm = "paid" }
    $folder = ConvertTo-TaskPilotCleanFolder $DefaultFolder
    $notesParts = @("Imported from Tarefas $srcId")
    if ($rawState) { $notesParts += ("Tarefas state=" + $rawState) }
    if ($tag) { $notesParts += ("Etiqueta=" + $tag) }
    if ($policy) { $notesParts += ("Politica=" + $policy) }
    if ($modelGo -and $modelFree) { $notesParts += ("Modelo Go=" + (Clean-Cell $modelGo)) }
    if ($missingRaw -and $state -ne "BLOCKED") { $notesParts += ("Falta=" + $missingRaw) }
    $notes = ($notesParts -join "; ")
    $item = [pscustomobject]@{
      SourceId = $srcId; Number = $num; Title = $title; State = $state; Priority = $priority
      Agent = $DefaultAgent; Model = $model; Session = $session; Folder = $folder
      Request = $request; Notes = $notes; LastProgress = $last; Missing = $(if ($state -eq "BLOCKED") { $(if ($missingRaw) { $missingRaw } else { $last }) } else { "" })
      RawState = $rawState; Tag = $tag; Policy = $policy
      ModelPolicy = $policyNorm; ModelFree = (Resolve-ModelId (Clean-Cell $modelFree) $ModelMap); ModelGo = (Resolve-ModelId (Clean-Cell $modelGo) $ModelMap); ModelUnlimited = (Resolve-ModelId $modelUnlimited $ModelMap)
    }
    [void]$items.Add($item)
  }
  return $items.ToArray()
}
function Get-MaxTaskNumber($Data) {
  $max = 0
  foreach ($t in @(Get-TaskPilotTasks $Data)) { $id = [string](Get-TaskPilotProp $t 'id' ''); if ($id -match '^T(\d+)$') { $n = [int]$Matches[1]; if ($n -gt $max) { $max = $n } } }
  return $max
}
$script:ImportMutator = {
  param($data, $ctx)
  $imported = New-Object System.Collections.ArrayList
  $skipped = New-Object System.Collections.ArrayList
  $updated = New-Object System.Collections.ArrayList
  $now = Get-TaskPilotNowText
  foreach ($spec in @($ctx.specs)) {
    $marker = "Imported from Tarefas " + $spec.SourceId
    $existing = $null
    foreach ($t in @(Get-TaskPilotTasks $data)) {
      if ([string](Get-TaskPilotProp $t 'notes' '') -like ("*" + $marker + "*")) { $existing = $t; break }
    }
    if ($null -ne $existing) {
      if ($ctx.force) {
        Set-TaskPilotProp $existing 'title' $spec.Title
        Set-TaskPilotProp $existing 'request' $spec.Request
        Set-TaskPilotProp $existing 'criteria' ''
        Set-TaskPilotProp $existing 'folder' $spec.Folder
        Set-TaskPilotProp $existing 'priority' $spec.Priority
        Set-TaskPilotProp $existing 'state' $spec.State
        Set-TaskPilotProp $existing 'agent' $spec.Agent
        Set-TaskPilotProp $existing 'model' $spec.Model
        Set-TaskPilotProp $existing 'session' $spec.Session
        Set-TaskPilotProp $existing 'modelPolicy' $spec.ModelPolicy
        Set-TaskPilotProp $existing 'modelFree' $spec.ModelFree
        Set-TaskPilotProp $existing 'modelGo' $spec.ModelGo
        Set-TaskPilotProp $existing 'modelUnlimited' $spec.ModelUnlimited
        Set-TaskPilotProp $existing 'notes' $spec.Notes
        Set-TaskPilotProp $existing 'lastProgress' $spec.LastProgress
        Set-TaskPilotProp $existing 'missing' $spec.Missing
        Set-TaskPilotProp $existing 'updatedAt' $now
        if ($spec.State -eq 'NEW') { Set-TaskPilotProp $existing 'attempts' 0; Set-TaskPilotProp $existing 'failures' 0; Set-TaskPilotProp $existing 'claimedAt' ''; Set-TaskPilotProp $existing 'checkpoint' ''; Set-TaskPilotProp $existing 'checkpointReady' $false }
        [void]$updated.Add([string]$existing.id)
      } else { [void]$skipped.Add($spec.SourceId) }
      continue
    }
    $props = @{ title = $spec.Title; folder = $spec.Folder; request = $spec.Request; agent = $spec.Agent; model = $spec.Model; session = $spec.Session; priority = $spec.Priority; modelPolicy = $spec.ModelPolicy; modelFree = $spec.ModelFree; modelGo = $spec.ModelGo; modelUnlimited = $spec.ModelUnlimited }
    $task = New-TaskPilotTask $data $props $ctx.root
    $wanted = "T" + $spec.Number
    if ($spec.Number -gt 0 -and $null -eq (Find-TaskPilotTask $data $wanted)) { Set-TaskPilotProp $task 'id' $wanted }
    Set-TaskPilotProp $task 'state' $spec.State
    Set-TaskPilotProp $task 'notes' $spec.Notes
    Set-TaskPilotProp $task 'lastProgress' $spec.LastProgress
    Set-TaskPilotProp $task 'missing' $spec.Missing
    Set-TaskPilotProp $task 'updatedAt' $now
    Set-TaskPilotProp $task 'createdAt' $now
    [void]$imported.Add([string]$task.id)
  }
  if ($imported.Count -gt 0 -or $updated.Count -gt 0) {
    $max = Get-MaxTaskNumber $data
    Set-TaskPilotProp $data 'nextId' ($max + 1)
  }
  return [pscustomobject]@{ Imported = @($imported.ToArray()); Updated = @($updated.ToArray()); Skipped = @($skipped.ToArray()) }
}

if (-not (Test-Path -LiteralPath $TarefasDir -PathType Container)) { throw ("Tarefas directory not found: " + $TarefasDir) }
$modelInfo = Read-TarefasModels $TarefasDir
$sessionMap = Read-TarefasSessions $TarefasDir
$all = @(Parse-TarefasTasks $TarefasDir $modelInfo.Map $sessionMap $Folder $Agent)
$open = @($all | Where-Object { $_.State -ne "DONE" -and $_.State -ne "CANCELLED" })
$closed = @($all | Where-Object { $_.State -eq "DONE" -or $_.State -eq "CANCELLED" })
$specs = if ($IncludeClosed) { $all } else { $open }
$closedSkipped = if ($IncludeClosed) { 0 } else { $closed.Count }

if ($DryRun) {
  $board = Read-TaskPilotBoard $Root
  $planned = @()
  foreach ($s in $specs) {
    $marker = "Imported from Tarefas " + $s.SourceId
    $exists = $false
    foreach ($t in @(Get-TaskPilotTasks $board.Data)) { if ([string](Get-TaskPilotProp $t 'notes' '') -like ("*" + $marker + "*")) { $exists = $true; break } }
    if ($exists -and -not $Force) { continue }
    $planned += $s.SourceId
  }
  Write-Output ("TaskPilot import DRY-RUN from Tarefas: " + $TarefasDir)
  Write-Output ("  would import: " + $planned.Count + " task(s): " + ($planned -join ", "))
  Write-Output ("  skipped closed: " + $closedSkipped)
  Write-Output ("  recommended models parsed: " + @($modelInfo.Recommended).Count)
  exit 0
}

$tx = Invoke-TaskPilotBoardTransaction -Root $Root -Mutator $script:ImportMutator -Context @{ specs = $specs; force = [bool]$Force; root = $Root }
$res = $tx.Result
if ($res.Imported.Count -gt 0) { [void](Sync-TaskPilotHandovers -Root $Root) }

$modelsUpdated = 0
if (-not $NoModels -and @($modelInfo.Recommended).Count -gt 0) {
  $agentsPath = Join-Path (Join-Path $Root "System") "agents.json"
  if (Test-Path -LiteralPath $agentsPath -PathType Leaf) {
    $agentsObj = Read-TaskPilotUtf8 $agentsPath | ConvertFrom-Json
    $changed = $false
    foreach ($a in @($agentsObj.agents)) {
      if ([string](Get-TaskPilotProp $a 'id' '') -ieq $Agent) {
        $oldList = @(Get-TaskPilotProp $a 'recommendedModels' @())
        if (($oldList -join "|") -ne (@($modelInfo.Recommended) -join "|")) { Set-TaskPilotProp $a 'recommendedModels' @($modelInfo.Recommended); $changed = $true }
      }
    }
    if ($changed) {
      Write-TaskPilotUtf8 $agentsPath (ConvertTo-Json -InputObject $agentsObj -Depth 12)
      $sync = Join-Path $PSScriptRoot "sync_templates.ps1"
      if (Test-Path -LiteralPath $sync -PathType Leaf) {
        $ps = Get-TaskPilotPowerShellCommand
        $a = @("-NoProfile")
        if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $a += @("-ExecutionPolicy", "Bypass") }
        $a += @("-File", $sync)
        [void](Invoke-TaskPilotProcess -FilePath $ps -Arguments $a -WorkingDirectory $Root -TimeoutSeconds 30)
      }
      $modelsUpdated = @($modelInfo.Recommended).Count
    }
  }
}
$importedCount = @($res.Imported).Count + @($res.Updated).Count
Write-Output ("TaskPilot import from Tarefas: " + $TarefasDir)
Write-Output ("  imported: " + $importedCount + " task(s) " + (@($res.Imported) + @($res.Updated) -join ", "))
Write-Output ("  skipped duplicates: " + @($res.Skipped).Count + " (" + (@($res.Skipped) -join ", ") + ")")
Write-Output ("  skipped closed: " + $closedSkipped)
Write-Output ("  recommended models updated: " + $modelsUpdated)
if ($tx.Snapshot) { Write-Output ("  snapshot: " + $tx.Snapshot) }
