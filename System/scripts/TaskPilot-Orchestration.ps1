# TaskPilot internal orchestration library/CLI (native PowerShell, Windows + Linux, English).
# Agents use the TaskPilot MCP server; this file is the internal implementation used by MCP and setup commands.
# Usage: pwsh -NoProfile -File System/scripts/TaskPilot-Orchestration.ps1 -Root <root> -Command <cmd> [options]
param(
  [string]$Root = "",
  [Parameter(Mandatory = $true)][string]$Command,
  [string]$TaskId = "",
  [string]$LogPath = "",
  [string]$Provider = "",
  [string]$Model = "",
  [string]$Verdict = "",
  [string]$Scope = "ALL",
  [int]$RetryMin = 0,
  [string]$Reason = "",
  [string]$Value = "",
  [string]$Event = "",
  [string]$Message = "",
  [string]$Brief = "",
  [string]$PreviousBrief = "",
  [string]$GateAction = "status",
  [string]$Lane = "build",
  [string]$Id = "",
  [int]$ProcessId = 0,
  [int]$LimitMinutes = 90,
  [string]$Board = "-",
  [string]$HermesHome = "",
  [string]$JobId = "",
  [string]$Schedule = "",
  [string]$SourceDir = "",
  [switch]$Enable,
  [switch]$Disable,
  [switch]$ReplaceLegacy,
  [switch]$DryRun
)
$ErrorActionPreference = "Stop"
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) } else { $Root = [System.IO.Path]::GetFullPath($Root) }
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")
. (Join-Path $PSScriptRoot "TaskPilot-Models.ps1")

function Get-HermesHomePath {
  if ($HermesHome) { return [System.IO.Path]::GetFullPath($HermesHome) }
  if ($env:HERMES_HOME) { return [System.IO.Path]::GetFullPath($env:HERMES_HOME) }
  $h = if ($env:USERPROFILE) { $env:USERPROFILE } elseif ($env:HOME) { $env:HOME } else { $HOME }
  return (Join-Path $h ".hermes")
}
function Get-HermesPromptText {
  $p = Join-Path $Root "System/automations/HERMES_PROMPT.md"
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw ("missing " + $p) }
  return (Read-TaskPilotUtf8 $p)
}
function Get-HermesCronExpr([int]$Every) {
  if ($Every -lt 15) { $Every = 20 }
  if ($Every -ge 60) { return "0 * * * *" }
  if ((60 % $Every) -eq 0) {
    $mins = @()
    for ($m = 1; $m -lt 60; $m += $Every) { $mins += [string]$m }
    return (($mins -join ",") + " * * * *")
  }
  return ("*/" + [string]$Every + " * * * *")
}
function Get-HermesJobRecord([string]$JobsPath, [string]$WantedId, [string]$WantedName) {
  if (-not (Test-Path -LiteralPath $JobsPath -PathType Leaf)) { throw ("Hermes jobs file not found: " + $JobsPath) }
  $obj = Read-TaskPilotUtf8 $JobsPath | ConvertFrom-Json
  $jobs = @($obj.jobs)
  $found = $null
  foreach ($j in $jobs) {
    if ($WantedId -and [string]$j.id -eq $WantedId) { $found = $j; break }
    if (-not $WantedId -and $WantedName -and [string]$j.name -eq $WantedName) { $found = $j; break }
  }
  if ($null -eq $found -and -not $WantedId) {
    foreach ($j in $jobs) { if ([string]$j.name -eq "taskpilot-tick") { $found = $j; break } }
  }
  return [pscustomobject]@{ Doc = $obj; Jobs = $jobs; Job = $found }
}
function Get-GateDir { return (Get-TaskPilotHermesStateDir $Root) }
function Get-GateFile([string]$Ln) { return (Join-Path (Get-GateDir) ("heavy-" + $Ln + ".lock")) }
function Test-PidAlive([int]$ProcId) {
  if ($ProcId -le 0) { return $false }
  try { $p = Get-Process -Id $ProcId -ErrorAction Stop; return (-not $p.HasExited) } catch { return $false }
}
function Get-GateLane([string]$Ln, [int]$NowE) {
  $f = Get-GateFile $Ln
  $res = [pscustomobject]@{ Lane = $Ln; Busy = $false; Expired = $false; Id = ""; Pid = 0; Epoch = 0; Limit = 90; Board = "-"; Text = "FREE" }
  if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { return $res }
  $a = @((Read-TaskPilotUtf8 $f).Trim() -split '\s+')
  if ($a.Count -lt 4) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; return $res }
  $id = [string]$a[0]; $procId = 0; $epoch = 0; $lim = 90; [void][int]::TryParse([string]$a[1], [ref]$procId); [void][int64]::TryParse([string]$a[2], [ref]$epoch); [void][int]::TryParse([string]$a[3], [ref]$lim)
  $board = if ($a.Count -ge 5) { [string]$a[4] } else { "-" }
  if (-not (Test-PidAlive $procId)) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue; return $res }
  $ageMin = [int](($NowE - $epoch) / 60)
  $res.Busy = $true; $res.Id = $id; $res.Pid = $procId; $res.Epoch = $epoch; $res.Limit = $lim; $res.Board = $board
  $res.Expired = ($ageMin -gt $lim)
  $extra = ""
  if ($board -ne "-") { $extra = " board=" + $board }
  $res.Text = (($(if ($res.Expired) { "EXPIRED " } else { "BUSY " })) + $id + " pid=" + [string]$procId + " age=" + [string]$ageMin + "min limit=" + [string]$lim + "min" + $extra)
  return $res
}
function Show-GateStatus([string]$Ln) {
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  $lanes = if ($Ln) { @($Ln) } else { @("build","pipe") }
  foreach ($l in $lanes) {
    $g = Get-GateLane $l $nowE
    Write-Output (($l.ToUpperInvariant()) + ": " + $g.Text)
  }
}
function Get-HermesConfig {
  $p = Join-Path (Join-Path $Root "System") "hermes.json"
  if (Test-Path -LiteralPath $p -PathType Leaf) { try { return (Read-TaskPilotUtf8 $p | ConvertFrom-Json) } catch { } }
  return $null
}

