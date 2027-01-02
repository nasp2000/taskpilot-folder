# TaskPilot model policy engine (native PowerShell, Windows + Linux).
# Ports Tarefas qget/qdetect/peak/quota/cooldown/brief helpers used by Runner and Hermes/Joana.
function Get-TaskPilotHermesStateDir([string]$Root) {
  $d = Join-Path (Join-Path (Join-Path $Root "System") "state") "hermes"
  if (-not (Test-Path -LiteralPath $d -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $d) }
  return $d
}
function Get-TaskPilotLisbonNow {
  try { return [System.TimeZoneInfo]::ConvertTime([datetime]::UtcNow, [System.TimeZoneInfo]::FindSystemTimeZoneById("Europe/Lisbon")) }
  catch {
    try { return [System.TimeZoneInfo]::ConvertTime([datetime]::UtcNow, [System.TimeZoneInfo]::FindSystemTimeZoneById("GMT Standard Time")) }
    catch { return [datetime]::Now }
  }
}
function Get-TaskPilotModelTable([string]$Root) {
  $dir = Get-TaskPilotHermesStateDir $Root
  $path = Join-Path $dir "opencode_llms.md"
  $res = [pscustomobject]@{ Found = $false; Path = $path; Free = @(); Go = @(); Unlimited = @(); Provider = @{}; PrefixFree = @{}; PrefixGo = @{} }
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $res }
  $res.Found = $true
  $section = ""
  $free = New-Object System.Collections.ArrayList
  $go = New-Object System.Collections.ArrayList
  $unl = New-Object System.Collections.ArrayList
  $idx = 0
  foreach ($line in [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)) {
    $idx++
    $h = [regex]::Match($line.Trim(), '^##\s+(.*)$')
    if ($h.Success) {
      $ht = $h.Groups[1].Value.Trim().ToLowerInvariant()
      if ($ht -match '^free\b') { $section = "free" } elseif ($ht -match '^go\b') { $section = "go" } else { $section = "" }
      continue
    }
    if (-not $section -or -not $line.Trim().StartsWith("|")) { continue }
    $cells = @($line.Trim().Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    if ($cells.Count -lt 4) { continue }
    if ($cells[0] -notmatch '^\d+$') { continue }
    $sel = 0; [void][int]::TryParse($cells[0], [ref]$sel)
    if ($sel -le 0) { continue }
    $id = $cells[3].Trim('`')
    if (-not $id -or $id -match '\s') { continue }
    $prefix = if ($section -eq "go") { "opencode-go/" } elseif ($cells.Count -gt 4 -and $cells[4].Trim().ToLowerInvariant() -eq "google") { "google/" } else { "opencode/" }
    $full = $prefix + $id
    if ($section -eq "free") { $src = if ($cells.Count -gt 4) { $cells[4].Trim().ToLowerInvariant() } else { "" }; [void]$free.Add([pscustomobject]@{ Sel = $sel; Id = $id; Model = $full; Order = $idx; Source = $src }); $res.PrefixFree[$id.ToLowerInvariant()] = $full }
    else {
      [void]$go.Add([pscustomobject]@{ Sel = $sel; Id = $id; Model = $full; Order = $idx }); $res.PrefixGo[$id.ToLowerInvariant()] = $full
      if ($cells.Count -ge 7 -and $cells[4].Trim().ToLowerInvariant() -eq "unlimited" -and $cells[5].Trim().ToLowerInvariant() -eq "unlimited" -and $cells[6].Trim().ToLowerInvariant() -eq "unlimited") { [void]$unl.Add($full) }
    }
  }
  $res.Free = @($free | Sort-Object Sel, Order)
  $res.Go = @($go | Sort-Object Sel, Order)
  $res.Unlimited = @($unl.ToArray())
  return $res
}
function Resolve-TaskPilotModelId($Table, [string]$Value, [string]$Kind) {
  $v = ([string]$Value).Trim().Trim('`'); if (-not $v) { return "" }
  if ($v.Contains("/")) { return $v }
  $k = $v.ToLowerInvariant()
  if ($Kind -eq "free" -and $Table.PrefixFree.ContainsKey($k)) { return [string]$Table.PrefixFree[$k] }
  if ($Kind -ne "free" -and $Table.PrefixGo.ContainsKey($k)) { return [string]$Table.PrefixGo[$k] }
  if ($Table.PrefixFree.ContainsKey($k)) { return [string]$Table.PrefixFree[$k] }
  if ($Table.PrefixGo.ContainsKey($k)) { return [string]$Table.PrefixGo[$k] }
  return $v
}
function Test-TaskPilotPeakNow([string]$Root, [datetime]$Now) {
  $dir = Get-TaskPilotHermesStateDir $Root
  $holPath = Join-Path $dir "feriados_cn.txt"
  $tz = $null
  try { $tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("Europe/Lisbon") } catch { try { $tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("GMT Standard Time") } catch { $tz = $null } }
  $local = $Now
  if ($null -ne $tz) {
    try {
      if ($Now.Kind -eq [System.DateTimeKind]::Utc) { $local = [System.TimeZoneInfo]::ConvertTimeFromUtc($Now, $tz) }
      elseif ($Now.Kind -eq [System.DateTimeKind]::Local) { $local = [System.TimeZoneInfo]::ConvertTimeFromUtc($Now.ToUniversalTime(), $tz) }
    } catch { $local = $Now }
  }
  if ($local.DayOfWeek -eq [System.DayOfWeek]::Saturday -or $local.DayOfWeek -eq [System.DayOfWeek]::Sunday) { return $false }
  if (Test-Path -LiteralPath $holPath -PathType Leaf) {
    $day = $local.ToString("yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
    foreach ($l in [System.IO.File]::ReadAllLines($holPath, [System.Text.Encoding]::UTF8)) { if ((($l -split '#',2)[0]).Trim() -eq $day) { return $false } }
  }
  $h = $local.Hour + ($local.Minute / 60.0)
  $summer = $false
  if ($null -ne $tz) { try { $summer = ($tz.GetUtcOffset($local) -gt [TimeSpan]::Zero) } catch { $summer = $local.IsDaylightSavingTime() } } else { $summer = $local.IsDaylightSavingTime() }
  if ($summer) { return (($h -ge 2 -and $h -lt 5) -or ($h -ge 7 -and $h -lt 11)) }
  return (($h -ge 1 -and $h -lt 4) -or ($h -ge 6 -and $h -lt 10))
}
function Get-TaskPilotDeepSeekPeakHold([string]$Root, $Task, [datetime]$Now) {
  if (-not (Test-TaskPilotPeakNow $Root $Now)) { return '' }
  $explicit = ([string](Get-TaskPilotProp $Task 'model' '')).Trim()
  if ($explicit) {
    if ($explicit -match '(?i)deepseek') { return ("DeepSeek peak hours: task paused because model " + $explicit + " is priced at peak rates") }
    return ''
  }
  $table = Get-TaskPilotModelTable $Root
  $policy = ([string](Get-TaskPilotProp $Task 'modelPolicy' 'free_daily')).Trim().ToLowerInvariant()
  if ($policy -match '^pago$|^paid$|^go$') { $policy = 'paid' } else { $policy = 'free_daily' }
  $wantedRaw = if ($policy -eq 'paid') { ([string](Get-TaskPilotProp $Task 'modelGo' '')).Trim() } else { ([string](Get-TaskPilotProp $Task 'modelFree' '')).Trim() }
  if ($wantedRaw) {
    $resKind = if ($policy -eq 'paid') { 'go' } else { 'free' }
    $resolved = Resolve-TaskPilotModelId $table $wantedRaw $resKind
    if ($resolved -match '(?i)deepseek') { return ("DeepSeek peak hours: task paused because preferred model " + $resolved + " is priced at peak rates") }
    return ''
  }
  $pref = ''
  if ($policy -eq 'paid') { if (@($table.Go).Count -gt 0) { $pref = [string]$table.Go[0].Model } }
  else { if (@($table.Free).Count -gt 0) { $pref = [string]$table.Free[0].Model } }
  if ($pref -and $pref -match '(?i)deepseek') { return ("DeepSeek peak hours: task paused because the default model " + $pref + " is priced at peak rates") }
  return ''
}
function Get-TaskPilotQuotaState([string]$Root, [datetime]$Now) {
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) "quota.state"
  $cls = "FREE"; $until = 0
  if (Test-Path -LiteralPath $p -PathType Leaf) {
    $parts = @(([System.IO.File]::ReadAllText($p, [System.Text.Encoding]::UTF8)).Trim() -split '\s+')
    if ($parts.Count -ge 2) {
      $today = $Now.ToString("yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
      if ($parts[1] -eq $today -and $parts[0] -eq "PAID") {
        $cls = "PAID"
        if ($parts.Count -ge 3) { [void][int64]::TryParse($parts[2], [ref]$until) }
        $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
        if ($until -le 0) { $until = $nowE + 18000 }
        if ($until -le $nowE) { $cls = "FREE"; $until = 0 }
      }
    }
  }
  return [pscustomobject]@{ Class = $cls; Until = $until }
}
function Set-TaskPilotQuotaState([string]$Root, [string]$Class, [int64]$Until = 0, $Now = $null) {
  if ($null -eq $Now) { $Now = Get-TaskPilotLisbonNow }
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) "quota.state"
  $day = $Now.ToString("yyyy-MM-dd", [System.Globalization.CultureInfo]::InvariantCulture)
  $text = if ($Class -eq "PAID") { "PAID " + $day + " " + [string]$Until } else { "FREE " + $day }
  [System.IO.File]::WriteAllText($p, $text, (New-Object System.Text.UTF8Encoding($false)))
}
function Add-TaskPilotCooldown([string]$Root, [string]$Scope, [int64]$UntilEpoch, [string]$Reason) {
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) "cooldown"
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  $lines = @()
  if (Test-Path -LiteralPath $p -PathType Leaf) {
    foreach ($l in [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::UTF8)) {
      $a = $l.Trim() -split '\s+', 3
      if ($a.Count -ge 2) { $u = 0; if ([int64]::TryParse($a[1], [ref]$u) -and $u -gt $nowE) { $lines += $l } }
    }
  }
  $lines += ($Scope + " " + [string]$UntilEpoch + " " + $Reason)
  [System.IO.File]::WriteAllText($p, (($lines -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
}
function Get-TaskPilotActiveHold([string]$Root, [string]$TaskId, [datetime]$Now) {
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) "cooldown"
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return @() }
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  $out = @(); $tid = if ($TaskId) { $TaskId.ToUpperInvariant() } else { "" }
  foreach ($l in [System.IO.File]::ReadAllLines($p, [System.Text.Encoding]::UTF8)) {
    $a = $l.Trim() -split '\s+', 3
    if ($a.Count -lt 2) { continue }
    $u = 0
    if (-not [int64]::TryParse($a[1], [ref]$u) -or $u -le $nowE) { continue }
    $scope = $a[0].ToUpperInvariant()
    if ($scope -ne "ALL" -and ($tid -eq "" -or $scope -ne $tid)) { continue }
    $reason = if ($a.Count -ge 3) { $a[2] } else { "cooldown" }
    $out += [pscustomobject]@{ Scope = $scope; Until = $u; Reason = $reason }
  }
  return $out
}
function Get-TaskPilotPTNow {
  try { return [System.TimeZoneInfo]::ConvertTime([datetime]::UtcNow, [System.TimeZoneInfo]::FindSystemTimeZoneById("America/Los_Angeles")) }
  catch { try { return [System.TimeZoneInfo]::ConvertTime([datetime]::UtcNow, [System.TimeZoneInfo]::FindSystemTimeZoneById("Pacific Standard Time")) } catch { return [datetime]::Now } }
}
function Get-TaskPilotNextPTMidnightEpoch {
  $pt = Get-TaskPilotPTNow
  $next = $pt.Date.AddDays(1)
  try { $tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("America/Los_Angeles") } catch { try { $tz = [System.TimeZoneInfo]::FindSystemTimeZoneById("Pacific Standard Time") } catch { $tz = [System.TimeZoneInfo]::Local } }
  try { return ([System.DateTimeOffset]::new($next, $tz.GetUtcOffset($next))).ToUnixTimeSeconds() } catch { return [int64]([DateTimeOffset]::new($next).ToUnixTimeSeconds()) }
}
function Get-TaskPilotModelExhausted([string]$Root, [string]$File) {
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) $File
  $map = @{}
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $map }
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  try {
    $d = Read-TaskPilotUtf8 $p | ConvertFrom-Json
    foreach ($pr in $d.PSObject.Properties) { $v = 0; if ([int64]::TryParse([string]$pr.Value, [ref]$v) -and $v -gt $nowE) { $map[$pr.Name.ToLowerInvariant()] = $v } }
  } catch { }
  return $map
}
function Set-TaskPilotModelExhausted([string]$Root, [string]$File, [string]$ModelId) {
  $map = Get-TaskPilotModelExhausted $Root $File
  $key = ([string]$ModelId).Trim().ToLowerInvariant()
  if (-not $key) { return 0 }
  $until = Get-TaskPilotNextPTMidnightEpoch
  $map[$key] = $until
  $out = @{}
  foreach ($k in $map.Keys) { $out[$k] = [int64]$map[$k] }
  $p = Join-Path (Get-TaskPilotHermesStateDir $Root) $File
  [System.IO.File]::WriteAllText($p, (ConvertTo-Json -InputObject $out -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
  return $until
}
function Get-TaskPilotNvidiaModels([string]$Root) {
  $dir = Get-TaskPilotHermesStateDir $Root
  $p = Join-Path $dir "nvidia_llms.json"
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
    $tpl = Join-Path (Join-Path $Root "System") "models/nvidia_llms.json"
    if (Test-Path -LiteralPath $tpl -PathType Leaf) { $p = $tpl } else { return @() }
  }
  try {
    $d = Read-TaskPilotUtf8 $p | ConvertFrom-Json
    $list = @()
    foreach ($m in @($d.models)) {
      $id = [string](Get-TaskPilotProp $m 'id' ''); $sel = [int](Get-TaskPilotProp $m 'sel' 0)
      if (-not $id -or $sel -le 0) { continue }
      $list += [pscustomobject]@{ Sel = $sel; Id = $id; Model = ("nvidia/" + $id); Order = $list.Count }
    }
    return @($list | Sort-Object Sel, Order)
  } catch { return @() }
}
function Prioritize-TaskPilotRows($Rows, [string]$Wanted) {
  $arr = @($Rows)
  if (-not $Wanted -or $arr.Count -eq 0) { return $arr }
  $w = $Wanted.Trim()
  $hit = @($arr | Where-Object { $_.Model -ieq $w -or $_.Id -ieq $w -or $_.Model -ieq ("opencode/" + $w) -or $_.Model -ieq ("google/" + $w) -or $_.Model -ieq ("nvidia/" + $w) })
  $rest = @($arr | Where-Object { $hit -notcontains $_ })
  return @($hit + $rest)
}
function Select-TaskPilotModel([string]$Root, $Task, $Now = $null) {
  if ($null -eq $Now) { $Now = Get-TaskPilotLisbonNow }
  $tid = [string](Get-TaskPilotProp $Task 'id' '')
  $explicit = ([string](Get-TaskPilotProp $Task 'model' '')).Trim()
  $table = Get-TaskPilotModelTable $Root
  $policy = ([string](Get-TaskPilotProp $Task 'modelPolicy' 'free_daily')).Trim().ToLowerInvariant()
  if ($policy -match '^pago$|^paid$|^go$') { $policy = "paid" } else { $policy = "free_daily" }
  $deepPeakHold = Get-TaskPilotDeepSeekPeakHold $Root $Task $Now
  if ($deepPeakHold) {
    return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = $deepPeakHold; RetryAfterEpoch = 0 }
  }
  if (-not $table.Found) {
    if ($explicit) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $explicit; Reason = "explicit model"; RetryAfterEpoch = 0 } }
    return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = ""; Reason = "no model list configured"; RetryAfterEpoch = 0 }
  }
  if ($policy -eq "paid" -and $explicit) {
    return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $explicit; Reason = "explicit model"; RetryAfterEpoch = 0 }
  }
  $modePath = Join-Path (Get-TaskPilotHermesStateDir $Root) "mode"
  $freeOnly = $false
  if (Test-Path -LiteralPath $modePath -PathType Leaf) { $freeOnly = (([System.IO.File]::ReadAllText($modePath, [System.Text.Encoding]::UTF8)).Trim() -eq "free_only") }
  $q = Get-TaskPilotQuotaState $Root $Now
  $holds = @(Get-TaskPilotActiveHold $Root $tid $Now)
  $taskHold = @($holds | Where-Object { $_.Scope -ne "ALL" })
  if ($taskHold.Count -gt 0) { return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = ("hold " + $taskHold[0].Reason + " until " + [DateTimeOffset]::FromUnixTimeSeconds($taskHold[0].Until).LocalDateTime.ToString("yyyy-MM-dd HH:mm")); RetryAfterEpoch = $taskHold[0].Until } }
  $allHold = @($holds | Where-Object { $_.Scope -eq "ALL" })
  $forcePaid = $false; $blockFree = $false; $blockPaid = $false
  foreach ($h in $allHold) {
    $r = $h.Reason.ToLowerInvariant()
    if ($r -match 'free') {
      if ($policy -eq "free_daily") { $blockFree = $true }
      elseif ($policy -eq "normal" -and -not $freeOnly) { $forcePaid = $true }
      elseif ($policy -ne "paid") { $blockFree = $true }
    } elseif ($r -match 'paid') {
      if ($policy -eq "paid") { $blockPaid = $true }
    } else { $blockFree = $true; $blockPaid = $true }
  }
  $peak = Test-TaskPilotPeakNow $Root $Now
  $isPeakBlocked = { param($m) if ($peak -and $m -match 'deepseek') { return $true } return $false }
  $freeWanted = Resolve-TaskPilotModelId $table ([string](Get-TaskPilotProp $Task 'modelFree' '')) "free"
  $goWanted = Resolve-TaskPilotModelId $table ([string](Get-TaskPilotProp $Task 'modelGo' '')) "go"
  $gEx = Get-TaskPilotModelExhausted $Root "google_exhausted.json"
  $nEx = Get-TaskPilotModelExhausted $Root "nvidia_exhausted.json"
  $ocRows = @($table.Free | Where-Object { $_.Source -ne "google" })
  $gRows = @($table.Free | Where-Object { $_.Source -eq "google" })
  $ocRows = @(Prioritize-TaskPilotRows $ocRows $freeWanted | Where-Object { -not (& $isPeakBlocked $_.Model) })
  $gRows = @(Prioritize-TaskPilotRows $gRows $freeWanted | Where-Object { -not $gEx.ContainsKey($_.Id.ToLowerInvariant()) -and -not (& $isPeakBlocked $_.Model) })
  $nRows = @(Get-TaskPilotNvidiaModels $Root | Where-Object { -not $nEx.ContainsKey($_.Id.ToLowerInvariant()) -and -not (& $isPeakBlocked $_.Model) })
  $ocPick = if ($ocRows.Count -gt 0) { $ocRows[0] } else { $null }
  $gPick = if ($gRows.Count -gt 0) { $gRows[0].Model } else { "" }
  $nPick = if ($nRows.Count -gt 0) { $nRows[0].Model } else { "" }
  # free_daily: an explicit model is only a preference; use it only if it is a free-list model and
  # still available, otherwise silently rotate the free tiers (never fall through to paid).
  if ($explicit -and $policy -eq "free_daily") {
    $exNorm = Resolve-TaskPilotModelId $table $explicit "free"
    $hitModel = ""
    foreach ($row in @($table.Free)) {
      if ($row.Model -ieq $explicit -or $row.Id -ieq $explicit -or $row.Model -ieq $exNorm) { $hitModel = [string]$row.Model; break }
    }
    if (-not $hitModel) {
      foreach ($row in @(Get-TaskPilotNvidiaModels $Root)) {
        if ($row.Model -ieq $explicit -or $row.Id -ieq $explicit) { $hitModel = [string]$row.Model; break }
      }
    }
    if ($hitModel) {
      $hitProvider = Get-TaskPilotProvider $hitModel
      $hitAvailable = $false
      if ($hitProvider -eq "google") {
        $hitAvailable = (@($gRows | Where-Object { $_.Model -ieq $hitModel }).Count -gt 0)
      } elseif ($hitProvider -eq "nvidia") {
        $hitAvailable = (@($nRows | Where-Object { $_.Model -ieq $hitModel }).Count -gt 0)
      } else {
        $hitAvailable = (($q.Class -ne "PAID") -and (-not $forcePaid) -and (-not $blockFree) -and (@($ocRows | Where-Object { $_.Model -ieq $hitModel }).Count -gt 0))
      }
      if ($hitAvailable) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $hitModel; Reason = "explicit free model"; RetryAfterEpoch = 0 } }
    }
  }
  $goPick = ""
  if ($goWanted) { $goPick = $goWanted } elseif (@($table.Go).Count -gt 0) { $goPick = [string]$table.Go[0].Model }
  if ($goPick -and (& $isPeakBlocked $goPick)) { $goPick = "" }
  if ($policy -eq "paid") {
    if ($freeOnly) { return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "free_only mode blocks paid models"; RetryAfterEpoch = 0 } }
    if ($goPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $goPick; Reason = "policy paid (Go)"; RetryAfterEpoch = 0 } }
    return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "no Go model available"; RetryAfterEpoch = 0 }
  }
  $ocFreeAvailable = ($q.Class -ne "PAID") -and (-not $forcePaid) -and (-not $blockFree) -and ($null -ne $ocPick)
  if ($policy -eq "free_daily") {
    if ($ocFreeAvailable) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $ocPick.Model; Reason = "opencode free"; RetryAfterEpoch = 0 } }
    if ($gPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $gPick; Reason = "google free (opencode free exhausted)"; RetryAfterEpoch = 0 } }
    if ($nPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $nPick; Reason = "nvidia free (opencode+google free exhausted)"; RetryAfterEpoch = 0 } }
    $until = if ($q.Until -gt 0) { $q.Until } else { 0 }
    return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "free daily exhausted (opencode+google+nvidia); waiting for reset"; RetryAfterEpoch = $until }
  }
  if ($ocFreeAvailable) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $ocPick.Model; Reason = "opencode free"; RetryAfterEpoch = 0 } }
  if ($gPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $gPick; Reason = "google free (opencode free exhausted)"; RetryAfterEpoch = 0 } }
  if ($nPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $nPick; Reason = "nvidia free (opencode+google free exhausted)"; RetryAfterEpoch = 0 } }
  if ($freeOnly) { return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "free_only: no free model left (opencode+google+nvidia exhausted)"; RetryAfterEpoch = 0 } }
  if ($blockPaid) { return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "paid models held"; RetryAfterEpoch = 0 } }
  if ($goPick) { return [pscustomobject]@{ Ok = $true; Blocked = $false; Model = $goPick; Reason = "paid Go (free tiers exhausted)"; RetryAfterEpoch = 0 } }
  return [pscustomobject]@{ Ok = $false; Blocked = $true; Model = ""; Reason = "no allowed model"; RetryAfterEpoch = 0 }
}
function Get-TaskPilotProvider([string]$Model) {
  if ($Model -match '^([^/]+)/') { return $Matches[1].ToLowerInvariant() }
  return "opencode"
}
function Get-TaskPilotLogVerdict([string]$LogPath, [string]$Provider = "") {
  $res = [pscustomobject]@{ Verdict = "OK"; RetryMin = 0; Detail = "" }
  if (-not $LogPath -or -not (Test-Path -LiteralPath $LogPath -PathType Leaf)) { return $res }
  $lines = @()
  try { $lines = [System.IO.File]::ReadAllLines($LogPath, [System.Text.Encoding]::UTF8) } catch { return $res }
  $lines = @($lines | ForEach-Object { [regex]::Replace([string]$_, "\x1b\[[0-9;?]*[ -/]*[@-~]", "") })
  $authRx = 'invalid credential|authentication failed|invalid api key|invalid_api_key|access token (?:expired|invalid)'
  $authCtx = '(?:error|exception|401|unauthori[sz]ed|credential)'
  $freeRx = 'free usage exceeded|free usage limit reached|subscribe to (?:opencode )?go|OpenCode Go is active\. Switch to an OpenCode Go model|FreeLimitGoActiveError'
  $rateRx = 'rate limit exceeded|too many requests|quota exceeded|quota[_ ]exhausted|resource_exhausted|exceeded your current quota|http(?:/\d(?:\.\d)?)?\s+429\b|status(?:code)?\s*[:= ]\s*429\b|retry-after\s*[:= ]'
  $runtimeCtx = 'stream error|level=error|AI_APICallError|error\.error=|^\s*Error:|HTTPError|HTTP/\d|status(?:code)?\s*[:= ]|"type"\s*:\s*"error"|"status"\s*:\s*"?[45]\d\d'
  $hit = ""; $verdict = "OK"
  foreach ($ln in $lines) {
    if ($ln -imatch $authRx -and $ln -imatch $authCtx) { $verdict = "AUTH_ERROR"; $hit = $ln; break }
  }
  if ($verdict -eq "OK") {
    foreach ($ln in $lines) {
      if ($ln -imatch $freeRx -and ($ln -imatch $runtimeCtx -or $ln.Trim().ToLowerInvariant().StartsWith("free usage exceeded"))) { $verdict = "FREE_LIMIT"; $hit = $ln }
      elseif ($ln -imatch $rateRx -and $ln -imatch $runtimeCtx) { $verdict = if ($Provider -eq "opencode-go") { "PAID_LIMIT" } else { "FREE_LIMIT" }; $hit = $ln }
      elseif ($Provider -eq "nvidia" -and $ln -imatch 'content safety screening is temporarily unavailable' -and $ln -imatch $runtimeCtx) { $verdict = "FREE_LIMIT"; $hit = $ln }
    }
  }
  $res.Verdict = $verdict; $res.Detail = if ($hit.Length -gt 240) { $hit.Substring(0, 240) } else { $hit }
  if ($verdict -eq "FREE_LIMIT" -or $verdict -eq "PAID_LIMIT") {
    $mins = 0
    $tail = ($lines | Select-Object -Last 5) -join "`n"
    foreach ($m in [regex]::Matches($tail, '(?i)retry(?:-|\s*)after\s*[:= ]\s*(\d+)')) { $v = [int]$m.Groups[1].Value; $s = $v } 
    foreach ($m in [regex]::Matches($tail, '(?i)(?:retry|resets?|wait)\s+in\s+(\d+)\s*(s|sec|seconds?|m|min|minutes?|h|hours?)?')) {
      $n = [int]$m.Groups[1].Value; $u = if ($m.Groups[2].Success) { $m.Groups[2].Value.ToLowerInvariant() } else { "s" }
      $sec = if ($u.StartsWith("h")) { $n * 3600 } elseif ($u.StartsWith("m")) { $n * 60 } else { $n }
      $mins = [Math]::Max($mins, [int][Math]::Ceiling($sec / 60.0))
    }
    if ($mins -le 0 -and $tail -match '(?i)retry(?:-|\s*)after\s*[:= ]\s*(\d+)') { $mins = [int][Math]::Ceiling(([int]$Matches[1]) / 60.0) }
    $res.RetryMin = if ($mins -gt 0) { $mins + 5 } else { 300 }
  }
  return $res
}
function Invoke-TaskPilotQuotaLock([string]$Root, [scriptblock]$Action) {
  $dir = Get-TaskPilotHermesStateDir $Root
  $lp = Join-Path $dir "quota.lock"
  for ($i = 0; $i -lt 80; $i++) {
    try {
      $fs = [System.IO.File]::Open($lp, [System.IO.FileMode]::OpenOrCreate, [System.IO.FileAccess]::ReadWrite, [System.IO.FileShare]::None)
      try { return (& $Action) } finally { try { $fs.Dispose() } catch { }; try { Remove-Item -LiteralPath $lp -Force -ErrorAction SilentlyContinue } catch { } }
    } catch { Start-Sleep -Milliseconds 40 }
  }
  return (& $Action)
}
function Update-TaskPilotQuotaAfterLimit([string]$Root, [string]$Verdict, [string]$Model, [string]$TaskId, [int]$RetryMin = 0) {
  return (Invoke-TaskPilotQuotaLock $Root { Update-TaskPilotQuotaAfterLimitUnlocked $Root $Verdict $Model $TaskId $RetryMin })
}
function Update-TaskPilotQuotaAfterLimitUnlocked([string]$Root, [string]$Verdict, [string]$Model, [string]$TaskId, [int]$RetryMin = 0) {
  $now = Get-TaskPilotLisbonNow
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  if ($RetryMin -le 0) { $RetryMin = 300 }
  $provider = Get-TaskPilotProvider $Model
  $bare = $Model
  if ($Model -match '^[^/]+/(.+)$') { $bare = $Matches[1] }
  if ($Verdict -eq "FREE_LIMIT" -and $provider -eq "google") { return (Set-TaskPilotModelExhausted $Root "google_exhausted.json" $bare) }
  if ($Verdict -eq "FREE_LIMIT" -and $provider -eq "nvidia") { return (Set-TaskPilotModelExhausted $Root "nvidia_exhausted.json" $bare) }
  $until = $nowE + ([int64]$RetryMin * 60)
  if ($Verdict -eq "FREE_LIMIT") {
    Set-TaskPilotQuotaState $Root "PAID" $until $now
    Add-TaskPilotCooldown $Root "ALL" $until "free rate limit"
  } elseif ($Verdict -eq "PAID_LIMIT") {
    Add-TaskPilotCooldown $Root "ALL" $until "paid rate limit"
  }
  return $until
}
function Get-TaskPilotBriefSimilarity([string]$NewText, [string]$OldText) {
  $norm = {
    param($t)
    if ($null -eq $t) { return "" }
    $x = [regex]::Replace($t, '\b[0-9a-f]{7,40}\b', '<sha>')
    $x = [regex]::Replace($x, '\b\d+(?:\.\d+)?\b', '<n>')
    $x = [regex]::Replace($x, '\s+', ' ').Trim().ToLowerInvariant()
    return $x
  }
  $a = & $norm $NewText; $b = & $norm $OldText
  if (-not $a -or -not $b) { return 0.0 }
  if ($a -eq $b) { return 1.0 }
  # Cheap normalized trigram Dice similarity (close enough to the old brief guard, no Python).
  $ta = @(); for ($i = 0; $i -lt [Math]::Max(1, $a.Length - 2); $i++) { $ta += $a.Substring($i, [Math]::Min(3, $a.Length - $i)) }
  $tb = @(); for ($i = 0; $i -lt [Math]::Max(1, $b.Length - 2); $i++) { $tb += $b.Substring($i, [Math]::Min(3, $b.Length - $i)) }
  $ca = @{}; foreach ($x in $ta) { $ca[$x] = [int]$ca[$x] + 1 }
  $cb = @{}; foreach ($x in $tb) { $cb[$x] = [int]$cb[$x] + 1 }
  $inter = 0; foreach ($k in $ca.Keys) { if ($cb.ContainsKey($k)) { $inter += [Math]::Min($ca[$k], $cb[$k]) } }
  if (($ta.Count + $tb.Count) -eq 0) { return 0.0 }
  return [Math]::Round((2.0 * $inter) / ($ta.Count + $tb.Count), 3)
}