try {
  switch ($Command.Trim().ToLowerInvariant()) {
    "prompt" { Write-Output (Get-HermesPromptText); exit 0 }
    "status" {
      $hh = Get-HermesHomePath
      $jp = Join-Path (Join-Path $hh "cron") "jobs.json"
      $found = $null; $foundId = ""; $foundEnabled = $false; $foundWorkdir = ""
      if (Test-Path -LiteralPath $jp -PathType Leaf) {
        $rec = Get-HermesJobRecord $jp "" ""
        if ($null -ne $rec.Job) { $foundId = [string]$rec.Job.id; $foundEnabled = [bool]$rec.Job.enabled; $foundWorkdir = [string]$rec.Job.workdir; $found = $true }
      }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; hermesHome = $hh; jobsFile = $jp; jobFound = $found; jobId = $foundId; enabled = $foundEnabled; workdir = $foundWorkdir; root = $Root; modelList = (Get-TaskPilotModelTable $Root).Found; quota = (Get-TaskPilotQuotaState $Root (Get-TaskPilotLisbonNow)) }) -Depth 6)
      exit 0
    }
    "install-job" {
      $hh = Get-HermesHomePath
      $jp = Join-Path (Join-Path $hh "cron") "jobs.json"
      if (-not (Test-Path -LiteralPath $jp -PathType Leaf)) {
        $dir = Split-Path -Parent $jp
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
        [System.IO.File]::WriteAllText($jp, ('{"jobs":[],"updated_at":""}'), (New-Object System.Text.UTF8Encoding($false)))
      }
      $rec = Get-HermesJobRecord $jp $JobId ""
      if ($null -eq $rec.Job -and $ReplaceLegacy) {
        foreach ($j in @($rec.Jobs)) { if ([string]$j.name -eq "tarefas-tick") { $rec.Job = $j; break } }
      }
      $prompt = Get-HermesPromptText
      $every = 20
      try { $every = [int](Get-TaskPilotProp (Read-TaskPilotBoard $Root).Data.settings 'everyMinutes' 20) } catch { $every = 20 }
      if ($every -lt 15 -or $every -gt 1440) { $every = 20 }
      $expr = if ($Schedule) { $Schedule } else { Get-HermesCronExpr $every }
      $job = $rec.Job
      if ($null -eq $job) {
        $id = [guid]::NewGuid().ToString("N").Substring(0, 12)
        $legacySkills = @()
        foreach ($j in @($rec.Jobs)) { if ([string]$j.name -eq "tarefas-tick" -and @($j.skills).Count -gt 0) { $legacySkills = @($j.skills); break } }
        $job = [pscustomobject]@{ id = $id; name = "taskpilot-tick"; skills = @($legacySkills); skill = $null; model = $null; provider = $null; base_url = $null; script = $null; no_agent = $false; monitor_script = $null; monitor_url = $null; monitor_state = $null; context_from = $null; schedule = [pscustomobject]@{ kind = "cron"; expr = $expr; display = $expr }; schedule_display = $expr; repeat = [pscustomobject]@{ times = $null; completed = 0 }; enabled = $false; state = "paused"; deliver = $null; origin = $null; enabled_toolsets = @("terminal","files","web","browser"); workdir = $Root; created_at = (Get-Date).ToString("o", $Inv) }
        $rec.Jobs = @($rec.Jobs) + @($job)
      } else {
        $job.name = "taskpilot-tick"
        $job.workdir = $Root
        $job.schedule = [pscustomobject]@{ kind = "cron"; expr = $expr; display = $expr }
        $job.schedule_display = $expr
      }
      $job | Add-Member -NotePropertyName prompt -NotePropertyValue $prompt -Force
      if ($Enable -and -not $Disable) { $job.enabled = $true; $job | Add-Member -NotePropertyName state -NotePropertyValue "scheduled" -Force }
      if ($Disable) { $job.enabled = $false; $job | Add-Member -NotePropertyName state -NotePropertyValue "paused" -Force }
      $doc = $rec.Doc
      $doc.jobs = @($rec.Jobs)
      $doc.updated_at = (Get-Date).ToString("o", $Inv)
      $json = ConvertTo-Json -InputObject $doc -Depth 20
      if ($DryRun) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; dryRun = $true; jobsFile = $jp; jobId = $job.id; schedule = $expr }) -Compress); exit 0 }
      $bak = $jp + ".bak-taskpilot-" + (Get-Date).ToString("yyyyMMdd-HHmmss", $Inv)
      [System.IO.File]::Copy($jp, $bak, $true)
      $tmp = $jp + ".tmp"
      [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
      Move-Item -LiteralPath $tmp -Destination $jp -Force
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; jobsFile = $jp; jobId = $job.id; enabled = $job.enabled; schedule = $expr; backup = $bak }) -Compress)
      exit 0
    }
    "import-models" {
      if (-not $SourceDir) { throw "-SourceDir <Tarefas folder> is required" }
      $src = [System.IO.Path]::GetFullPath($SourceDir)
      $modelSrc = Join-Path (Join-Path $src "modelos") "opencode_llms.md"
      if (-not (Test-Path -LiteralPath $modelSrc -PathType Leaf)) { throw ("missing " + $modelSrc) }
      $dir = Get-TaskPilotHermesStateDir $Root
      foreach ($mn in @("opencode_llms.md","hermes_fallback.md","free_llm.md")) {
        $mf = Join-Path (Join-Path $src "modelos") $mn
        if (Test-Path -LiteralPath $mf -PathType Leaf) { Copy-Item -LiteralPath $mf -Destination (Join-Path $dir $mn) -Force }
      }
      $holSrc = Join-Path $src "feriados_cn.txt"
      if (Test-Path -LiteralPath $holSrc -PathType Leaf) { Copy-Item -LiteralPath $holSrc -Destination (Join-Path $dir "feriados_cn.txt") -Force }
      $table = Get-TaskPilotModelTable $Root
      $rec = @(); foreach ($m in @($table.Free)) { $rec += [string]$m.Model }; foreach ($m in @($table.Go)) { $rec += [string]$m.Model }
      $agentsPath = Join-Path $Root "System/agents.json"
      if (Test-Path -LiteralPath $agentsPath -PathType Leaf) {
        $ao = Read-TaskPilotUtf8 $agentsPath | ConvertFrom-Json
        foreach ($a in @($ao.agents)) { if ([string]$a.id -ieq "opencode") { $a | Add-Member -NotePropertyName recommendedModels -NotePropertyValue @($rec) -Force } }
        [System.IO.File]::WriteAllText($agentsPath, (ConvertTo-Json -InputObject $ao -Depth 12), (New-Object System.Text.UTF8Encoding($false)))
        $sync = Join-Path $PSScriptRoot "sync_templates.ps1"
        if (Test-Path -LiteralPath $sync -PathType Leaf) { & $sync *> $null }
      }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; free = @($table.Free).Count; go = @($table.Go).Count; unlimited = @($table.Unlimited).Count; recommended = @($rec).Count }) -Compress)
      exit 0
    }
    "runner-status" {
      $stDir = Join-Path (Join-Path $Root "System") "state"
      $rs = $null
      try { $rp = Join-Path $stDir "runner-state.json"; if (Test-Path -LiteralPath $rp -PathType Leaf) { $rs = Read-TaskPilotUtf8 $rp | ConvertFrom-Json } } catch { }
      $hdir = Get-TaskPilotHermesStateDir $Root
      $holds = @()
      try {
        $cp = Join-Path $hdir "cooldown"; $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
        if (Test-Path -LiteralPath $cp -PathType Leaf) {
          foreach ($l in [System.IO.File]::ReadAllLines($cp, [System.Text.Encoding]::UTF8)) {
            $a = $l.Trim() -split '\s+', 3; if ($a.Count -lt 2) { continue }; $u = 0
            if ([int64]::TryParse($a[1], [ref]$u) -and $u -gt $nowE) { $holds += [ordered]@{ scope = $a[0]; untilEpoch = $u; reason = $(if ($a.Count -ge 3) { $a[2] } else { "cooldown" }) } }
          }
        }
      } catch { }
      $paused = Test-Path -LiteralPath (Join-Path $stDir "runner-paused.txt") -PathType Leaf
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; paused = $paused; runner = $rs; quota = (Get-TaskPilotQuotaState $Root (Get-TaskPilotLisbonNow)); holds = $holds; modelList = (Get-TaskPilotModelTable $Root).Found }) -Depth 8)
      exit 0
    }
    "eligible" {
      $boardObj = Read-TaskPilotBoard $Root
      $prio = @{ High = 0; Normal = 1; Low = 2 }
      $list = @()
      foreach ($t in @(Get-TaskPilotTasks $boardObj.Data)) {
        $st = [string](Get-TaskPilotProp $t 'state' '')
        if (@('NEW','REOPEN') -notcontains $st) { continue }
        $p = [string](Get-TaskPilotProp $t 'priority' 'Normal'); $rank = if ($prio.ContainsKey($p)) { $prio[$p] } else { 1 }
        $list += [pscustomobject]@{ Rank = $rank; Id = [string](Get-TaskPilotProp $t 'id' ''); Task = $t }
      }
      $sorted = @($list | Sort-Object Rank, @{ Expression = { [int](([string]$_.Id -replace '[^0-9]','')) } })
      $out = @(); foreach ($x in $sorted) { $out += $x.Task }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; tasks = @($out) }) -Depth 10)
      exit 0
    }
    "qget" {
      if (-not $TaskId) { throw "qget requires -TaskId T<n>" }
      $boardObj = Read-TaskPilotBoard $Root
      $t = Find-TaskPilotTask $boardObj.Data $TaskId
      if ($null -eq $t) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; blocked = $true; reason = "task not found"; retryAfterEpoch = 0 }) -Compress); exit 4 }
      $st = [string](Get-TaskPilotProp $t 'state' '')
      if (@('NEW','REOPEN') -notcontains $st) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; blocked = $true; reason = ("task state " + $st + " is not runnable"); retryAfterEpoch = 0 }) -Compress); exit 4 }
      $sel = Select-TaskPilotModel $Root $t
      $out = [ordered]@{ ok = $sel.Ok; blocked = $sel.Blocked; taskId = $TaskId; model = $sel.Model; reason = $sel.Reason; retryAfterEpoch = $sel.RetryAfterEpoch }
      Write-Output (ConvertTo-Json -InputObject $out -Compress)
      if ($sel.Ok) { exit 0 } else { exit 4 }
    }
    "qdetect" {
      if (-not $LogPath) { throw "qdetect requires -LogPath" }
      $prov = if ($Provider) { $Provider } else { "opencode" }
      $v = Get-TaskPilotLogVerdict $LogPath $prov
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; verdict = $v.Verdict; retryMin = $v.RetryMin; detail = $v.Detail }) -Compress)
      if ($v.Verdict -eq "FREE_LIMIT") { exit 2 } elseif ($v.Verdict -eq "PAID_LIMIT") { exit 3 } elseif ($v.Verdict -eq "AUTH_ERROR") { exit 5 } else { exit 0 }
    }
    "mark-limit" {
      if (-not $Verdict) { throw "mark-limit requires -Verdict FREE_LIMIT|PAID_LIMIT" }
      $prov = if ($Provider) { $Provider } else { "opencode" }
      $until = Update-TaskPilotQuotaAfterLimit $Root $Verdict $Model $TaskId $RetryMin
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; verdict = $Verdict; untilEpoch = $until; quota = (Get-TaskPilotQuotaState $Root (Get-TaskPilotLisbonNow)) }) -Compress)
      exit 0
    }
    "mode" {
      $p = Join-Path (Get-TaskPilotHermesStateDir $Root) "mode"
      if ($Value) {
        if (@("free_only","normal","") -notcontains $Value.ToLowerInvariant()) { throw "mode must be free_only or normal" }
        if ($DryRun) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; dryRun = $true; mode = $Value.ToLowerInvariant() }) -Compress); exit 0 }
        $v = if ($Value.ToLowerInvariant() -eq "free_only") { "free_only" } else { "normal" }
        [System.IO.File]::WriteAllText($p, $v, (New-Object System.Text.UTF8Encoding($false)))
      }
      $cur = if (Test-Path -LiteralPath $p -PathType Leaf) { (Read-TaskPilotUtf8 $p).Trim() } else { "normal" }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; mode = $cur }) -Compress)
      exit 0
    }
    "hold" {
      if (-not $Reason) { $Reason = "manual hold" }
      if ($RetryMin -le 0) { $RetryMin = 60 }
      $until = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) + ([int64]$RetryMin * 60)
      if (-not $DryRun) { Add-TaskPilotCooldown $Root $Scope $until $Reason }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; scope = $Scope; untilEpoch = $until; reason = $Reason }) -Compress)
      exit 0
    }
    "brief-similarity" {
      if (-not $Brief -or -not $PreviousBrief) { throw "brief-similarity requires -Brief and -PreviousBrief files" }
      $a = if (Test-Path -LiteralPath $Brief -PathType Leaf) { Read-TaskPilotUtf8 $Brief } else { "" }
      $b = if (Test-Path -LiteralPath $PreviousBrief -PathType Leaf) { Read-TaskPilotUtf8 $PreviousBrief } else { "" }
      $sim = Get-TaskPilotBriefSimilarity $a $b
      $blocked = ($sim -ge 0.99)
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = (-not $blocked); similarity = $sim; blocked = $blocked }) -Compress)
      if ($blocked) { exit 1 } else { exit 0 }
    }
    "launch" {
      if (-not $TaskId) { throw "launch requires -TaskId T<n>" }
      $boardObj = Read-TaskPilotBoard $Root
      $t = Find-TaskPilotTask $boardObj.Data $TaskId
      if ($null -eq $t) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = "task not found" }) -Compress); exit 4 }
      $st = [string](Get-TaskPilotProp $t 'state' '')
      if (@('NEW','REOPEN') -notcontains $st) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("task state " + $st + " is not runnable") }) -Compress); exit 4 }
      $sel = Select-TaskPilotModel $Root $t
      if (-not $sel.Ok) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("model policy blocked: " + $sel.Reason); model = $sel.Model }) -Compress); exit 4 }
      $runsDir = Join-Path (Get-TaskPilotHermesStateDir $Root) "runs"
      if (-not (Test-Path -LiteralPath $runsDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $runsDir) }
      $par = 1; try { $par = [int](Get-TaskPilotProp $boardObj.Data.settings 'parallelism' 1) } catch { $par = 1 }; if ($par -lt 1) { $par = 1 }; if ($par -gt 4) { $par = 4 }
      $cfg = Get-HermesConfig
      if ($null -ne $cfg -and $null -ne $cfg.PSObject.Properties['parallelism']) { try { $par = [Math]::Max(1, [Math]::Min(4, [int]$cfg.parallelism)) } catch { } }
      $activeTasks = @(); $seenActive = @{}; $unknownLive = 0
      foreach ($bt in @(Get-TaskPilotTasks $boardObj.Data)) {
        $bid = [string](Get-TaskPilotProp $bt 'id' '')
        if ($bid -ieq $TaskId) { continue }
        if (Test-TaskPilotActiveClaim $Root $bt) { $activeTasks += $bt; $seenActive[$bid.ToLowerInvariant()] = $true }
      }
      foreach ($f in @(Get-ChildItem -LiteralPath $runsDir -Filter "*.json" -File -ErrorAction SilentlyContinue)) {
        try {
          $r = Read-TaskPilotUtf8 $f.FullName | ConvertFrom-Json
          if (Test-PidAlive ([int]$r.pid)) {
            $rid = [string](Get-TaskPilotProp $r 'taskId' '')
            $rk = $rid.ToLowerInvariant()
            if ($rid -and -not $seenActive.ContainsKey($rk)) {
              $rt = Find-TaskPilotTask $boardObj.Data $rid
              if ($null -ne $rt -and $rid -ine $TaskId) { $activeTasks += $rt; $seenActive[$rk] = $true } else { $unknownLive++ }
            }
          }
        } catch { }
      }
      foreach ($bt in $activeTasks) {
        $bid = [string](Get-TaskPilotProp $bt 'id' '')
        if (-not (Test-TaskPilotParallelCompatible $bt $t)) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("PARALLEL conflict with " + $bid + " (same/overlapping folder or shared tools)") }) -Compress); exit 3 }
      }
      $boardActive = $activeTasks.Count
      if ($par -le 1) {
        if ($unknownLive -gt 0 -or $boardActive -ge 2) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("SLOT full: live=" + $unknownLive + " active=" + $boardActive + " target=" + $par) }) -Compress); exit 3 }
        if ($boardActive -eq 1 -and -not (Test-TaskPilotMixedPolicyPair $activeTasks[0] $t)) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("SLOT full: only one free + one paid task in different folders can run together (active=" + [string](Get-TaskPilotProp $activeTasks[0] 'id' '') + ")") }) -Compress); exit 3 }
      } elseif (($boardActive + $unknownLive) -ge $par) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $false; error = ("SLOT full: live=" + $unknownLive + " active=" + $boardActive + " target=" + $par) }) -Compress); exit 3 }
      if ($DryRun) { Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; dryRun = $true; taskId = $TaskId; model = $sel.Model }) -Compress); exit 0 }
      $ps = Get-TaskPilotPowerShellCommand
      $runner = Join-Path $PSScriptRoot "TaskPilot-Runner.ps1"
      $logDir = Join-Path (Join-Path $Root "System/logs") "hermes"; if (-not (Test-Path -LiteralPath $logDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $logDir) }
      $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss", $Inv)
      $outLog = Join-Path $logDir ($TaskId + "-" + $stamp + ".out.log")
      $errLog = Join-Path $logDir ($TaskId + "-" + $stamp + ".err.log")
      $argList = @("-NoProfile", "-File", $runner, "-Root", $Root, "-Once", "-Chain")
      $argLine = (@($argList | ForEach-Object { ConvertTo-TaskPilotArgString ([string]$_) }) -join " ")
      $spArgs = @{ FilePath = $ps; ArgumentList = $argLine; WorkingDirectory = $Root; RedirectStandardOutput = $outLog; RedirectStandardError = $errLog; PassThru = $true }
      if ($PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows) { $spArgs['WindowStyle'] = 'Hidden' }
      $proc = Start-Process @spArgs
      $rec = [ordered]@{ taskId = $TaskId; pid = $proc.Id; startedAt = (Get-Date).ToString("o", $Inv); model = $sel.Model; log = ($outLog.Substring($Root.Length).TrimStart([char[]]@('\','/')).Replace('\','/')); errLog = ($errLog.Substring($Root.Length).TrimStart([char[]]@('\','/')).Replace('\','/')) }
      [System.IO.File]::WriteAllText((Join-Path $runsDir ($TaskId + ".json")), (ConvertTo-Json -InputObject $rec -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; taskId = $TaskId; pid = $proc.Id; model = $sel.Model; log = $rec.log }) -Compress)
      exit 0
    }
    "gate" {
      $act = $GateAction.Trim().ToLowerInvariant()
      $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
      if ($act -eq "status") { Show-GateStatus $Lane; exit 0 }
      if ($act -eq "reap") {
        foreach ($l in @("build","pipe")) { $g = Get-GateLane $l $nowE; if ($g.Busy -and $g.Expired) { try { Stop-Process -Id $g.Pid -Force -ErrorAction SilentlyContinue } catch { }; Remove-Item -LiteralPath (Get-GateFile $l) -Force -ErrorAction SilentlyContinue; Write-Output ("REAPED " + $l + " " + $g.Id) } }
        Show-GateStatus ""; exit 0
      }
      if ($act -eq "who") {
        foreach ($l in @("build","pipe")) { $g = Get-GateLane $l $nowE; if ($g.Busy) { Write-Output ($l + " " + $g.Id + " " + $g.Pid + " " + $g.Epoch + " " + $g.Limit + " " + $g.Board) } }
        exit 0
      }
      if ($act -eq "acquire") {
        if (-not $Id) { $Id = if ($TaskId) { $TaskId } else { "manual" } }
        if ($ProcessId -le 0) { $ProcessId = $PID }
        foreach ($l in @("build","pipe")) {
          $g = Get-GateLane $l $nowE
          if ($g.Busy -and -not $g.Expired) { Write-Output ("BLOCKED lane=" + $l + " " + $g.Text); exit 3 }
          if ($g.Busy -and $g.Expired) { try { Stop-Process -Id $g.Pid -Force -ErrorAction SilentlyContinue } catch { }; Remove-Item -LiteralPath (Get-GateFile $l) -Force -ErrorAction SilentlyContinue }
        }
        $ln = if ($Lane -ieq "pipe") { "pipe" } else { "build" }
        if ($DryRun) { Write-Output ("WOULD_ACQUIRE " + $ln + " " + $Id + " pid=" + $ProcessId); exit 0 }
        $line = ($Id + " " + [string]$ProcessId + " " + [string]$nowE + " " + [string]$LimitMinutes + " " + $Board)
        [System.IO.File]::WriteAllText((Get-GateFile $ln), $line, (New-Object System.Text.UTF8Encoding($false)))
        Write-Output ("ACQUIRED " + $ln + " " + $Id + " pid=" + $ProcessId + " limit=" + $LimitMinutes + "min")
        exit 0
      }
      if ($act -eq "release") {
        if (-not $Id) { $Id = if ($TaskId) { $TaskId } else { "manual" } }
        $ln = if ($Lane -ieq "pipe") { "pipe" } else { "build" }
        $f = Get-GateFile $ln
        if (Test-Path -LiteralPath $f -PathType Leaf) {
          $g = Get-GateLane $ln $nowE
          if ($g.Busy -and $g.Id -eq $Id) { Remove-Item -LiteralPath $f -Force; Write-Output ("RELEASED " + $ln + " " + $Id); exit 0 }
          if (-not $g.Busy) { Write-Output ("FREE " + $ln); exit 0 }
          Write-Output ("BLOCKED " + $ln + " owned by " + $g.Id); exit 3
        }
        Write-Output ("FREE " + $ln); exit 0
      }
      throw ("unknown gate action: " + $act)
    }
    "notify" {
      $dir = Get-TaskPilotHermesStateDir $Root
      $p = Join-Path $dir "notifications.jsonl"
      $rec = [ordered]@{ at = (Get-Date).ToString("o", $Inv); event = $Event; taskId = $TaskId; message = $Message }
      if (-not $DryRun) {
        $line = (ConvertTo-Json -InputObject $rec -Compress) + "`n"
        [System.IO.File]::AppendAllText($p, $line, (New-Object System.Text.UTF8Encoding($false)))
      }
      Write-Output (ConvertTo-Json -InputObject ([ordered]@{ ok = $true; file = $p; event = $Event; taskId = $TaskId }) -Compress)
      exit 0
    }
    default { throw ("unknown command: " + $Command) }
  }
} catch {
  [Console]::Error.WriteLine("TaskPilot-Orchestration: ERROR: " + $_.Exception.Message)
  exit 1
}