function Update-TaskPilotModelFiles([string]$Root) {
  # Model lists live in TaskPilot System/state/hermes; no external folder dependency.
  return
}
function Test-TaskPilotHermesInstalled {
  try {
    if ($env:HERMES_HOME -and (Test-Path -LiteralPath $env:HERMES_HOME -PathType Container)) { return $true }
    $uhome = if ($env:USERPROFILE) { $env:USERPROFILE } elseif ($env:HOME) { $env:HOME } else { $HOME }
    $hh = Join-Path $uhome ".hermes"
    if (Test-Path -LiteralPath (Join-Path $hh "cron/jobs.json") -PathType Leaf) { return $true }
    if (Test-Path -LiteralPath (Join-Path $hh "hermes-agent") -PathType Container) { return $true }
    if (Test-Path -LiteralPath (Join-Path $hh "config.yaml") -PathType Leaf) { return $true }
    $cmd = Get-Command hermes -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $true }
  } catch { }
  return $false
}
function Get-TaskPilotMdModels([string]$Path, [string]$Kind) {
  $res = [ordered]@{ found = $false; count = 0; updated = ""; go = ""; free = ""; recommended = ""; mostUsed = ""; selected = @(); highlights = @(); title = "" }
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $res }
  $res.found = $true
  $res.updated = (Get-Item -LiteralPath $Path).LastWriteTime.ToString("dd-MM HH:mm", [System.Globalization.CultureInfo]::InvariantCulture)
  $lines = @([System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8))
  $res.title = if ($lines.Count -gt 0) { $lines[0].TrimStart('#').Trim() } else { "" }
  $section = ""; $go = @(); $free = @(); $hermesRows = @(); $goSel = @(); $freeSel = @(); $items = @(); $highlights = @()
  foreach ($line in $lines) {
    $t = $line.Trim()
    if ($Kind -eq "free") {
      if ($t -match '^\*\*Resumo:\s*([0-9]+)\s+modelos free') { $res.count = [int]$Matches[1] }
      if ($t -match '^\|\s*\*\*Total free\*\*\s*\|\s*([^|]+)\|') { $highlights += ("total free: " + $Matches[1].Trim()) }
      if ($t -match '^\|\s*\*\*Por provider\*\*\s*\|\s*([^|]+)\|') { $highlights += ("providers: " + $Matches[1].Trim()) }
      if ($t -match '^\|\s*\*\*Mais usados\*\*\s*\|\s*([^|]+)\|') { $highlights += ("most used: " + $Matches[1].Trim()) }
      if ($t -match '^\|\s*`?([^|`]+?)`?\s*\|\s*([0-9.]+)s\s*\|') { $items += [pscustomobject]@{ Name = $Matches[1].Trim(); Sec = [double]$Matches[2] } }
      continue
    }
    $h = [regex]::Match($t, '^##\s+(.*)$')
    if ($h.Success) {
      $ht = $h.Groups[1].Value.Trim().ToLowerInvariant()
      if ($ht -match 'destaques') { $section = "highlights" }
      elseif ($ht -match '^go\b') { $section = "go" }
      elseif ($ht -match '^free\b') { $section = "free" }
      elseif ($Kind -eq "hermes") { $section = "hermes" }
      else { $section = "" }
      continue
    }
    if (-not $t.StartsWith("|")) { continue }
    $cells = @($t.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
    if ($Kind -eq "opencode" -and $section -eq "highlights" -and $cells.Count -ge 2) {
      if ($cells[0] -match 'Mais usados') { $res.mostUsed = $cells[1] }
      continue
    }
    if ($Kind -eq "hermes" -and $section -eq "highlights" -and $cells.Count -ge 2) {
      if ($cells[0] -match 'Principal') { $res.highlights += ("principal: " + $cells[1]) }
      elseif ($cells[0] -match 'Fallbacks') { $res.highlights += ("fallbacks: " + $cells[1]) }
      elseif ($cells[0] -match 'Total') { $res.highlights += ("total: " + $cells[1]) }
      continue
    }
    if ($cells.Count -lt 4) { continue }
    if ($cells[0] -notmatch '^(\d+|-)$') { continue }
    $sel = 0; if ($cells[0] -match '^\d+$') { $sel = [int]$cells[0] }
    $name = $cells[2]; $id = $cells[3].Trim('`')
    if (-not $id -or $id -match '\s') { continue }
    if ($Kind -eq "opencode") {
      if ($section -eq "go") { $res.count++; if ($sel -gt 0) { $goSel += [pscustomobject]@{ Sel = $sel; Name = $name } } }
      elseif ($section -eq "free") { $res.count++; if ($sel -gt 0) { $freeSel += [pscustomobject]@{ Sel = $sel; Name = $name } } }
    } elseif ($Kind -eq "hermes") {
      if ($section -eq "hermes") { $res.count++; if ($sel -gt 0) { $hermesRows += [pscustomobject]@{ Sel = $sel; Name = $name; Cfg = if ($cells.Count -gt 4) { $cells[4] } else { "" } } } }
    }
  }
  if ($Kind -eq "opencode") {
    $gs = @($goSel | Sort-Object Sel); $fs = @($freeSel | Sort-Object Sel)
    $res.go = (($gs | ForEach-Object { ([string]$_.Sel + "=" + $_.Name) }) -join ", ")
    $res.free = (($fs | ForEach-Object { ([string]$_.Sel + "=" + $_.Name) }) -join ", ")
    $star = ($gs | Where-Object { $_.Name -match '\u2605' } | Select-Object -First 1)
    if ($star) { $res.recommended = ($star.Name -replace '\s*\u2605\s*','').Trim() }
    elseif ($gs.Count -gt 0) { $res.recommended = (($gs | Select-Object -Last 1).Name -replace '\s*\u2605\s*','').Trim() }
    foreach ($x in $gs) { $res.selected += ([string]$x.Sel + "=" + ($x.Name -replace '\s*\u2605\s*','')) }
    foreach ($x in $fs) { $res.selected += ([string]$x.Sel + "=" + ($x.Name -replace '\s*\u2605\s*','')) }
  } elseif ($Kind -eq "hermes") {
    $hs = @($hermesRows | Sort-Object Sel)
    $res.selected = @($hs | ForEach-Object { ([string]$_.Sel + "=" + ($_.Name -replace '\s*\u2605\s*','')) })
    $res.go = ($res.selected -join ", ")
    if ($hs.Count -gt 0) { $res.recommended = ($hs[0].Name -replace '\s*\u2605\s*','').Trim() }
  } elseif ($Kind -eq "free") {
    if ($items.Count -gt 0) { $fast = ($items | Sort-Object Sec | Select-Object -First 1); $highlights += ("fastest: " + $fast.Name + " (" + [string]$fast.Sec + "s)") }
    $res.highlights = @($highlights)
  }
  return $res
}
function Get-TaskPilotModelsReport([string]$Root) {
  $dir = Get-TaskPilotHermesStateDir $Root
  if (-not (Test-Path -LiteralPath (Join-Path $dir "opencode_llms.md") -PathType Leaf) -or -not (Test-Path -LiteralPath (Join-Path $dir "hermes_fallback.md") -PathType Leaf)) {
    $upd = Join-Path $PSScriptRoot "Update-TaskPilotModels.ps1"
    if (Test-Path -LiteralPath $upd -PathType Leaf) { try { & $upd -Root $Root | Out-Null } catch { } }
  }
  $agent = Get-TaskPilotAgent $Root "opencode"
  $opencodeExe = if ($null -ne $agent) { Find-TaskPilotAgentCommand $Root $agent } else { $null }
  $hermesOn = Test-TaskPilotHermesInstalled
  $available = [bool]($opencodeExe -and $hermesOn)
  $opPath = Join-Path $dir "opencode_llms.md"; $hbPath = Join-Path $dir "hermes_fallback.md"; $flPath = Join-Path $dir "free_llm.md"
  $op = Get-TaskPilotMdModels $opPath "opencode"
  $hb = Get-TaskPilotMdModels $hbPath "hermes"
  $fl = Get-TaskPilotMdModels $flPath "free"
  $op["raw"] = if (Test-Path -LiteralPath $opPath -PathType Leaf) { Read-TaskPilotUtf8 $opPath } else { "" }
  $hb["raw"] = if (Test-Path -LiteralPath $hbPath -PathType Leaf) { Read-TaskPilotUtf8 $hbPath } else { "" }
  $fl["raw"] = if (Test-Path -LiteralPath $flPath -PathType Leaf) { Read-TaskPilotUtf8 $flPath } else { "" }
  return [ordered]@{
    ok = $true; available = $available
    reason = $(if ($available) { "" } elseif (-not $opencodeExe -and -not $hermesOn) { "OpenCode and Hermes not installed on this host" } elseif (-not $opencodeExe) { "OpenCode not installed on this host" } else { "Hermes not installed on this host" })
    opencodeFound = [bool]$opencodeExe; hermesFound = [bool]$hermesOn
    opencode = $op; hermes = $hb; freeLlms = $fl
  }
}


function Update-TaskPilotRecommendedModels([string]$Root) {
  $table = Get-TaskPilotModelTable $Root
  $rec = @(); foreach ($m in @($table.Free)) { $rec += [string]$m.Model }; foreach ($m in @($table.Go)) { $rec += [string]$m.Model }
  $agentsPath = Join-Path $Root "System/agents.json"
  if (-not (Test-Path -LiteralPath $agentsPath -PathType Leaf)) { return }
  $ao = Read-TaskPilotUtf8 $agentsPath | ConvertFrom-Json
  foreach ($a in @($ao.agents)) { if ([string]$a.id -ieq "opencode") { $a | Add-Member -NotePropertyName recommendedModels -NotePropertyValue @($rec) -Force } }
  [System.IO.File]::WriteAllText($agentsPath, (ConvertTo-Json -InputObject $ao -Depth 12), (New-Object System.Text.UTF8Encoding($false)))
  $sync = Join-Path $PSScriptRoot "sync_templates.ps1"
  if (Test-Path -LiteralPath $sync -PathType Leaf) { try { & $sync *> $null } catch { } }
}
function Save-TaskPilotModelSelections([string]$Root, [string]$File, $Selections) {
  if (@("opencode_llms.md","hermes_fallback.md") -notcontains $File) { throw "file must be opencode_llms.md or hermes_fallback.md" }
  $dir = Get-TaskPilotHermesStateDir $Root
  $path = Join-Path $dir $File
  if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw ("model file not found: " + $path) }
  $map = @{}
  if ($null -ne $Selections) { foreach ($p in $Selections.PSObject.Properties) { $v = 0; [void][int]::TryParse([string]$p.Value, [ref]$v); $map[([string]$p.Name).ToLowerInvariant()] = $v } }
  $lines = [System.IO.File]::ReadAllLines($path, [System.Text.Encoding]::UTF8)
  $out = @(); $inSelTable = $false
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    $t = $line.Trim()
    if ($t.StartsWith("|")) {
      $cells = @($t.Trim('|') -split '\|' | ForEach-Object { $_.Trim() })
      if ($cells.Count -ge 4 -and $cells[0] -ieq "Sel") { $inSelTable = $true; $out += $line; continue }
      if ($inSelTable -and $cells.Count -ge 4 -and $cells[0] -match '^(\d+|-)$') {
        $id = $cells[3].Trim('`').ToLowerInvariant()
        $sel = if ($map.ContainsKey($id) -and [int]$map[$id] -gt 0) { [string][int]$map[$id] } else { "-" }
        $secondPipe = $line.IndexOf('|', $line.IndexOf('|') + 1)
        if ($secondPipe -gt 0) { $out += ("| " + $sel + " " + $line.Substring($secondPipe)); continue }
      }
      if (-not ($cells.Count -ge 1 -and $cells[0] -match '^-+$')) { if ($cells[0] -notmatch '^(\d+|-)$' -and $cells[0] -ine 'Sel') { $inSelTable = $false } }
      $out += $line; continue
    } else { $inSelTable = $false; $out += $line }
  }
  [System.IO.File]::WriteAllText($path, (($out -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding($false)))
  Update-TaskPilotRecommendedModels $Root
  return $true
}
function Start-TaskPilotModelRefresh([string]$Root) {
  $upd = Join-Path $PSScriptRoot "Update-TaskPilotModels.ps1"
  if (-not (Test-Path -LiteralPath $upd -PathType Leaf)) { throw "Update-TaskPilotModels.ps1 not found" }
  & $upd -Root $Root | Out-Null
  return @("opencode_llms", "hermes_fallback")
}

function Get-TaskPilotGoKeyPath([string]$Root = "") {
  if ($Root) {
    try {
      $settings = Get-TaskPilotProp (Read-TaskPilotBoard $Root).Data 'settings' $null
      $au = Get-TaskPilotProp $settings 'automation' $null
      $cfg = [string](Get-TaskPilotProp $au 'goKeyFile' '')
      if ($cfg) { if ($cfg.StartsWith('~/') -or $cfg.StartsWith('~\')) { $cfg = Join-Path $HOME $cfg.Substring(2) }; if (Test-Path -LiteralPath $cfg -PathType Leaf) { return ([System.IO.Path]::GetFullPath($cfg)) } }
    } catch { }
  }
  foreach ($p in @($env:TASKPILOT_GO_KEY_FILE, $env:TAREFAS_GOKEY, $env:TASKPILOT_GO_KEY)) { if ($p -and (Test-Path -LiteralPath $p -PathType Leaf)) { return $p } }
  $uhome = if ($env:USERPROFILE) { $env:USERPROFILE } elseif ($env:HOME) { $env:HOME } else { $HOME }
  $hh = if ($env:HERMES_HOME) { $env:HERMES_HOME } else { Join-Path $uhome ".hermes" }
  foreach ($c in @((Join-Path $hh "go_key"), (Join-Path $hh "opencode_go_key"), (Join-Path $hh "config/go_key"))) { if (Test-Path -LiteralPath $c -PathType Leaf) { return $c } }
  return ""
}
function Get-TaskPilotGoUsage([string]$Root) {
  $dir = Get-TaskPilotHermesStateDir $Root
  $cache = Join-Path $dir "go_usage.json"
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  $cached = $null
  if (Test-Path -LiteralPath $cache -PathType Leaf) { try { $cached = Read-TaskPilotUtf8 $cache | ConvertFrom-Json } catch { $cached = $null } }
  if ($null -ne $cached -and $cached.PSObject.Properties.Name -contains 'at') {
    try { if (($nowE - [int64]$cached.at) -lt 900 -and $null -ne $cached.monthly) { return (Get-TaskPilotGoUsageResult $cached) } } catch { }
  }
  $keyPath = Get-TaskPilotGoKeyPath $Root
  if (-not $keyPath) { if ($null -ne $cached) { return (Get-TaskPilotGoUsageResult $cached) }; return [ordered]@{ ok = $true; available = $false; reason = "no Go key configured" } }
  try {
    $key = (Read-TaskPilotUtf8 $keyPath).Trim()
    if (-not $key) { throw "empty Go key" }
    $headers = @{ Authorization = ("Bearer " + $key); "User-Agent" = "TaskPilot" }
    $resp = Invoke-RestMethod -Uri "https://opencode.ai/zen/go/v1/usage" -Headers $headers -TimeoutSec 8 -Method Get
    $u = if ($resp.usage) { $resp.usage } else { $resp }
    $mo = $u.monthly; $ro = $u.rolling; $we = $u.weekly
    if ($null -eq $mo -or $null -eq $mo.percent) { throw "usage response missing monthly percent" }
    $data = [ordered]@{ monthly = [double]$mo.percent; resets = [string]$mo.resetsAt; monthly_status = [string]$mo.status; rolling = $(if ($ro) { $ro.percent } else { $null }); rolling_resets = $(if ($ro) { [string]$ro.resetsAt } else { "" }); rolling_status = $(if ($ro) { [string]$ro.status } else { "" }); weekly = $(if ($we) { $we.percent } else { $null }); weekly_status = $(if ($we) { [string]$we.status } else { "" }); at = $nowE }
    [System.IO.File]::WriteAllText($cache, (ConvertTo-Json -InputObject $data -Depth 5), (New-Object System.Text.UTF8Encoding($false)))
    return (Get-TaskPilotGoUsageResult $data)
  } catch {
    if ($null -ne $cached) { return (Get-TaskPilotGoUsageResult $cached) }
    return [ordered]@{ ok = $true; available = $false; reason = $_.Exception.Message }
  }
}
function Get-TaskPilotGoUsageResult($d) {
  return [ordered]@{ ok = $true; available = $true; monthly = $d.monthly; resets = $d.resets; monthlyStatus = $d.monthly_status; rolling = $d.rolling; rollingResets = $d.rolling_resets; rollingStatus = $d.rolling_status; weekly = $d.weekly; weeklyStatus = $d.weekly_status; at = $d.at }
}

function Get-TaskPilotAgentAvailability([string]$Root) {
  $list = @()
  $opencodeFound = $false
  foreach ($a in @(Get-TaskPilotAgents $Root)) {
    $id = [string]$a.id
    if (-not $id) { continue }
    $kind = [string](Get-TaskPilotProp $a 'kind' '')
    $platform = Test-TaskPilotAgentOnHost $a
    $available = [bool]$platform
    $exe = ""
    if ($platform -and $kind -ieq 'cli') {
      $found = Find-TaskPilotAgentCommand $Root $a
      if ($found) { $exe = [string]$found; $available = $true } else { $available = $false }
    }
    if ($id -ieq 'opencode' -and $available) { $opencodeFound = $true }
    $list += [ordered]@{ id = $id; name = [string](Get-TaskPilotProp $a 'name' $id); kind = $kind; available = $available; executable = $exe; platforms = @(Get-TaskPilotProp $a 'platforms' @()) }
  }
  return [ordered]@{ ok = $true; agents = $list; opencodeFound = $opencodeFound; hermesInstalled = (Test-TaskPilotHermesInstalled); copilotFound = [bool](@($list | Where-Object { $_.id -ieq 'copilot' -and $_.available }).Count -gt 0) }
}
