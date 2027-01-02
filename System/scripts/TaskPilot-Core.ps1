# TaskPilot-Core.ps1 - shared board, handover and JSON helpers.
# Dot-sourced by TaskPilot-Mcp.ps1 and TaskPilot-Watch.ps1. PowerShell 5.1+ / 7+.
$script:TaskPilotStates = @('NEW','STARTED','IN_PROGRESS','BLOCKED','REVIEW','DONE','REOPEN','CANCELLED')
$script:TaskPilotHandoverMarker = '<!-- taskpilot:handover v1 -->'

function Read-TaskPilotUtf8([string]$Path) {
  return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}
function Write-TaskPilotUtf8([string]$Path, [string]$Text) {
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
function Write-TaskPilotFileAtomic([string]$Path, [string]$Text) {
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  $tmp = Join-Path $dir ('.' + (Split-Path -Leaf $Path) + '.tmp-' + [guid]::NewGuid().ToString('N'))
  $ok = $false
  try {
    $bytes = (New-Object System.Text.UTF8Encoding($false)).GetBytes([string]$Text)
    $fs = New-Object System.IO.FileStream($tmp, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try { $fs.Write($bytes, 0, $bytes.Length); $fs.Flush($true) } finally { $fs.Dispose() }
    for ($attempt = 1; $attempt -le 3; $attempt++) {
      try {
        if (Test-Path -LiteralPath $Path -PathType Leaf) {
          try { [System.IO.File]::Replace($tmp, $Path, $null) }
          catch { Move-Item -LiteralPath $tmp -Destination $Path -Force }
        } else {
          [System.IO.File]::Move($tmp, $Path)
        }
        $ok = $true
        break
      } catch {
        if ($attempt -eq 3) { throw }
        Start-Sleep -Milliseconds (100 * $attempt)
      }
    }
  } finally {
    if (-not $ok -and (Test-Path -LiteralPath $tmp)) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
  }
}
function Write-TaskPilotBoardVerified([string]$Path, [string]$Html, [string]$RollbackHtml) {
  try {
    Write-TaskPilotFileAtomic $Path $Html
    $after = Read-TaskPilotUtf8 $Path
    if ($after -ne $Html) { throw 'post-write verification failed' }
  } catch {
    $err = $_.Exception.Message
    if ($RollbackHtml) { try { Write-TaskPilotFileAtomic $Path $RollbackHtml } catch { } }
    throw ('board write failed (rollback attempted): ' + $err)
  }
}
function Get-TaskPilotToday {
  return (Get-Date).ToString('yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
}
function Get-TaskPilotNowText {
  return (Get-Date).ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
}
function Get-TaskPilotProp($Obj, [string]$Name, $Default = $null) {
  if ($null -eq $Obj) { return $Default }
  if ($Obj -is [System.Collections.IDictionary]) {
    if ($Obj.Contains($Name)) { $v = $Obj[$Name]; if ($null -eq $v) { return $Default }; return $v }
    return $Default
  }
  $p = $Obj.PSObject.Properties[$Name]
  if ($null -eq $p -or $null -eq $p.Value) { return $Default }
  return $p.Value
}
function Set-TaskPilotProp($Obj, [string]$Name, $Value) {
  if ($null -eq $Obj) { return }
  if ($Obj -is [System.Collections.IDictionary]) { $Obj[$Name] = $Value; return }
  if ($Obj.PSObject.Properties.Name -contains $Name) { $Obj.$Name = $Value }
  else { [void]($Obj | Add-Member -NotePropertyName $Name -NotePropertyValue $Value -Force) }
}
function Get-TaskPilotTaskComparableJson($Task, [string]$ArchivedAt) {
  $copy = (ConvertTo-Json -InputObject $Task -Depth 40) | ConvertFrom-Json
  Set-TaskPilotProp $copy 'archivedAt' $ArchivedAt
  return (ConvertTo-Json -InputObject $copy -Depth 40 -Compress)
}
function Save-TaskPilotTaskArchive([string]$Root, $Task, [string]$Now = "") {
  $id = [string](Get-TaskPilotProp $Task 'id' '')
  if ($id -notmatch '^T\d+$') { return '' }
  if (-not $Now) { $Now = Get-TaskPilotNowText }
  $archDir = Join-Path (Join-Path $Root 'System') 'Archive'
  if (-not (Test-Path -LiteralPath $archDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $archDir) }
  $path = Join-Path $archDir ($id + '.json')
  if (Test-Path -LiteralPath $path -PathType Leaf) {
    try {
      $existing = Read-TaskPilotUtf8 $path | ConvertFrom-Json
      if ($null -ne $existing -and $null -ne $existing.task) {
        $existingAt = [string](Get-TaskPilotProp $existing 'archivedAt' '')
        if ($existingAt -and ((Get-TaskPilotTaskComparableJson $Task $existingAt) -eq (Get-TaskPilotTaskComparableJson $existing.task $existingAt))) {
          if ([string](Get-TaskPilotProp $Task 'archivedAt' '') -ne $existingAt) { Set-TaskPilotProp $Task 'archivedAt' $existingAt }
          return $existingAt
        }
      }
    } catch { }
  }
  Set-TaskPilotProp $Task 'archivedAt' $Now
  $rec = [ordered]@{ archivedAt = $Now; task = $Task }
  Write-TaskPilotFileAtomic $path ((ConvertTo-Json -InputObject $rec -Depth 40) + "`n")
  return $Now
}
function Update-TaskPilotTaskArchives([string]$Root, $Data, [string]$Now = "") {
  if ($null -eq $Data) { return }
  if (-not $Now) { $Now = Get-TaskPilotNowText }
  foreach ($t in @(Get-TaskPilotTasks $Data)) {
    $id = [string](Get-TaskPilotProp $t 'id' '')
    if ($id -notmatch '^T\d+$') { continue }
    $at = Save-TaskPilotTaskArchive $Root $t $Now
    if ($at -and ([string](Get-TaskPilotProp $t 'archivedAt' '') -ne $at)) { Set-TaskPilotProp $t 'archivedAt' $at }
  }
}
function ConvertTo-TaskPilotBool($Value) {
  if ($null -eq $Value) { return $false }
  if ($Value -is [bool]) { return $Value }
  $s = ([string]$Value).Trim().ToLowerInvariant()
  return ($s -eq 'true' -or $s -eq '1' -or $s -eq 'yes' -or $s -eq 'on')
}
function ConvertTo-TaskPilotTaskMap($Value) {
  $map = @{}
  if ($null -eq $Value) { return $map }
  if ($Value -is [System.Collections.IDictionary]) {
    foreach ($k in $Value.Keys) { $map[[string]$k] = $Value[$k] }
    return $map
  }
  foreach ($p in $Value.PSObject.Properties) { $map[$p.Name] = $p.Value }
  return $map
}

function Get-TaskPilotBlockMatch([string]$Html) {
  return [regex]::Match($Html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
}
function Read-TaskPilotBoard([string]$Root) {
  $indexPath = Join-Path $Root 'System/index.html'
  if (-not (Test-Path -LiteralPath $indexPath -PathType Leaf)) { throw ('System/index.html not found in ' + $Root) }
  $html = Read-TaskPilotUtf8 $indexPath
  $m = Get-TaskPilotBlockMatch $html
  if (-not $m.Success) { throw ('taskpilot-tasks JSON block not found in ' + $indexPath) }
  $block = $m.Groups[1].Value
  $data = $block | ConvertFrom-Json
  if ($null -eq $data) { throw ('invalid task JSON in ' + $indexPath) }
  Test-TaskPilotBoardIntegrity $data | Out-Null
  return [pscustomobject]@{ Root = $Root; IndexPath = $indexPath; Html = $html; Match = $m; Block = $block; Data = $data }
}
function ConvertTo-TaskPilotBlock($Data) {
  $json = ConvertTo-Json -InputObject $Data -Depth 40
  # Keep the JSON safe inside the HTML <script> element.
  return ($json -replace '<', '\u003c')
}
function Test-TaskPilotActiveClaim([string]$Root, $Task) {
  $state = [string](Get-TaskPilotProp $Task 'state' '')
  if (@('STARTED','IN_PROGRESS') -notcontains $state) { return $false }
  $claimed = [string](Get-TaskPilotProp $Task 'claimedAt' '')
  if ([string]::IsNullOrWhiteSpace($claimed)) { return $false }
  $dt = [datetime]::MinValue
  $ok = [datetime]::TryParseExact($claimed.Trim(), 'yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture, [System.Globalization.DateTimeStyles]::None, [ref]$dt)
  if (-not $ok) { $ok = [datetime]::TryParse($claimed.Trim(), [ref]$dt) }
  if (-not $ok) { return $false }
  $stale = 60
  try { $b = Read-TaskPilotBoard $Root; $stale = [int](Get-TaskPilotProp $b.Data.settings 'staleMinutes' 60) } catch { }
  if ($stale -lt 1) { $stale = 60 }
  return (((Get-Date) - $dt).TotalMinutes -lt $stale)
}

function Test-TaskPilotParallelCompatible($A, $B) {
  $fa = ConvertTo-TaskPilotCleanFolder ([string](Get-TaskPilotProp $A 'folder' ''))
  $fb = ConvertTo-TaskPilotCleanFolder ([string](Get-TaskPilotProp $B 'folder' ''))
  $la = $fa.ToLowerInvariant(); $lb = $fb.ToLowerInvariant()
  if (-not $la -or -not $lb) { if ($la -eq $lb) { return $false } }
  elseif ($la -eq $lb -or $la.StartsWith($lb + '/') -or $lb.StartsWith($la + '/')) { return $false }
  $ta = @(); $tb = @()
  foreach ($x in (([string](Get-TaskPilotProp $A 'tools' '')).ToLowerInvariant() -split ',')) { $v = $x.Trim(); if ($v) { $ta += $v } }
  foreach ($x in (([string](Get-TaskPilotProp $B 'tools' '')).ToLowerInvariant() -split ',')) { $v = $x.Trim(); if ($v) { $tb += $v } }
  foreach ($x in $ta) { if ($tb -contains $x) { return $false } }
  return $true
}

function Get-TaskPilotPolicyKind($Task) {
  $p = ([string](Get-TaskPilotProp $Task 'modelPolicy' 'free_daily')).Trim().ToLowerInvariant()
  if ($p -match '^paid$|^pago$|^go$') { return 'paid' }
  return 'free'
}
function Test-TaskPilotMixedPolicyPair($A, $B) {
  $ka = Get-TaskPilotPolicyKind $A
  $kb = Get-TaskPilotPolicyKind $B
  return (($ka -eq 'paid' -and $kb -eq 'free') -or ($ka -eq 'free' -and $kb -eq 'paid'))
}
function Get-TaskPilotActiveTaskCount([string]$Root, [string]$ExcludeId = "") {
  $count = 0
  try {
    $b = Read-TaskPilotBoard $Root
    foreach ($t in @(Get-TaskPilotTasks $b.Data)) {
      $id = [string](Get-TaskPilotProp $t 'id' '')
      if ($ExcludeId -and $id -ieq $ExcludeId) { continue }
      if (Test-TaskPilotActiveClaim $Root $t) { $count++ }
    }
  } catch { }
  return $count
}

function Test-TaskPilotBoardIntegrity($Data) {
  if ($null -eq $Data) { throw 'board integrity: empty task data' }
  $tasksProp = $Data.PSObject.Properties['tasks']
  if ($null -eq $tasksProp -or $null -eq $tasksProp.Value) { throw 'board integrity: tasks array missing' }
  $next = 1
  try { $next = [int](Get-TaskPilotProp $Data 'nextId' 1) } catch { throw 'board integrity: nextId is not a number' }
  if ($next -lt 1) { throw 'board integrity: nextId must be at least 1' }
  $seen = @{}
  $maxId = 0
  foreach ($t in @(Get-TaskPilotTasks $Data)) {
    $id = [string](Get-TaskPilotProp $t 'id' '')
    if ($id -notmatch '^T[0-9]+$') { throw ("board integrity: invalid task id '" + $id + "'") }
    $key = $id.ToLowerInvariant()
    if ($seen.ContainsKey($key)) { throw ('board integrity: duplicate task id ' + $id) }
    $seen[$key] = $true
    $num = [int]$id.Substring(1)
    if ($num -gt $maxId) { $maxId = $num }
    $st = [string](Get-TaskPilotProp $t 'state' '')
    if ($script:TaskPilotStates -notcontains $st) { throw ('board integrity: task ' + $id + ' has invalid state ' + $st) }
  }
  if ($next -le $maxId) { throw ('board integrity: nextId ' + $next + ' must be greater than max task id T' + $maxId) }
  return $true
}

function Get-TaskPilotTasks($Data) {
  $out = New-Object System.Collections.ArrayList
  if ($null -eq $Data) { return @() }
  $raw = Get-TaskPilotProp $Data 'tasks' $null
  if ($null -eq $raw) { return @() }
  foreach ($t in @($raw)) { if ($null -ne $t) { [void]$out.Add($t) } }
  return $out.ToArray()
}
function Find-TaskPilotTask($Data, [string]$Id) {
  if ([string]::IsNullOrWhiteSpace($Id)) { return $null }
  foreach ($t in @(Get-TaskPilotTasks $Data)) {
    if ([string](Get-TaskPilotProp $t 'id' '') -ieq $Id.Trim()) { return $t }
  }
  return $null
}
function Get-TaskPilotNextId($Data) {
  $max = 1
  $nx = Get-TaskPilotProp $Data 'nextId' 1
  try { $max = [int]$nx } catch { $max = 1 }
  if ($max -lt 1) { $max = 1 }
  foreach ($t in @(Get-TaskPilotTasks $Data)) {
    $id = [string](Get-TaskPilotProp $t 'id' '')
    if ($id -match '^T(\d+)$') {
      $n = [int]$Matches[1] + 1
      if ($n -gt $max) { $max = $n }
    }
  }
  Set-TaskPilotProp $Data 'nextId' ($max + 1)
  return ('T' + $max)
}
function ConvertTo-TaskPilotShortTitle([string]$Title, [string]$Requester = "") {
  $t = ([string]$Title).Trim()
  if (-not $t) { return '' }
  if ($Requester) {
    $rName = (([string]$Requester) -replace '<[^>]*>', '').Trim()
    if ($rName -and $t.StartsWith($rName, [System.StringComparison]::OrdinalIgnoreCase)) {
      $rest = $t.Substring($rName.Length).TrimStart()
      if ($rest -match '^[—–:-]\s*') { $rest = $rest.Substring($Matches[0].Length).Trim() }
      if ($rest) { $t = $rest }
    }
  }
  $m = [regex]::Match($t, '\s+[—–]\s+')
  if ($m.Success) {
    $head = $t.Substring(0, $m.Index).Trim()
    if ($head) { $t = $head }
  }
  if ($t.Length -gt 60) { $t = $t.Substring(0, 57).TrimEnd() + '...' }
  return $t
}
function ConvertTo-TaskPilotCleanFolder([string]$Folder) {
  if ([string]::IsNullOrWhiteSpace($Folder)) { return '' }
  $parts = @()
  foreach ($seg in ($Folder.Trim().Replace('\', '/').Trim('/') -split '/')) {
    $s = $seg.Trim()
    if ($s -and $s -ne '.' -and $s -ne '..') { $parts += $s }
  }
  return ($parts -join '/')
}

function Get-TaskPilotWorkInputs([string]$RootPath) {
  $workDir = Join-Path $RootPath 'Work'
  $out = New-Object System.Collections.ArrayList
  if (-not (Test-Path -LiteralPath $workDir -PathType Container)) { return @() }
  $workDir = (Resolve-Path -LiteralPath $workDir).Path
  $items = New-Object System.Collections.ArrayList
  $folderHasInput = @{}
  foreach ($f in @(Get-ChildItem -LiteralPath $workDir -Recurse -File -Force -ErrorAction SilentlyContinue)) {
    $rel = $f.FullName.Substring($workDir.Length).TrimStart([char[]]@('\','/')).Replace('\','/')
    if (-not $rel) { continue }
    $parts = $rel.Split('/')
    $inExample = $false
    for ($i = 0; $i -lt ($parts.Length - 1); $i++) { if ($parts[$i] -ieq 'Example') { $inExample = $true; break } }
    if ($inExample) { continue }
    $name = $f.Name
    if ($name.StartsWith('~$') -or $name.StartsWith('.') -or ($name -match '(?i)\.tmp$') -or ($name -match '(?i)\.taskpilot-done$')) { continue }
    $folder = ''
    if ($parts.Length -gt 1) { $folder = (($parts[0..($parts.Length - 2)]) -join '/') }
    $isRequest = ($name -match '^(?i)(request\.(txt|md)|_request\.txt)$')
    if (-not $isRequest) { $folderHasInput[$folder.ToLowerInvariant()] = $true }
    [void]$items.Add([pscustomobject]@{ File = $f; Rel = $rel; Folder = $folder; Name = $name; IsRequest = $isRequest })
  }
  foreach ($it in $items) {
    if ($it.IsRequest -and $folderHasInput.ContainsKey($it.Folder.ToLowerInvariant()) -and $folderHasInput[$it.Folder.ToLowerInvariant()]) { continue }
    $sha = ''
    try { $sha = (Get-FileHash -LiteralPath $it.File.FullName -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant() } catch { $sha = '' }
    $newest = $it.File.LastWriteTimeUtc
    try { if ($it.File.CreationTimeUtc -gt $newest) { $newest = $it.File.CreationTimeUtc } } catch { }
    [void]$out.Add([pscustomobject]@{
      Rel = $it.Rel; Folder = $it.Folder; Name = $it.Name; IsRequest = $it.IsRequest
      Size = [int64]$it.File.Length
      Modified = $it.File.LastWriteTimeUtc.ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
      Sha256 = $sha; NewestUtc = $newest; FullName = $it.File.FullName
    })
  }
  return @($out.ToArray())
}
function Get-TaskPilotWorkLedgerPath([string]$RootPath) { return (Join-Path $RootPath 'System/state/work-ledger.json') }
function Lock-TaskPilotWorkLedger([int]$TimeoutMs = 15000) {
  $m = New-Object System.Threading.Mutex($false, 'Local\TaskPilotWorkLedgerWrite')
  $got = $false
  try { $got = $m.WaitOne($TimeoutMs) } catch [System.Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) { try { $m.Dispose() } catch { }; throw 'TaskPilot work ledger is busy (timed out waiting for the write lock)' }
  return $m
}
function Unlock-TaskPilotWorkLedger($Mutex) {
  if ($null -eq $Mutex) { return }
  try { $Mutex.ReleaseMutex() } catch { }
  try { $Mutex.Dispose() } catch { }
}
function Read-TaskPilotWorkLedger([string]$RootPath) {
  $ledger = [ordered]@{ schema = 'taskpilot.work-ledger.v1'; updated = ''; files = [ordered]@{} }
  $p = Get-TaskPilotWorkLedgerPath $RootPath
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $ledger }
  try {
    $obj = Read-TaskPilotUtf8 $p | ConvertFrom-Json
    if ($obj -and $obj.schema) { $ledger.schema = [string]$obj.schema }
    if ($obj -and $obj.updated) { $ledger.updated = [string]$obj.updated }
    if ($obj -and $obj.files) {
      foreach ($pr in $obj.files.PSObject.Properties) {
        if ($null -eq $pr.Value) { continue }
        $entry = [ordered]@{}
        foreach ($q in $pr.Value.PSObject.Properties) {
          $val = $q.Value
          if ($val -is [datetime]) { $val = $val.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture) }
          $entry[$q.Name] = $val
        }
        $ledger.files[$pr.Name] = $entry
      }
    }
  } catch { }
  return $ledger
}
function Save-TaskPilotWorkLedger([string]$RootPath, $Ledger) {
  $p = Get-TaskPilotWorkLedgerPath $RootPath
  $snapDir = Join-Path (Join-Path (Join-Path $RootPath 'System') 'Archive') 'state-snapshots'
  if (Test-Path -LiteralPath $p -PathType Leaf) {
    if (-not (Test-Path -LiteralPath $snapDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $snapDir) }
    $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
    $snap = Join-Path $snapDir ('work-ledger-' + $stamp + '.json')
    $n = 2
    while (Test-Path -LiteralPath $snap) { $snap = Join-Path $snapDir ('work-ledger-' + $stamp + '-' + $n + '.json'); $n++ }
    try { Copy-Item -LiteralPath $p -Destination $snap -Force } catch { }
  }
  $Ledger['updated'] = Get-TaskPilotNowText
  Write-TaskPilotFileAtomic $p ((ConvertTo-Json -InputObject $Ledger -Depth 12) + "`n")
  try { Sync-TaskPilotWorkDoneMarkers $RootPath } catch { }
}
function Get-TaskPilotWorkDoneMarkerPath([string]$RootPath, [string]$Rel) {
  if ([string]::IsNullOrWhiteSpace($Rel)) { return '' }
  $parts = @($Rel.Replace('\','/').Split('/'))
  foreach ($seg in $parts) { if (-not $seg -or $seg -eq '.' -or $seg -eq '..') { return '' } }
  $p = Join-Path $RootPath 'Work'
  foreach ($seg in $parts) { $p = Join-Path $p $seg }
  return ($p + '.taskpilot-done')
}
function Sync-TaskPilotWorkDoneMarkers([string]$RootPath) {
  $ledger = Read-TaskPilotWorkLedger $RootPath
  $inputs = @(Get-TaskPilotWorkInputs $RootPath)
  $byRel = @{}
  foreach ($inp in $inputs) { $byRel[$inp.Rel] = $inp }
  foreach ($key in @($ledger.files.Keys)) {
    $entry = $ledger.files[$key]
    $marker = Get-TaskPilotWorkDoneMarkerPath $RootPath ([string]$key)
    if (-not $marker) { continue }
    $state = ([string](Get-TaskPilotProp $entry 'state' '')).ToUpperInvariant()
    $inp = $null
    if ($byRel.ContainsKey([string]$key)) { $inp = $byRel[[string]$key] }
    $want = $false; $json = ''
    if ($state -eq 'DONE' -and $null -ne $inp -and (Test-TaskPilotLedgerFingerprint $entry $inp)) {
      $outs = @(Get-TaskPilotProp $entry 'outputs' @())
      if (Test-TaskPilotWorkOutputs $RootPath $outs) {
        $want = $true
        $rec = [ordered]@{
          schema = 'taskpilot.work-done.v1'
          file = [string]$key
          task = [string](Get-TaskPilotProp $entry 'task' '')
          sha256 = [string](Get-TaskPilotProp $entry 'sha256' '')
          size = [int64](Get-TaskPilotProp $entry 'size' 0)
          modified = [string](Get-TaskPilotProp $entry 'modified' '')
          outputs = @($outs)
          doneAt = [string](Get-TaskPilotProp $entry 'updatedAt' '')
        }
        $json = (ConvertTo-Json -InputObject $rec -Depth 6) + "`n"
      }
    }
    if ($want) {
      $cur = ''
      if (Test-Path -LiteralPath $marker -PathType Leaf) { try { $cur = Read-TaskPilotUtf8 $marker } catch { $cur = '' } }
      if ($cur -ne $json) { try { Write-TaskPilotFileAtomic $marker $json } catch { } }
    } elseif (Test-Path -LiteralPath $marker -PathType Leaf) {
      $ours = $false
      try {
        $m = Read-TaskPilotUtf8 $marker | ConvertFrom-Json
        if ([string](Get-TaskPilotProp $m 'schema' '') -eq 'taskpilot.work-done.v1') { $ours = $true }
      } catch { $ours = $false }
      if ($ours) { try { Remove-Item -LiteralPath $marker -Force -ErrorAction SilentlyContinue } catch { } }
    }
  }
}
function Update-TaskPilotWorkLedger([string]$RootPath, [scriptblock]$Mutator) {
  $mutex = Lock-TaskPilotWorkLedger
  try {
    $ledger = Read-TaskPilotWorkLedger $RootPath
    $changed = & $Mutator $ledger
    if ($changed) { Save-TaskPilotWorkLedger $RootPath $ledger }
    return [bool]$changed
  } finally { Unlock-TaskPilotWorkLedger $mutex }
}
function ConvertTo-TaskPilotOutputList([string]$OutputsCsv) {
  $out = New-Object System.Collections.ArrayList
  if ([string]::IsNullOrWhiteSpace($OutputsCsv)) { return @() }
  foreach ($raw in @($OutputsCsv -split '[,;]' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
    $rel = ([string]$raw).Replace('\','/').Trim().TrimStart('/')
    if ($rel -match '(?i)^Done/') { $rel = $rel.Substring(5) }
    if ($rel -and -not ($out -contains $rel)) { [void]$out.Add($rel) }
  }
  return @($out.ToArray())
}
function Test-TaskPilotWorkOutputs([string]$RootPath, $Outputs) {
  if ($null -eq $Outputs) { return $false }
  $list = @($Outputs)
  if ($list.Count -eq 0) { return $false }
  $doneRoot = Join-Path $RootPath 'Done'
  foreach ($o in $list) {
    $rel = ([string]$o).Trim()
    if ([string]::IsNullOrWhiteSpace($rel)) { return $false }
    $path = Join-Path $doneRoot ($rel.Replace('\','/'))
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return $false }
  }
  return $true
}
function ConvertTo-TaskPilotModifiedKey([string]$Value) {
  $v = ([string]$Value).Trim()
  if (-not $v) { return '' }
  try {
    $styles = [System.Globalization.DateTimeStyles]::AdjustToUniversal -bor [System.Globalization.DateTimeStyles]::AssumeUniversal
    $dt = [datetime]::Parse($v, [System.Globalization.CultureInfo]::InvariantCulture, $styles)
    return $dt.ToUniversalTime().ToString('yyyy-MM-ddTHH:mm:ssZ', [System.Globalization.CultureInfo]::InvariantCulture)
  } catch { return $v }
}
function Test-TaskPilotLedgerFingerprint($Entry, $WorkFile) {
  if ($null -eq $Entry -or $null -eq $WorkFile) { return $false }
  $entrySha = ([string](Get-TaskPilotProp $Entry 'sha256' '')).Trim().ToLowerInvariant()
  $inputSha = ([string](Get-TaskPilotProp $WorkFile 'Sha256' '')).Trim().ToLowerInvariant()
  if ($entrySha) { return ($inputSha -and $entrySha -eq $inputSha) }
  $sameSize = ($null -ne (Get-TaskPilotProp $Entry 'size' $null)) -and ([int64](Get-TaskPilotProp $Entry 'size' 0) -eq [int64](Get-TaskPilotProp $WorkFile 'Size' 0))
  $sameMod = ((ConvertTo-TaskPilotModifiedKey ([string](Get-TaskPilotProp $Entry 'modified' ''))) -eq (ConvertTo-TaskPilotModifiedKey ([string](Get-TaskPilotProp $WorkFile 'Modified' ''))))
  return ($sameSize -and $sameMod)
}
function Test-TaskPilotWorkFileInFolder([string]$Rel, [string]$Folder) {
  $f = ConvertTo-TaskPilotCleanFolder $Folder
  if ($f) { return $Rel.StartsWith($f + '/', [System.StringComparison]::OrdinalIgnoreCase) }
  return ($Rel -notmatch '/')
}
function Update-TaskPilotWorkLedgerForTask([string]$RootPath, [string]$TaskId, [string]$State, [string]$OutputsCsv = "") {
  if ([string]::IsNullOrWhiteSpace($TaskId)) { return }
  $targetState = if ($State -eq 'REVIEW') { 'DONE' } else { $State }
  $outList = @(ConvertTo-TaskPilotOutputList $OutputsCsv)
  $now = Get-TaskPilotNowText
  [void](Update-TaskPilotWorkLedger $RootPath {
    param($ledger)
    $changed = $false
    foreach ($key in @($ledger.files.Keys)) {
      $e = $ledger.files[$key]
      if ([string](Get-TaskPilotProp $e 'task' '') -ine $TaskId) { continue }
      $eChanged = $false
      if ([string](Get-TaskPilotProp $e 'state' '') -ne $targetState) { $e['state'] = $targetState; $eChanged = $true }
      if ($targetState -eq 'DONE' -and $outList.Count -gt 0) {
        $oldOut = @(Get-TaskPilotProp $e 'outputs' @())
        if ((@($oldOut) -join '|') -ne (@($outList) -join '|')) { $e['outputs'] = @($outList); $eChanged = $true }
      } elseif ($targetState -ne 'DONE') {
        $oldOut = @(Get-TaskPilotProp $e 'outputs' @())
        if ($oldOut.Count -gt 0) { $e['outputs'] = @(); $eChanged = $true }
      }
      if ($eChanged) {
        $e['updatedAt'] = $now
        $changed = $true
      }
    }
    return $changed
  })
}
function Link-TaskPilotWorkInputsToTask([string]$RootPath, $Task) {
  $id = [string](Get-TaskPilotProp $Task 'id' '')
  if (-not $id) { return }
  $folder = ConvertTo-TaskPilotCleanFolder ([string](Get-TaskPilotProp $Task 'folder' ''))
  $inputs = @(Get-TaskPilotWorkInputs $RootPath | Where-Object { Test-TaskPilotWorkFileInFolder $_.Rel $folder })
  if ($inputs.Count -eq 0) { return }
  $now = Get-TaskPilotNowText
  $settledCut = (Get-Date).ToUniversalTime().AddMinutes(-15)
  [void](Update-TaskPilotWorkLedger $RootPath {
    param($ledger)
    $changed = $false
    foreach ($inp in $inputs) {
      $old = $null
      if ($ledger.files.Contains($inp.Rel)) { $old = $ledger.files[$inp.Rel] }
      $sameTask = ($null -ne $old -and ([string](Get-TaskPilotProp $old 'task' '') -ieq $id))
      if (-not $sameTask -and $null -ne $inp.NewestUtc -and $inp.NewestUtc -gt $settledCut) { continue }
      if ($null -ne $old) {
        $ot = [string](Get-TaskPilotProp $old 'task' '')
        $os = [string](Get-TaskPilotProp $old 'state' '')
        if ($ot -and $ot -ine $id) { continue }
        if ($os -eq 'DONE' -and (Test-TaskPilotLedgerFingerprint $old $inp) -and (Test-TaskPilotWorkOutputs $RootPath (Get-TaskPilotProp $old 'outputs' @()))) { continue }
        if ($os -eq 'CANCELLED' -and (Test-TaskPilotLedgerFingerprint $old $inp)) { continue }
      }
      $ledger.files[$inp.Rel] = [ordered]@{ task = $id; state = 'IN_PROGRESS'; size = [int64]$inp.Size; modified = [string]$inp.Modified; sha256 = [string]$inp.Sha256; outputs = @(); updatedAt = $now }
      $changed = $true
    }
    return $changed
  })
}
function Sync-TaskPilotWorkLedgerFromBoard([string]$RootPath) {
  $board = Read-TaskPilotBoard $RootPath
  $ledger = Read-TaskPilotWorkLedger $RootPath
  $linked = @{}
  foreach ($key in @($ledger.files.Keys)) {
    $tid = [string](Get-TaskPilotProp $ledger.files[$key] 'task' '')
    if ($tid) { $linked[$tid] = $true }
  }
  foreach ($t in @(Get-TaskPilotTasks $board.Data)) {
    $id = [string](Get-TaskPilotProp $t 'id' '')
    if (-not $id -or -not $linked.ContainsKey($id)) { continue }
    $state = ([string](Get-TaskPilotProp $t 'state' '')).ToUpperInvariant()
    if ($state -eq 'DONE' -or $state -eq 'REVIEW') {
      $out = [string](Get-TaskPilotProp $t 'output' '')
      $outList = @(ConvertTo-TaskPilotOutputList $out)
      if ($outList.Count -gt 0 -and (Test-TaskPilotWorkOutputs $RootPath $outList)) {
        Update-TaskPilotWorkLedgerForTask $RootPath $id 'DONE' $out
      }
    } elseif ($state -eq 'CANCELLED') {
      Update-TaskPilotWorkLedgerForTask $RootPath $id 'CANCELLED'
    } elseif ($state -eq 'BLOCKED') {
      Update-TaskPilotWorkLedgerForTask $RootPath $id 'BLOCKED'
    } elseif ($state -eq 'REOPEN' -or $state -eq 'NEW') {
      Update-TaskPilotWorkLedgerForTask $RootPath $id 'PENDING'
    } elseif ($state -eq 'STARTED' -or $state -eq 'IN_PROGRESS') {
      Update-TaskPilotWorkLedgerForTask $RootPath $id 'IN_PROGRESS'
    }
  }
}
function New-TaskPilotDropInProps([string]$RootPath, [string]$Folder, $Inputs, [string]$Notes) {
  $inputs = @($Inputs)
  $requestInput = $null
  foreach ($inp in $inputs) { if ($inp.IsRequest) { $requestInput = $inp; break } }
  $nonReq = @($inputs | Where-Object { -not $_.IsRequest })
  $rels = @($inputs | ForEach-Object { $_.Rel })
  $reqText = ''
  if ($null -ne $requestInput) { try { $reqText = (Read-TaskPilotUtf8 $requestInput.FullName).Trim() } catch { $reqText = '' } }
  if (-not $reqText) {
    $rdir = Join-Path $RootPath 'Work'
    if ($Folder) { foreach ($seg in ($Folder -split '/')) { $rdir = Join-Path $rdir $seg } }
    foreach ($rn in @('request.txt','request.md','_request.txt')) {
      $rp = Join-Path $rdir $rn
      if (Test-Path -LiteralPath $rp -PathType Leaf) {
        try { $reqText = (Read-TaskPilotUtf8 $rp).Trim() } catch { $reqText = '' }
        if ($reqText) { break }
      }
    }
  }
  $fileList = (@($rels | ForEach-Object { 'Work/' + $_ }) -join ', ')
  if (-not $reqText) {
    $reqText = 'Process ' + $fileList + ' following the folder instructions, examples and templates.'
  } elseif ($nonReq.Count -gt 0) {
    $reqText = $reqText + "`n`nFiles: " + $fileList
  }
  $title = ''
  if ($Folder) {
    $leaf = [string](($Folder -split '/')[-1])
    if ($nonReq.Count -eq 1 -and $null -eq $requestInput) { $title = [System.IO.Path]::GetFileNameWithoutExtension($nonReq[0].Name) }
    elseif ($nonReq.Count -eq 0 -and $null -ne $requestInput) { $title = $leaf + ' request' }
    else { $title = $leaf }
  } else {
    if ($nonReq.Count -eq 1) { $title = [System.IO.Path]::GetFileNameWithoutExtension($nonReq[0].Name) } else { $title = 'Work request' }
  }
  $title = ConvertTo-TaskPilotShortTitle $title ''
  if ([string]::IsNullOrWhiteSpace($title)) { $title = 'Work drop-in' }
  $codeExt = @('.py','.js','.ts','.tsx','.jsx','.ps1','.sh','.bash','.cs','.java','.c','.h','.cpp','.hpp','.rs','.go','.rb','.php','.sql','.html','.css','.json','.yaml','.yml','.xml','.bat','.cmd','.vbs')
  $code = 0; $other = 0
  foreach ($inp in $nonReq) {
    $ext = [System.IO.Path]::GetExtension($inp.Name).ToLowerInvariant()
    if ($codeExt -contains $ext) { $code++ } else { $other++ }
  }
  $type = if ($code -gt 0 -and $other -eq 0) { 'CODE' } elseif ($code -gt 0 -and $other -gt 0) { 'MIXED' } else { 'DOC' }
  $doneDir = if ($Folder) { 'Done/' + $Folder } else { 'Done/' }
  $criteria = 'Deliverables follow the request and folder instructions/examples; output files exist in ' + $doneDir + ' (never Work/, Example/ or request.*).'
  return @{
    title = $title; folder = $Folder; request = $reqText; criteria = $criteria
    type = $type; template = 'blank'; priority = 'Normal'; notes = $Notes
  }
}
$script:TaskPilotDropInMutator = {
  param($data, $ctx)
  $created = New-Object System.Collections.ArrayList
  foreach ($g in @($ctx.Groups)) {
    $task = New-TaskPilotTask $data $g.Props $ctx.Root
    [void]$created.Add($task)
  }
  return @($created.ToArray())
}
function Sync-TaskPilotDropInTasks([string]$RootPath, [datetime]$Now = (Get-Date), [switch]$RunNow, [switch]$DryRun) {
  $board = Read-TaskPilotBoard $RootPath
  $ledger = Read-TaskPilotWorkLedger $RootPath
  $inputs = @(Get-TaskPilotWorkInputs $RootPath)
  $openStates = @('NEW','STARTED','IN_PROGRESS','REOPEN','REVIEW','BLOCKED')
  $tasks = @(Get-TaskPilotTasks $board.Data)
  $taskById = @{}
  foreach ($t in $tasks) { $tid = [string](Get-TaskPilotProp $t 'id' ''); if ($tid) { $taskById[$tid] = $t } }
  $cut = $Now.ToUniversalTime().AddMinutes(-15)
  $pending = New-Object System.Collections.ArrayList
  foreach ($inp in $inputs) {
    if (-not $RunNow -and $null -ne $inp.NewestUtc -and ($inp.NewestUtc -gt $cut)) { continue }
    $entry = $null
    if ($ledger.files.Contains($inp.Rel)) { $entry = $ledger.files[$inp.Rel] }
    $fpOk = $false
    if ($null -ne $entry) { $fpOk = Test-TaskPilotLedgerFingerprint $entry $inp }
    if ($null -ne $entry) {
      $st = ([string](Get-TaskPilotProp $entry 'state' '')).ToUpperInvariant()
      if ($st -eq 'DONE' -and $fpOk -and (Test-TaskPilotWorkOutputs $RootPath (Get-TaskPilotProp $entry 'outputs' @()))) { continue }
      if ($st -eq 'CANCELLED' -and $fpOk) { continue }
      $tid = [string](Get-TaskPilotProp $entry 'task' '')
      if ($tid -and $taskById.ContainsKey($tid) -and $fpOk) {
        $tstate = ([string](Get-TaskPilotProp $taskById[$tid] 'state' '')).ToUpperInvariant()
        if ($openStates -contains $tstate) { continue }
      }
    }
    [void]$pending.Add([pscustomobject]@{ Input = $inp; Entry = $entry; Folder = $inp.Folder })
  }
  if ($pending.Count -eq 0) { return @() }
  $groups = @{}
  foreach ($p in $pending) {
    $gk = ([string]$p.Folder).ToLowerInvariant()
    if (-not $groups.ContainsKey($gk)) { $groups[$gk] = New-Object System.Collections.ArrayList }
    [void]$groups[$gk].Add($p)
  }
  $toCreate = New-Object System.Collections.ArrayList
  $existingGroups = New-Object System.Collections.ArrayList
  foreach ($gk in @($groups.Keys | Sort-Object)) {
    $items = @($groups[$gk].ToArray() | Sort-Object { $_.Input.Rel })
    $inpList = @($items | ForEach-Object { $_.Input })
    $rels = @($items | ForEach-Object { $_.Input.Rel })
    $folder = ConvertTo-TaskPilotCleanFolder ([string]$items[0].Input.Folder)
    $notes = 'Auto drop-in: ' + ($rels -join ', ')
    $match = $null
    foreach ($t in $tasks) {
      if ([string](Get-TaskPilotProp $t 'notes' '') -eq $notes -and ((ConvertTo-TaskPilotCleanFolder ([string](Get-TaskPilotProp $t 'folder' ''))) -ieq $folder)) {
        $ts = ([string](Get-TaskPilotProp $t 'state' '')).ToUpperInvariant()
        if ($openStates -contains $ts) { $match = $t; break }
      }
    }
    if ($null -ne $match) {
      [void]$existingGroups.Add([pscustomobject]@{ TaskId = [string](Get-TaskPilotProp $match 'id' ''); Items = $items })
      continue
    }
    $props = New-TaskPilotDropInProps $RootPath $folder $inpList $notes
    [void]$toCreate.Add([pscustomobject]@{ Props = $props; Items = $items; Folder = $folder })
  }
  if ($DryRun) {
    $planned = @()
    foreach ($g in $toCreate) { $planned += [pscustomobject]@{ Folder = $g.Folder; Title = $g.Props['title']; Request = $g.Props['request'] } }
    return @($planned)
  }
  $createdTasks = @()
  if ($toCreate.Count -gt 0) {
    $tx = Invoke-TaskPilotBoardTransaction -Root $RootPath -Mutator $script:TaskPilotDropInMutator -Context @{ Root = $RootPath; Groups = @($toCreate.ToArray()) }
    $createdTasks = @($tx.Result)
  }
  $links = New-Object System.Collections.ArrayList
  $createdOut = New-Object System.Collections.ArrayList
  for ($i = 0; $i -lt $createdTasks.Count; $i++) {
    if ($i -lt $toCreate.Count) {
      $t = $createdTasks[$i]
      [void]$links.Add([pscustomobject]@{ TaskId = [string](Get-TaskPilotProp $t 'id' ''); Items = $toCreate[$i].Items })
      [void]$createdOut.Add($t)
    }
  }
  foreach ($eg in $existingGroups) { [void]$links.Add([pscustomobject]@{ TaskId = $eg.TaskId; Items = $eg.Items }) }
  if ($links.Count -gt 0) {
    $nowText = $Now.ToString('yyyy-MM-dd HH:mm', [System.Globalization.CultureInfo]::InvariantCulture)
    [void](Update-TaskPilotWorkLedger $RootPath {
      param($ledg)
      $changed = $false
      foreach ($lk in $links) {
        foreach ($it in @($lk.Items)) {
          $inp = $it.Input
          $ledg.files[$inp.Rel] = [ordered]@{ task = [string]$lk.TaskId; state = 'PENDING'; size = [int64]$inp.Size; modified = [string]$inp.Modified; sha256 = [string]$inp.Sha256; outputs = @(); updatedAt = $nowText }
          $changed = $true
        }
      }
      return $changed
    })
  }
  return @($createdOut.ToArray())
}
function Get-TaskPilotTemplateReviewDefault([string]$RootPath, [string]$TemplateId) {
  if ([string]::IsNullOrWhiteSpace($RootPath) -or [string]::IsNullOrWhiteSpace($TemplateId)) { return $false }
  $tp = Join-Path (Join-Path $RootPath 'System') 'task_templates.json'
  if (-not (Test-Path -LiteralPath $tp -PathType Leaf)) { return $false }
  try {
    $tpls = Read-TaskPilotUtf8 $tp | ConvertFrom-Json
    foreach ($t in @($tpls)) {
      if ($null -ne $t -and [string](Get-TaskPilotProp $t 'id' '') -ieq $TemplateId) {
        return (ConvertTo-TaskPilotBool (Get-TaskPilotProp $t 'requiresReview' $false))
      }
    }
  } catch { }
  return $false
}
function New-TaskPilotTask($Data, [hashtable]$Props, [string]$RootPath = "") {
  $now = Get-TaskPilotNowText
  $title = [string]$Props['title']
  if ([string]::IsNullOrWhiteSpace($title)) { throw 'title is required' }
  $priority = if ($Props.ContainsKey('priority') -and $Props['priority']) { [string]$Props['priority'] } else { 'Normal' }
  if (@('High','Normal','Low') -notcontains $priority) { throw 'priority must be High, Normal or Low' }
  $type = if ($Props.ContainsKey('type') -and $Props['type']) { [string]$Props['type'] } else { 'DOC' }
  if (@('DOC','CODE','MIXED') -notcontains $type) { throw 'type must be DOC, CODE or MIXED' }
  $template = if ($Props.ContainsKey('template') -and $Props['template']) { [string]$Props['template'] } else { 'blank' }
  $folder = ConvertTo-TaskPilotCleanFolder ([string]$(if ($Props.ContainsKey('folder')) { $Props['folder'] } else { '' }))
  $notBefore = if ($Props.ContainsKey('notBefore') -and $Props['notBefore']) { [string]$Props['notBefore'] } else { '' }
  $requester = if ($Props.ContainsKey('requester') -and $Props['requester']) { [string]$Props['requester'] } else { '' }
  $title = ConvertTo-TaskPilotShortTitle $title $requester
  if ([string]::IsNullOrWhiteSpace($title)) { throw 'title is required' }
  $tools = if ($Props.ContainsKey('tools') -and $Props['tools']) { [string]$Props['tools'] } else { '' }
  $request = if ($Props.ContainsKey('request') -and $Props['request']) { [string]$Props['request'] } else { '' }
  $criteria = if ($Props.ContainsKey('criteria') -and $Props['criteria']) { [string]$Props['criteria'] } else { '' }
  $notes = if ($Props.ContainsKey('notes') -and $Props['notes']) { [string]$Props['notes'] } else { '' }
  $review = $false
  if ($Props.ContainsKey('requiresReview')) { $review = ConvertTo-TaskPilotBool $Props['requiresReview'] }
  elseif ($RootPath) { $review = Get-TaskPilotTemplateReviewDefault $RootPath $template }
  $defaultAgent = 'copilot'
  try {
    $au = Get-TaskPilotProp (Get-TaskPilotProp $Data 'settings' $null) 'automation' $null
    $da = [string](Get-TaskPilotProp $au 'defaultAgent' '')
    if (-not [string]::IsNullOrWhiteSpace($da)) { $defaultAgent = $da.Trim() }
  } catch { }
  $agent = if ($Props.ContainsKey('agent') -and -not [string]::IsNullOrWhiteSpace([string]$Props['agent'])) { ([string]$Props['agent']).Trim() } else { $defaultAgent }
  $model = if ($Props.ContainsKey('model') -and $Props['model']) { ([string]$Props['model']).Trim() } else { '' }
  $session = if ($Props.ContainsKey('session') -and $Props['session']) { ([string]$Props['session']).Trim() } else { '' }
  $modelPolicy = if ($Props.ContainsKey('modelPolicy') -and $Props['modelPolicy']) { ([string]$Props['modelPolicy']).Trim().ToLowerInvariant() } else { 'free_daily' }
  if ($modelPolicy -match '^pago$|^paid$|^go$') { $modelPolicy = 'paid' }
  elseif (@('free_daily','normal','normal_only','free','free_unlimited') -contains $modelPolicy) { $modelPolicy = 'free_daily' }
  else { throw 'modelPolicy must be free_daily or paid' }
  $modelFree = if ($Props.ContainsKey('modelFree') -and $Props['modelFree']) { ([string]$Props['modelFree']).Trim() } else { '' }
  $modelGo = if ($Props.ContainsKey('modelGo') -and $Props['modelGo']) { ([string]$Props['modelGo']).Trim() } else { '' }
  $modelUnlimited = if ($Props.ContainsKey('modelUnlimited') -and $Props['modelUnlimited']) { ([string]$Props['modelUnlimited']).Trim() } else { '' }
  $id = Get-TaskPilotNextId $Data
  $task = [pscustomobject]([ordered]@{
    id = $id
    title = $title.Trim()
    template = $template
    state = 'NEW'
    type = $type
    folder = $folder
    tools = $tools
    requester = $requester
    fields = [pscustomobject]@{}
    sites = @()
    notes = $notes
    images = @()
    priority = $priority
    notBefore = $notBefore
    request = $request
    criteria = $criteria
    reopenNote = ''
    output = ''
    lastProgress = ''
    missing = ''
    checkpoint = ''
    attempts = 0
    failures = 0
    checkpointReady = $false
    claimedAt = ''
    retryAfter = ''
    archivedAt = ''
    createdAt = $now
    updatedAt = $now
    requiresReview = $review
    agent = $agent
    model = $model
    session = $session
    modelPolicy = $modelPolicy
    modelFree = $modelFree
    modelGo = $modelGo
    modelUnlimited = $modelUnlimited
  })
  $list = New-Object System.Collections.ArrayList
  foreach ($t in @(Get-TaskPilotTasks $Data)) { [void]$list.Add($t) }
  [void]$list.Add($task)
  Set-TaskPilotProp $Data 'tasks' @($list.ToArray())
  return $task
}
function Get-TaskPilotSummary($Task) {
  $keys = @('id','title','template','state','type','folder','tools','requester','priority','notBefore','request','criteria','reopenNote','output','lastProgress','missing','checkpoint','checkpointReady','attempts','failures','claimedAt','retryAfter','archivedAt','createdAt','updatedAt','requiresReview','agent','model','session','modelPolicy','modelFree','modelGo','modelUnlimited')
  $o = [ordered]@{}
  foreach ($k in $keys) { $o[$k] = Get-TaskPilotProp $Task $k $null }
  return $o
}

function Get-TaskPilotSnapshotRoot([string]$Root) {
  return (Join-Path (Join-Path (Join-Path $Root 'System') 'Archive') 'index-snapshots')
}
function ConvertTo-TaskPilotHandoverText([string]$Text) {
  if ($null -eq $Text) { return '' }
  return $Text.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}
function Get-TaskPilotHandoverPath([string]$Root, $Task) {
  $folder = ConvertTo-TaskPilotCleanFolder ([string](Get-TaskPilotProp $Task 'folder' ''))
  $id = [string](Get-TaskPilotProp $Task 'id' 'task')
  $safeId = ($id -replace '[^A-Za-z0-9._-]', '_')
  if (-not $safeId) { $safeId = 'task' }
  $dir = Join-Path $Root 'Done'
  if ($folder) {
    foreach ($seg in ($folder -split '/')) { $dir = Join-Path $dir $seg }
  }
  return (Join-Path $dir ($safeId + '.handover.md'))
}
function New-TaskPilotHandoverText([string]$Root, $Task, $Data) {
  $id = [string](Get-TaskPilotProp $Task 'id' '')
  $title = [string](Get-TaskPilotProp $Task 'title' '')
  $state = [string](Get-TaskPilotProp $Task 'state' '')
  $lines = New-Object System.Collections.ArrayList
  [void]$lines.Add($script:TaskPilotHandoverMarker)
  [void]$lines.Add('')
  [void]$lines.Add('# TaskPilot handover - ' + $id)
  [void]$lines.Add('')
  [void]$lines.Add('- Title: ' + (ConvertTo-TaskPilotHandoverText $title))
  [void]$lines.Add('- State: ' + $state)
  [void]$lines.Add('- Folder: ' + (ConvertTo-TaskPilotHandoverText ([string](Get-TaskPilotProp $Task 'folder' ''))))
  [void]$lines.Add('- Template: ' + [string](Get-TaskPilotProp $Task 'template' ''))
  [void]$lines.Add('- Type: ' + [string](Get-TaskPilotProp $Task 'type' ''))
  [void]$lines.Add('- Priority: ' + [string](Get-TaskPilotProp $Task 'priority' ''))
  [void]$lines.Add('- Requested by: ' + (ConvertTo-TaskPilotHandoverText ([string](Get-TaskPilotProp $Task 'requester' ''))))
  [void]$lines.Add('- Tools: ' + (ConvertTo-TaskPilotHandoverText ([string](Get-TaskPilotProp $Task 'tools' ''))))
  [void]$lines.Add('- Requires review: ' + $(if (ConvertTo-TaskPilotBool (Get-TaskPilotProp $Task 'requiresReview' $false)) { 'yes' } else { 'no' }))
  [void]$lines.Add('- Created: ' + [string](Get-TaskPilotProp $Task 'createdAt' ''))
  [void]$lines.Add('- Updated: ' + [string](Get-TaskPilotProp $Task 'updatedAt' ''))
  [void]$lines.Add('- Generated: ' + (Get-TaskPilotNowText))
  [void]$lines.Add('')
  [void]$lines.Add('## Request')
  [void]$lines.Add('')
  $req = [string](Get-TaskPilotProp $Task 'request' '')
  [void]$lines.Add($(if ($req.Trim()) { ConvertTo-TaskPilotHandoverText $req.Trim() } else { '(none recorded on the board)' }))
  [void]$lines.Add('')
  [void]$lines.Add('## Acceptance criteria')
  [void]$lines.Add('')
  $crit = [string](Get-TaskPilotProp $Task 'criteria' '')
  [void]$lines.Add($(if ($crit.Trim()) { ConvertTo-TaskPilotHandoverText $crit.Trim() } else { '(none recorded)' }))
  [void]$lines.Add('')
  [void]$lines.Add('## Outputs')
  [void]$lines.Add('')
  $out = [string](Get-TaskPilotProp $Task 'output' '')
  if ($out.Trim()) {
    foreach ($item in ($out -split ',')) {
      $v = $item.Trim()
      if ($v) { [void]$lines.Add('- Done/' + (ConvertTo-TaskPilotHandoverText $v.TrimStart('/'))) }
    }
  } else {
    [void]$lines.Add('- (no output path recorded)')
  }
  [void]$lines.Add('')
  $fields = Get-TaskPilotProp $Task 'fields' $null
  if ($null -ne $fields) {
    $fieldLines = New-Object System.Collections.ArrayList
    foreach ($p in $fields.PSObject.Properties) {
      if ($null -ne $p.Value -and -not [string]::IsNullOrWhiteSpace([string]$p.Value)) { [void]$fieldLines.Add('- ' + $p.Name + ': ' + (ConvertTo-TaskPilotHandoverText ([string]$p.Value))) }
    }
    if ($fieldLines.Count -gt 0) {
      [void]$lines.Add('## Template fields')
      [void]$lines.Add('')
      foreach ($fl in $fieldLines) { [void]$lines.Add($fl) }
      [void]$lines.Add('')
    }
  }
  # Inputs from the Work ledger, if present.
  $ledgerPath = Join-Path (Join-Path (Join-Path $Root 'System') 'state') 'work-ledger.json'
  if (Test-Path -LiteralPath $ledgerPath -PathType Leaf) {
    try {
      $ledger = Read-TaskPilotUtf8 $ledgerPath | ConvertFrom-Json
      $files = Get-TaskPilotProp $ledger 'files' $null
      $inputLines = New-Object System.Collections.ArrayList
      if ($null -ne $files) {
        foreach ($fp in $files.PSObject.Properties) {
          $entry = $fp.Value
          if ([string](Get-TaskPilotProp $entry 'task' '') -ieq $id) {
            $sz = Get-TaskPilotProp $entry 'size' ''
            $mod = Get-TaskPilotProp $entry 'modified' ''
            $st = Get-TaskPilotProp $entry 'state' ''
            $extra = @()
            if ($st) { $extra += 'state=' + [string]$st }
            if ($sz) { $extra += 'size=' + [string]$sz }
            if ($mod) { $extra += 'modified=' + [string]$mod }
            $suffix = if ($extra.Count -gt 0) { ' (' + ($extra -join ', ') + ')' } else { '' }
            [void]$inputLines.Add('- ' + (ConvertTo-TaskPilotHandoverText $fp.Name) + $suffix)
          }
        }
      }
      if ($inputLines.Count -gt 0) {
        [void]$lines.Add('## Inputs (Work ledger)')
        [void]$lines.Add('')
        foreach ($il in $inputLines) { [void]$lines.Add($il) }
        [void]$lines.Add('')
      }
    } catch { }
  }
  $toolLines = New-Object System.Collections.ArrayList
  $softDir = Join-Path (Join-Path $Root 'System') 'Software'
  if (Test-Path -LiteralPath $softDir -PathType Container) {
    foreach ($mf in @(Get-ChildItem -LiteralPath $softDir -Filter '*.json' -File -ErrorAction SilentlyContinue)) {
      if ($mf.Name -ieq 'mcp.json') { continue }
      try {
        $mj = Read-TaskPilotUtf8 $mf.FullName | ConvertFrom-Json
        $tn = [string](Get-TaskPilotProp $mj 'tool' '')
        $tv = [string](Get-TaskPilotProp $mj 'version' '')
        if ($tn) { [void]$toolLines.Add('- ' + $tn + $(if ($tv) { ' ' + $tv } else { '' })) }
      } catch { }
    }
  }
  if ($toolLines.Count -gt 0) {
    [void]$lines.Add('## Installed tools (System/Software manifests)')
    [void]$lines.Add('')
    foreach ($tl in $toolLines) { [void]$lines.Add($tl) }
    [void]$lines.Add('')
  }
  [void]$lines.Add('## Progress and notes')
  [void]$lines.Add('')
  $progress = [string](Get-TaskPilotProp $Task 'lastProgress' '')
  $reopen = [string](Get-TaskPilotProp $Task 'reopenNote' '')
  [void]$lines.Add($(if ($progress.Trim()) { ConvertTo-TaskPilotHandoverText $progress.Trim() } else { '(no progress notes)' }))
  if ($reopen.Trim()) {
    [void]$lines.Add('')
    [void]$lines.Add('Reopen note: ' + (ConvertTo-TaskPilotHandoverText $reopen.Trim()))
  }
  [void]$lines.Add('')
  return ($lines -join "`n")
}
function Sync-TaskPilotHandovers {
  param([string]$Root, $Data = $null, [switch]$DryRun)
  if ($null -eq $Data) { $Data = (Read-TaskPilotBoard $Root).Data }
  $changed = New-Object System.Collections.ArrayList
  foreach ($t in @(Get-TaskPilotTasks $Data)) {
    $path = Get-TaskPilotHandoverPath $Root $t
    $exists = Test-Path -LiteralPath $path -PathType Leaf
    $state = [string](Get-TaskPilotProp $t 'state' '')
    if ($state -ieq 'DONE') {
      $text = New-TaskPilotHandoverText $Root $t $Data
      $old = ''
      if ($exists) { try { $old = Read-TaskPilotUtf8 $path } catch { $old = '' } }
      if ($old -ne $text) {
        if (-not $DryRun) { Write-TaskPilotUtf8 $path $text }
        [void]$changed.Add($path)
      }
    } elseif ($exists) {
      try {
        $old = Read-TaskPilotUtf8 $path
        if ($old.StartsWith($script:TaskPilotHandoverMarker)) {
          if (-not $DryRun) { Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue }
          [void]$changed.Add($path)
        }
      } catch { }
    }
  }
  return $changed.ToArray()
}

function Get-TaskPilotAgents([string]$RootPath) {
  $p = Join-Path (Join-Path $RootPath 'System') 'agents.json'
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return @() }
  try {
    $o = Read-TaskPilotUtf8 $p | ConvertFrom-Json
    $a = Get-TaskPilotProp $o 'agents' $null
    if ($null -eq $a) { return @() }
    return @($a)
  } catch { return @() }
}
function Get-TaskPilotAgent([string]$RootPath, [string]$AgentId) {
  if ([string]::IsNullOrWhiteSpace($AgentId)) { $AgentId = 'copilot' }
  foreach ($a in @(Get-TaskPilotAgents $RootPath)) {
    if ([string](Get-TaskPilotProp $a 'id' '') -ieq $AgentId) { return $a }
  }
  return $null
}
function Test-TaskPilotAgentOnHost($Agent) {
  $plat = if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { 'windows' } else { 'linux' }
  $list = @(Get-TaskPilotProp $Agent 'platforms' @())
  foreach ($p in $list) { if ([string]$p -ieq $plat) { return $true } }
  return $false
}
function Find-TaskPilotAgentCommand([string]$RootPath, $Agent) {
  if ($null -eq $Agent) { return $null }
  $id = [string](Get-TaskPilotProp $Agent 'id' '')
  $envName = 'TASKPILOT_' + ($id.ToUpperInvariant() -replace '[^A-Z0-9]', '_') + '_COMMAND'
  $ev = [Environment]::GetEnvironmentVariable($envName)
  if ($ev -and (Test-Path -LiteralPath $ev -PathType Leaf)) { return ([System.IO.Path]::GetFullPath($ev)) }
  foreach ($cand in @(Get-TaskPilotProp $Agent 'commandPaths' @())) {
    $c = [string]$cand
    if (-not $c) { continue }
    if ($c.StartsWith('~/') -or $c.StartsWith('~\')) { $c = Join-Path $HOME $c.Substring(2) }
    if (Test-Path -LiteralPath $c -PathType Leaf) { return ([System.IO.Path]::GetFullPath($c)) }
  }
  $cmd = [string](Get-TaskPilotProp $Agent 'command' '')
  if (-not $cmd) { return $null }
  if ([System.IO.Path]::IsPathRooted($cmd) -or $cmd -match '[\\/]') {
    $c = $cmd
    if ($c.StartsWith('~/') -or $c.StartsWith('~\')) { $c = Join-Path $HOME $c.Substring(2) }
    if (Test-Path -LiteralPath $c -PathType Leaf) { return ([System.IO.Path]::GetFullPath($c)) }
  }
  $gc = Get-Command $cmd -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($gc -and $gc.Source -and (Test-Path -LiteralPath $gc.Source -PathType Leaf)) { return $gc.Source }
  return $null
}
function ConvertTo-TaskPilotArgString([string]$Arg) {
  if ($null -eq $Arg) { return '""' }
  if ($Arg.Length -eq 0) { return '""' }
  if ($Arg -notmatch '[\s"]') { return $Arg }
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.Append('"')
  $bs = 0
  foreach ($ch in $Arg.ToCharArray()) {
    if ($ch -eq '\') { $bs++; continue }
    if ($ch -eq '"') {
      if ($bs -gt 0) { [void]$sb.Append([char]'\', [int]($bs * 2)) }
      [void]$sb.Append([char]'\', 1); [void]$sb.Append([char]'"'); $bs = 0; continue
    }
    if ($bs -gt 0) { [void]$sb.Append('\', $bs); $bs = 0 }
    [void]$sb.Append($ch)
  }
  if ($bs -gt 0) { [void]$sb.Append([char]'\', [int]($bs * 2)) }
  [void]$sb.Append('"')
  return $sb.ToString()
}
function Invoke-TaskPilotProcess {
  param([string]$FilePath, [string[]]$Arguments = @(), [string]$WorkingDirectory = "", [int]$TimeoutSeconds = 30, [hashtable]$Environment = @{}, [string]$CancelFile = "")
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $FilePath
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
  foreach ($k in @($Environment.Keys)) {
    try { $psi.EnvironmentVariables[[string]$k] = [string]$Environment[$k] } catch { }
  }
  $usedArgList = $false
  try {
    if ($null -ne $psi.ArgumentList) {
      foreach ($a in @($Arguments)) { [void]$psi.ArgumentList.Add([string]$a) }
      $usedArgList = $true
    }
  } catch { $usedArgList = $false }
  if (-not $usedArgList) {
    $quoted = @()
    foreach ($a in @($Arguments)) { $quoted += (ConvertTo-TaskPilotArgString ([string]$a)) }
    $psi.Arguments = ($quoted -join ' ')
  }
  $p = [System.Diagnostics.Process]::Start($psi)
  try { $p.StandardInput.Close() } catch { }
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  $ms = [Math]::Max(1000, [int]$TimeoutSeconds * 1000)
  $deadline = (Get-Date).AddMilliseconds($ms)
  $timedOut = $false
  $canceled = $false
  while ($true) {
    if ($p.WaitForExit(250)) { break }
    if ($CancelFile -and (Test-Path -LiteralPath $CancelFile -PathType Leaf)) { $canceled = $true; break }
    if ((Get-Date) -ge $deadline) { $timedOut = $true; break }
  }
  if ($timedOut -or $canceled) {
    $win = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
    try {
      if ($win) { & taskkill.exe /PID $p.Id /T /F 2>$null | Out-Null }
      else { & pkill -TERM -P $p.Id 2>$null; Start-Sleep -Milliseconds 200; & pkill -KILL -P $p.Id 2>$null; try { $p.Kill() } catch { } }
    } catch { try { $p.Kill() } catch { } }
    try { [void]$p.WaitForExit(5000) } catch { }
  }
  $outText = ""; $errText = ""
  try { if ($outTask.Wait(5000)) { $outText = [string]$outTask.Result } } catch { }
  try { if ($errTask.Wait(5000)) { $errText = [string]$errTask.Result } } catch { }
  $code = -1
  try { if ($p.HasExited) { $code = [int]$p.ExitCode } } catch { }
  try { $p.Dispose() } catch { }
  return [pscustomobject]@{ ExitCode = $code; StdOut = $outText; StdErr = $errText; TimedOut = $timedOut; Canceled = $canceled }
}
function Get-TaskPilotAgentSessions([string]$RootPath, [string]$AgentId) {
  $agent = Get-TaskPilotAgent $RootPath $AgentId
  if ($null -eq $agent) { throw ("agent not found: " + $AgentId) }
  if ([string](Get-TaskPilotProp $agent "kind" "") -ine "cli") { throw ("agent is not a CLI agent: " + $AgentId) }
  $exe = Find-TaskPilotAgentCommand $RootPath $agent
  if (-not $exe) { throw ("command not found for agent " + $AgentId) }
  $argsList = @()
  foreach ($a in @(Get-TaskPilotProp $agent "sessionsArgs" @())) { $argsList += [string]$a }
  if ($argsList.Count -eq 0) { return [pscustomobject]@{ Agent = $AgentId; Executable = $exe; Sessions = @() } }
  $res = Invoke-TaskPilotProcess -FilePath $exe -Arguments $argsList -WorkingDirectory $RootPath -TimeoutSeconds 30
  if ($res.TimedOut -or $res.ExitCode -ne 0) { throw ("sessions command failed (exit " + $res.ExitCode + "): " + (($res.StdErr + " " + $res.StdOut).Trim())) }
  $sessions = @()
  $txt = $res.StdOut.Trim()
  if ($txt) {
    try {
      $parsed = $txt | ConvertFrom-Json
      foreach ($s in @($parsed)) {
        if ($null -eq $s) { continue }
        $sessions += [ordered]@{
          id = [string](Get-TaskPilotProp $s "id" "")
          title = [string](Get-TaskPilotProp $s "title" "")
          updated = Get-TaskPilotProp $s "updated" $null
          created = Get-TaskPilotProp $s "created" $null
        }
      }
    } catch { }
  }
  return [pscustomobject]@{ Agent = $AgentId; Executable = $exe; Sessions = @($sessions) }
}
function Get-TaskPilotUpdateState([string]$RootPath) {
  $p = Join-Path (Join-Path (Join-Path $RootPath "System") "state") "update-state.json"
  if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { return $null }
  try { return (Read-TaskPilotUtf8 $p | ConvertFrom-Json) } catch { return $null }
}
function Test-TaskPilotUpdatesEnabled([string]$RootPath) {
  try {
    $b = Read-TaskPilotBoard $RootPath
    $settings = Get-TaskPilotProp $b.Data 'settings' $null
    $au = Get-TaskPilotProp $settings 'automation' $null
    if ($null -eq $au) { return $true }
    return [bool](Get-TaskPilotProp $au 'updates' $true)
  } catch { return $true }
}
function Invoke-TaskPilotSelfUpdate([string]$RootPath, [bool]$DryRun = $false) {
  $updater = Join-Path (Join-Path (Join-Path $RootPath "System") "scripts") "Update-TaskPilot.ps1"
  if (-not (Test-Path -LiteralPath $updater -PathType Leaf)) { throw "Update-TaskPilot.ps1 not found" }
  if (-not (Test-TaskPilotUpdatesEnabled $RootPath)) {
    return [pscustomobject]@{ ExitCode = 2; StdOut = ""; StdErr = "Updates are disabled in Settings."; TimedOut = $false }
  }
  $ps = Get-TaskPilotPowerShellCommand
  $argsList = @()
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $argsList += @("-ExecutionPolicy", "Bypass") }
  $argsList += @("-NoProfile", "-File", $updater, "-Root", $RootPath)
  if ($DryRun) { $argsList += "-DryRun" }
  $res = Invoke-TaskPilotProcess -FilePath $ps -Arguments $argsList -WorkingDirectory $RootPath -TimeoutSeconds 180
  return [pscustomobject]@{ ExitCode = $res.ExitCode; StdOut = $res.StdOut.Trim(); StdErr = $res.StdErr.Trim(); TimedOut = $res.TimedOut }
}
function Get-TaskPilotPowerShellCommand {
  $win = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
  if ($win) {
    try {
      $cur = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
      if ($cur -and ((Split-Path -Leaf $cur) -ieq 'powershell.exe' -or (Split-Path -Leaf $cur) -ieq 'pwsh.exe')) { return $cur }
    } catch { }
    return 'powershell.exe'
  }
  try {
    $cur = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    if ($cur -and (Test-Path -LiteralPath $cur -PathType Leaf)) { return $cur }
  } catch { }
  $cand = Join-Path $HOME '.local/share/taskpilot-pwsh/pwsh'
  if (Test-Path -LiteralPath $cand -PathType Leaf) { return $cand }
  return 'pwsh'
}
function Start-TaskPilotDetached([string]$FilePath, [string[]]$Arguments, [string]$WorkingDirectory) {
  $finalFile = $FilePath
  $finalArgs = @($Arguments)
  if ([System.Environment]::OSVersion.Platform -ne [System.PlatformID]::Win32NT) {
    try {
      $setsid = Get-Command setsid -ErrorAction SilentlyContinue
      if ($null -ne $setsid -and $setsid.Source) {
        $finalFile = [string]$setsid.Source
        $finalArgs = @($FilePath) + @($Arguments)
      }
    } catch { }
  }
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $finalFile
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardInput = $true
  if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
  $usedArgList = $false
  try {
    if ($null -ne $psi.ArgumentList) {
      foreach ($a in @($finalArgs)) { [void]$psi.ArgumentList.Add([string]$a) }
      $usedArgList = $true
    }
  } catch { $usedArgList = $false }
  if (-not $usedArgList) {
    $quoted = @()
    foreach ($a in @($finalArgs)) { $quoted += (ConvertTo-TaskPilotArgString ([string]$a)) }
    $psi.Arguments = ($quoted -join ' ')
  }
  $p = [System.Diagnostics.Process]::Start($psi)
  try { $p.StandardInput.Close() } catch { }
  return $p
}
function Start-TaskPilotRunnerBackground([string]$RootPath, [string]$TaskId = "", [switch]$Chain) {
  $runner = Join-Path (Join-Path (Join-Path $RootPath 'System') 'scripts') 'TaskPilot-Runner.ps1'
  if (-not (Test-Path -LiteralPath $runner -PathType Leaf)) { throw 'TaskPilot-Runner.ps1 not found' }
  $ps = Get-TaskPilotPowerShellCommand
  $argsList = @()
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $argsList += '-ExecutionPolicy'; $argsList += 'Bypass' }
  $argsList += @('-NoProfile', '-File', $runner, '-Root', $RootPath, '-Once')
  if ($TaskId) { $argsList += @('-TaskId', $TaskId) }
  if ($Chain) { $argsList += @('-Chain') }
  return (Start-TaskPilotDetached $ps $argsList $RootPath)
}
function Get-TaskPilotCopilotFollowStatePath([string]$RootPath) {
  return (Join-Path (Join-Path (Join-Path $RootPath 'System') 'state') 'copilot-follow.json')
}
function Start-TaskPilotCopilotFollowBackground([string]$RootPath, [string]$TaskId) {
  $script = Join-Path (Join-Path (Join-Path $RootPath 'System') 'scripts') 'TaskPilot-CopilotFollow.ps1'
  if (-not (Test-Path -LiteralPath $script -PathType Leaf)) { throw 'TaskPilot-CopilotFollow.ps1 not found' }
  $ps = Get-TaskPilotPowerShellCommand
  $argsList = @()
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $argsList += '-ExecutionPolicy'; $argsList += 'Bypass' }
  $argsList += @('-NoProfile', '-File', $script, '-Root', $RootPath, '-TaskId', $TaskId)
  return (Start-TaskPilotDetached $ps $argsList $RootPath)
}
function Get-TaskPilotAgentModels([string]$RootPath, [string]$AgentId) {
  $agent = Get-TaskPilotAgent $RootPath $AgentId
  if ($null -eq $agent) { throw ("agent not found: " + $AgentId) }
  if ([string](Get-TaskPilotProp $agent 'kind' '') -ine 'cli') { throw ("agent is not a CLI agent: " + $AgentId) }
  $exe = Find-TaskPilotAgentCommand $RootPath $agent
  if (-not $exe) { throw ("command not found for agent " + $AgentId) }
  $argsList = @()
  foreach ($a in @(Get-TaskPilotProp $agent 'modelsArgs' @('models'))) { $argsList += [string]$a }
  $res = Invoke-TaskPilotProcess -FilePath $exe -Arguments $argsList -WorkingDirectory $RootPath -TimeoutSeconds 60
  if ($res.TimedOut -or $res.ExitCode -ne 0) { throw ("models command failed (exit " + $res.ExitCode + "): " + (($res.StdErr + " " + $res.StdOut).Trim())) }
  $models = New-Object System.Collections.ArrayList
  foreach ($line in [regex]::Split($res.StdOut, '\r?\n')) {
    $l = $line.Trim()
    if ($l) { [void]$models.Add($l) }
  }
  $rec = @(); foreach ($r in @(Get-TaskPilotProp $agent 'recommendedModels' @())) { if ([string]$r) { $rec += [string]$r } }
  return [pscustomobject]@{ Agent = $AgentId; Executable = $exe; Models = @($models.ToArray()); Recommended = @($rec) }
}

function Lock-TaskPilotBoardWrite([int]$TimeoutMs = 30000) {
  $m = New-Object System.Threading.Mutex($false, 'Local\TaskPilotBoardWrite')
  $got = $false
  try { $got = $m.WaitOne($TimeoutMs) } catch [System.Threading.AbandonedMutexException] { $got = $true }
  if (-not $got) { try { $m.Dispose() } catch { }; throw 'TaskPilot board is busy (timed out waiting for the write lock)' }
  return $m
}
function Unlock-TaskPilotBoardWrite($Mutex) {
  if ($null -eq $Mutex) { return }
  try { $Mutex.ReleaseMutex() } catch { }
  try { $Mutex.Dispose() } catch { }
}
function Assert-TaskPilotBoardWriterLease([string]$Root) {
  $stateDir = Join-Path (Join-Path $Root 'System') 'state'
  if (-not (Test-Path -LiteralPath $stateDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $stateDir) }
  $lp = Join-Path $stateDir 'board-lock.json'
  $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
  $hostName = [System.Net.Dns]::GetHostName()
  $lockedMsg = ''
  if (Test-Path -LiteralPath $lp -PathType Leaf) {
    try {
      $old = Read-TaskPilotUtf8 $lp | ConvertFrom-Json
      $oh = [string]$old.host
      $exp = 0; [void][int64]::TryParse([string]$old.expiresAt, [ref]$exp)
      if ($oh -and $oh -ine $hostName -and $exp -gt $nowE) {
        $until = [DateTimeOffset]::FromUnixTimeSeconds($exp).ToLocalTime().ToString('yyyy-MM-dd HH:mm')
        $lockedMsg = "board is locked by another writer host '" + $oh + "' until " + $until + " (one writer machine at a time)"
      }
    } catch { }
  }
  if ($lockedMsg) { throw $lockedMsg }
  $obj = [ordered]@{ schema = 'taskpilot.board-lock.v1'; host = $hostName; user = [System.Environment]::UserName; pid = $PID; at = $nowE; expiresAt = ($nowE + 300); ttlSeconds = 300 }
  Write-TaskPilotFileAtomic $lp (ConvertTo-Json -InputObject $obj -Depth 4)
}

function Invoke-TaskPilotBoardTransaction {
  param([string]$Root, [scriptblock]$Mutator, $Context = $null)
  $mutex = Lock-TaskPilotBoardWrite
  try {
    Assert-TaskPilotBoardWriterLease $Root
    $tx = Read-TaskPilotBoard $Root
    $res = & $Mutator $tx.Data $Context
    Update-TaskPilotTaskArchives $Root $tx.Data ''
    Set-TaskPilotProp $tx.Data 'updated' (Get-TaskPilotToday)
    Test-TaskPilotBoardIntegrity $tx.Data | Out-Null
    $newBlock = ConvertTo-TaskPilotBlock $tx.Data
    $snapRel = ''
    $changed = $false
    if ($newBlock -ne $tx.Block) {
      $snapDir = Get-TaskPilotSnapshotRoot $Root
      if (-not (Test-Path -LiteralPath $snapDir -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $snapDir) }
      $stamp = (Get-Date).ToString('yyyyMMdd-HHmmss', [System.Globalization.CultureInfo]::InvariantCulture)
      $snapName = 'index-' + $stamp + '.html'
      $i = 1
      while (Test-Path -LiteralPath (Join-Path $snapDir $snapName)) {
        $snapName = 'index-' + $stamp + '-' + $i + '.html'
        $i++
      }
      Write-TaskPilotFileAtomic (Join-Path $snapDir $snapName) $tx.Html
      $snapRel = 'System/Archive/index-snapshots/' + $snapName
      $g = $tx.Match.Groups[1]
      $newHtml = $tx.Html.Substring(0, $g.Index) + $newBlock + $tx.Html.Substring($g.Index + $g.Length)
      Write-TaskPilotBoardVerified $tx.IndexPath $newHtml $tx.Html
      $changed = $true
    }
    return [pscustomobject]@{ Result = $res; Snapshot = $snapRel; Changed = $changed }
  } finally {
    Unlock-TaskPilotBoardWrite $mutex
  }
}


function Get-TaskPilotFolderListing([string]$Root, [string]$Kind, [string]$RelPath = "") {
  $k = ([string]$Kind).Trim().ToLowerInvariant()
  if (@("work","done") -notcontains $k) { throw "kind must be work or done" }
  $baseName = if ($k -eq "work") { "Work" } else { "Done" }
  $base = [System.IO.Path]::GetFullPath((Join-Path $Root $baseName))
  $rel = ([string]$RelPath).Replace('\','/').Trim().Trim('/')
  if ($rel -match '(^|/)\.\.(/|$)') { throw "invalid folder path" }
  $target = if ($rel) { [System.IO.Path]::GetFullPath((Join-Path $base $rel)) } else { $base }
  $baseWithSep = $base.TrimEnd([char[]]@('\','/')) + [System.IO.Path]::DirectorySeparatorChar
  if (-not ($target -ieq $base -or $target.StartsWith($baseWithSep, [System.StringComparison]::OrdinalIgnoreCase))) { throw "path outside folder" }
  $entries = @()
  if (Test-Path -LiteralPath $target -PathType Container) {
    $dirs = @(Get-ChildItem -LiteralPath $target -Directory -Force -ErrorAction SilentlyContinue | Sort-Object Name)
    $files = @(Get-ChildItem -LiteralPath $target -File -Force -ErrorAction SilentlyContinue | Sort-Object Name)
    foreach ($d in $dirs) {
      $childRel = if ($rel) { $rel + "/" + $d.Name } else { $d.Name }
      $entries += [ordered]@{ name = $d.Name; type = "dir"; path = $childRel; size = 0; modified = $d.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
    }
    foreach ($f in $files) {
      $childRel = if ($rel) { $rel + "/" + $f.Name } else { $f.Name }
      $entries += [ordered]@{ name = $f.Name; type = "file"; path = $childRel; size = [int64]$f.Length; modified = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
    }
  }
  $parent = ""
  if ($rel) { $i = $rel.LastIndexOf('/'); $parent = if ($i -gt 0) { $rel.Substring(0, $i) } else { "" } }
  return [ordered]@{ ok = $true; kind = $k; path = $rel; parent = $parent; exists = (Test-Path -LiteralPath $target -PathType Container); entries = $entries }
}


function Resolve-TaskPilotFolderFile([string]$Root, [string]$Kind, [string]$RelPath) {
  $k = ([string]$Kind).Trim().ToLowerInvariant()
  if (@("work","done") -notcontains $k) { throw "kind must be work or done" }
  $baseName = if ($k -eq "work") { "Work" } else { "Done" }
  $base = [System.IO.Path]::GetFullPath((Join-Path $Root $baseName))
  $rel = ([string]$RelPath).Replace('\','/').Trim().Trim('/')
  if (-not $rel -or $rel -match '(^|/)\.\.(/|$)') { throw "invalid file path" }
  $target = [System.IO.Path]::GetFullPath((Join-Path $base $rel))
  $baseWithSep = $base.TrimEnd([char[]]@('\','/')) + [System.IO.Path]::DirectorySeparatorChar
  if (-not $target.StartsWith($baseWithSep, [System.StringComparison]::OrdinalIgnoreCase)) { throw "path outside folder" }
  if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw "file not found" }
  $fi = Get-Item -LiteralPath $target
  return [pscustomobject]@{ FullName = $target; Name = $fi.Name; Size = [int64]$fi.Length }
}


function Get-TaskPilotFolderZipBytes([string]$Root, [string]$Kind, [string]$RelPath = "") {
  $k = ([string]$Kind).Trim().ToLowerInvariant()
  if (@("work","done") -notcontains $k) { throw "kind must be work or done" }
  $baseName = if ($k -eq "work") { "Work" } else { "Done" }
  $base = [System.IO.Path]::GetFullPath((Join-Path $Root $baseName))
  $rel = ([string]$RelPath).Replace('\','/').Trim().Trim('/')
  if ($rel -match '(^|/)\.\.(/|$)') { throw "invalid folder path" }
  $target = if ($rel) { [System.IO.Path]::GetFullPath((Join-Path $base $rel)) } else { $base }
  $baseWithSep = $base.TrimEnd([char[]]@('\','/')) + [System.IO.Path]::DirectorySeparatorChar
  if (-not ($target -ieq $base -or $target.StartsWith($baseWithSep, [System.StringComparison]::OrdinalIgnoreCase))) { throw "path outside folder" }
  if (-not (Test-Path -LiteralPath $target -PathType Container)) { throw "folder not found" }
  Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction SilentlyContinue
  $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("taskpilot-folder-" + [guid]::NewGuid().ToString("N") + ".zip")
  try {
    [System.IO.Compression.ZipFile]::CreateFromDirectory($target, $tmp, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    return [pscustomobject]@{ Name = (($k + "-" + ($rel -replace '/','-') + ".zip")).TrimStart('-'); Bytes = [System.IO.File]::ReadAllBytes($tmp) }
  } finally { try { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } catch { } }
}

function Repair-TaskPilotBoardFromSnapshot([string]$Root) {
  $indexPath = Join-Path $Root 'System/index.html'
  $snapDir = Get-TaskPilotSnapshotRoot $Root
  if (-not (Test-Path -LiteralPath $snapDir -PathType Container)) { throw 'no board snapshots available' }
  $snaps = @(Get-ChildItem -LiteralPath $snapDir -Filter 'index-*.html' -File -ErrorAction SilentlyContinue | Sort-Object @{ Expression = { $_.LastWriteTime }; Descending = $true }, @{ Expression = { if ($_.Name -match '-(\d+)\.html$') { [int]$Matches[1] } else { 0 } }; Descending = $true })
  foreach ($sn in $snaps) {
    try {
      $html = Read-TaskPilotUtf8 $sn.FullName
      $m = Get-TaskPilotBlockMatch $html
      if (-not $m.Success) { continue }
      $data = $m.Groups[1].Value | ConvertFrom-Json
      Test-TaskPilotBoardIntegrity $data | Out-Null
      Write-TaskPilotBoardVerified $indexPath $html ''
      return [ordered]@{ ok = $true; snapshot = $sn.Name; recoveredAt = (Get-TaskPilotNowText) }
    } catch { continue }
  }
  throw 'no valid board snapshot found'
}

function Get-TaskPilotMetrics([string]$Root) {
  $agents = @{}
  $tasksDir = Join-Path (Join-Path (Join-Path $Root 'System') 'state') 'tasks'
  if (Test-Path -LiteralPath $tasksDir -PathType Container) {
    foreach ($td in @(Get-ChildItem -LiteralPath $tasksDir -Directory -ErrorAction SilentlyContinue)) {
      $jp = Join-Path $td.FullName 'journal.jsonl'
      if (-not (Test-Path -LiteralPath $jp -PathType Leaf)) { continue }
      $curAgent = 'unknown'
      foreach ($ln in [System.IO.File]::ReadAllLines($jp, [System.Text.Encoding]::UTF8)) {
        if ([string]::IsNullOrWhiteSpace($ln)) { continue }
        try { $e = $ln | ConvertFrom-Json } catch { continue }
        $phase = [string](Get-TaskPilotProp $e 'phase' '')
        $agent = [string](Get-TaskPilotProp $e 'agent' '')
        if ($phase -eq 'START') { if ($agent) { $curAgent = $agent }; continue }
        if ($phase -ne 'END') { continue }
        if (-not $agent) { $agent = $curAgent }
        if (-not $agent) { $agent = 'unknown' }
        if (-not $agents.ContainsKey($agent)) { $agents[$agent] = @{ runs = 0; done = 0; failed = 0; review = 0; other = 0; active = 0; totalSeconds = 0.0; totalCost = 0.0; costRuns = 0; tokensInput = 0; tokensOutput = 0 } }
        $m = $agents[$agent]
        $m.runs = [int]$m.runs + 1
        $st = [string](Get-TaskPilotProp $e 'state' '')
        if ($st -eq 'DONE') { $m.done = [int]$m.done + 1 }
        elseif ($st -eq 'BLOCKED') { $m.failed = [int]$m.failed + 1 }
        elseif ($st -eq 'REVIEW') { $m.review = [int]$m.review + 1 }
        else { $m.other = [int]$m.other + 1 }
        $el = Get-TaskPilotProp $e 'elapsedSec' $null
        if ($null -ne $el) { try { $m.totalSeconds = [double]$m.totalSeconds + [double]$el } catch { } }
        $cost = Get-TaskPilotProp $e 'costUsd' $null
        if ($null -ne $cost) { try { $m.totalCost = [double]$m.totalCost + [double]$cost; $m.costRuns = [int]$m.costRuns + 1 } catch { } }
        try { $m.tokensInput = [int64]$m.tokensInput + [int64](Get-TaskPilotProp $e 'tokensInput' 0); $m.tokensOutput = [int64]$m.tokensOutput + [int64](Get-TaskPilotProp $e 'tokensOutput' 0) } catch { }
      }
    }
  }
  try {
    $b = Read-TaskPilotBoard $Root
    foreach ($t in @(Get-TaskPilotTasks $b.Data)) {
      $st = [string](Get-TaskPilotProp $t 'state' '')
      if (@('STARTED','IN_PROGRESS') -notcontains $st) { continue }
      $ag = [string](Get-TaskPilotProp $t 'agent' 'copilot'); if (-not $ag) { $ag = 'copilot' }
      if (-not $agents.ContainsKey($ag)) { $agents[$ag] = @{ runs = 0; done = 0; failed = 0; review = 0; other = 0; active = 0; totalSeconds = 0.0; totalCost = 0.0; costRuns = 0; tokensInput = 0; tokensOutput = 0 } }
      $agents[$ag].active = [int]$agents[$ag].active + 1
    }
  } catch { }
  $out = @()
  foreach ($k in @($agents.Keys | Sort-Object)) {
    $m = $agents[$k]
    $avg = if ([int]$m.runs -gt 0) { [Math]::Round([double]$m.totalSeconds / [int]$m.runs, 1) } else { 0 }
    $costUsd = $null
    if ([int]$m.costRuns -gt 0) { $costUsd = [Math]::Round([double]$m.totalCost, 4) }
    $out += [ordered]@{ agent = $k; runs = [int]$m.runs; done = [int]$m.done; failed = [int]$m.failed; review = [int]$m.review; other = [int]$m.other; active = [int]$m.active; totalSeconds = [Math]::Round([double]$m.totalSeconds, 1); avgSeconds = $avg; costUsd = $costUsd; costRuns = [int]$m.costRuns; tokensInput = [int64]$m.tokensInput; tokensOutput = [int64]$m.tokensOutput; tokensTotal = [int64]$m.tokensInput + [int64]$m.tokensOutput }
  }
  return [ordered]@{ ok = $true; generatedAt = (Get-TaskPilotNowText); agents = $out }
}

function Get-TaskPilotHistory([string]$Root) {
  $res = [ordered]@{ ok = $true; snapshots = @(); handovers = @(); logs = @(); backups = @() }
  $snapDir = Join-Path (Join-Path (Join-Path $Root "System") "Archive") "index-snapshots"
  if (Test-Path -LiteralPath $snapDir -PathType Container) {
    foreach ($f in @(Get-ChildItem -LiteralPath $snapDir -Filter "*.html" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 30)) {
      $res.snapshots += [ordered]@{ name = $f.Name; size = [int64]$f.Length; modified = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
    }
  }
  $doneDir = Join-Path $Root "Done"
  if (Test-Path -LiteralPath $doneDir -PathType Container) {
    foreach ($f in @(Get-ChildItem -LiteralPath $doneDir -Recurse -Filter "*.handover.md" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 50)) {
      $rel = $f.FullName.Substring($doneDir.Length).TrimStart([char[]]@('\','/')).Replace('\','/')
      $res.handovers += [ordered]@{ name = $rel; size = [int64]$f.Length; modified = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
    }
  }
  $logDir = Join-Path (Join-Path $Root "System") "logs"
  if (Test-Path -LiteralPath $logDir -PathType Container) {
    foreach ($f in @(Get-ChildItem -LiteralPath $logDir -Recurse -Filter "*.log" -File -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 40)) {
      $rel = $f.FullName.Substring($logDir.Length).TrimStart([char[]]@('\','/')).Replace('\','/')
      $res.logs += [ordered]@{ name = $rel; size = [int64]$f.Length; modified = $f.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
    }
  }
  $health = [ordered]@{ tasks = @{}; runner = $null; paused = $false; quota = ""; cooldown = @(); update = $null }
  try {
    $b = Read-TaskPilotBoard $Root
    $counts = @{}
    foreach ($t in @(Get-TaskPilotTasks $b.Data)) { $st = [string](Get-TaskPilotProp $t 'state' 'unknown'); if (-not $counts.ContainsKey($st)) { $counts[$st] = 0 }; $counts[$st] = [int]$counts[$st] + 1 }
    $health.tasks = $counts
  } catch { }
  $stateDir = Join-Path (Join-Path $Root "System") "state"
  try { $rs = Join-Path $stateDir "runner-state.json"; if (Test-Path -LiteralPath $rs -PathType Leaf) { $health.runner = (Read-TaskPilotUtf8 $rs | ConvertFrom-Json) } } catch { }
  $health.paused = Test-Path -LiteralPath (Join-Path $stateDir "runner-paused.txt") -PathType Leaf
  $hdir = Join-Path $stateDir "hermes"
  try { $qp = Join-Path $hdir "quota.state"; if (Test-Path -LiteralPath $qp -PathType Leaf) { $health.quota = (Read-TaskPilotUtf8 $qp).Trim() } } catch { }
  try {
    $cp = Join-Path $hdir "cooldown"; $nowE = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())
    if (Test-Path -LiteralPath $cp -PathType Leaf) {
      foreach ($l in [System.IO.File]::ReadAllLines($cp, [System.Text.Encoding]::UTF8)) {
        $a = $l.Trim() -split '\s+', 3; if ($a.Count -lt 2) { continue }; $u = 0
        if ([int64]::TryParse($a[1], [ref]$u) -and $u -gt $nowE) { $health.cooldown += [ordered]@{ scope = $a[0]; until = $u; reason = $(if ($a.Count -ge 3) { $a[2] } else { "cooldown" }) } }
      }
    }
  } catch { }
  try { $us = Join-Path $stateDir "update-state.json"; if (Test-Path -LiteralPath $us -PathType Leaf) { $health.update = (Read-TaskPilotUtf8 $us | ConvertFrom-Json) } } catch { }
  $res.health = $health
  $res.localBackups = @(Get-TaskPilotLocalBackups $Root)
  $res.notifications = @()
  try {
    $np = Join-Path (Join-Path (Join-Path (Join-Path $Root "System") "state") "hermes") "notifications.jsonl"
    if (Test-Path -LiteralPath $np -PathType Leaf) {
      $allN = @([System.IO.File]::ReadAllLines($np, [System.Text.Encoding]::UTF8) | Where-Object { $_.Trim() } | Select-Object -Last 20)
      [array]::Reverse($allN)
      foreach ($nl in $allN) { try { $nj = $nl | ConvertFrom-Json; $res.notifications += [ordered]@{ at = [string]$nj.at; event = [string]$nj.event; taskId = [string]$nj.taskId; title = [string]$nj.title; message = [string]$nj.message } } catch { } }
    }
  } catch { }
  $archDir = Join-Path (Join-Path $Root "System") "Archive"
  foreach ($kind in @("sync-backups","update-backups")) {
    $bd = Join-Path $archDir $kind
    if (Test-Path -LiteralPath $bd -PathType Container) {
      foreach ($d in @(Get-ChildItem -LiteralPath $bd -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 15)) {
        $res.backups += [ordered]@{ kind = $kind; name = $d.Name; modified = $d.LastWriteTime.ToString("yyyy-MM-dd HH:mm") }
      }
    }
  }
  $res.metrics = Get-TaskPilotMetrics $Root
  return $res
}
function Resolve-TaskPilotHistoryFile([string]$Root, [string]$Kind, [string]$Rel) {
  $k = ([string]$Kind).Trim().ToLowerInvariant()
  $r = ([string]$Rel).Replace('\','/').Trim().Trim('/')
  if (-not $r -or $r -match '(^|/)\.\.(/|$)') { throw "invalid history path" }
  if ($k -eq "snapshot") {
    if ($r -match '[/\\]' -or -not $r.EndsWith(".html")) { throw "invalid snapshot name" }
    $base = [System.IO.Path]::GetFullPath((Join-Path (Join-Path (Join-Path $Root "System") "Archive") "index-snapshots"))
    $target = [System.IO.Path]::GetFullPath((Join-Path $base $r))
  } elseif ($k -eq "handover") {
    if (-not $r.EndsWith(".handover.md")) { throw "invalid handover" }
    $base = [System.IO.Path]::GetFullPath((Join-Path $Root "Done"))
    $target = [System.IO.Path]::GetFullPath((Join-Path $base $r))
  } elseif ($k -eq "log") {
    if (-not $r.EndsWith(".log")) { throw "invalid log" }
    $base = [System.IO.Path]::GetFullPath((Join-Path (Join-Path $Root "System") "logs"))
    $target = [System.IO.Path]::GetFullPath((Join-Path $base $r))
  } else { throw "kind must be snapshot, handover or log" }
  $baseWithSep = $base.TrimEnd([char[]]@('\','/')) + [System.IO.Path]::DirectorySeparatorChar
  if (-not $target.StartsWith($baseWithSep, [System.StringComparison]::OrdinalIgnoreCase)) { throw "path outside allowed folder" }
  if (-not (Test-Path -LiteralPath $target -PathType Leaf)) { throw "file not found" }
  $fi = Get-Item -LiteralPath $target
  return [pscustomobject]@{ FullName = $target; Name = $fi.Name; Size = [int64]$fi.Length }
}

function New-TaskPilotBackup([string]$Root, [string]$Prefix = "") {
  $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss")
  if ($Prefix) { $stamp = $Prefix + "-" + $stamp }
  $base = Join-Path (Join-Path (Join-Path $Root "System") "Archive") "backups"
  $dir = Join-Path $base $stamp
  if (Test-Path -LiteralPath $dir) { $dir = Join-Path $base ($stamp + "-" + [guid]::NewGuid().ToString("N").Substring(0,4)) }
  [void](New-Item -ItemType Directory -Force -Path $dir)
  $rels = @("System/index.html","System/agents.json","System/runner.json","System/hermes.json","System/state/hermes/opencode_llms.md","System/state/hermes/hermes_fallback.md","System/state/hermes/feriados_cn.txt","System/state/hermes/quota.state","System/state/hermes/cooldown","System/state/hermes/mode")
  $saved = @()
  foreach ($rel in $rels) {
    $src = Join-Path $Root $rel
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }
    $dst = Join-Path $dir $rel
    $parent = Split-Path -Parent $dst
    if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $parent) }
    [System.IO.File]::Copy($src, $dst, $true)
    $saved += $rel
  }
  [System.IO.File]::WriteAllText((Join-Path $dir "manifest.json"), (ConvertTo-Json -InputObject ([ordered]@{ name = (Split-Path -Leaf $dir); createdAt = (Get-TaskPilotNowText); files = $saved }) -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
  return [ordered]@{ ok = $true; name = (Split-Path -Leaf $dir); path = ("System/Archive/backups/" + (Split-Path -Leaf $dir)); files = $saved.Count }
}
function Get-TaskPilotLocalBackups([string]$Root) {
  $base = Join-Path (Join-Path (Join-Path $Root "System") "Archive") "backups"
  $out = @()
  if (Test-Path -LiteralPath $base -PathType Container) {
    foreach ($d in @(Get-ChildItem -LiteralPath $base -Directory -ErrorAction SilentlyContinue | Sort-Object Name -Descending | Select-Object -First 20)) {
      $cnt = 0; try { $mf = Join-Path $d.FullName "manifest.json"; if (Test-Path -LiteralPath $mf -PathType Leaf) { $mj = Read-TaskPilotUtf8 $mf | ConvertFrom-Json; $cnt = @($mj.files).Count } } catch { }
      $out += [ordered]@{ name = $d.Name; modified = $d.LastWriteTime.ToString("yyyy-MM-dd HH:mm"); files = $cnt }
    }
  }
  return $out
}
function Restore-TaskPilotBackup([string]$Root, [string]$Name) {
  if ($Name -notmatch '^[0-9A-Za-z._-]+$') { throw "invalid backup name" }
  $dir = Join-Path (Join-Path (Join-Path (Join-Path $Root "System") "Archive") "backups") $Name
  $mf = Join-Path $dir "manifest.json"
  if (-not (Test-Path -LiteralPath $mf -PathType Leaf)) { throw "backup not found" }
  $mj = Read-TaskPilotUtf8 $mf | ConvertFrom-Json
  $safety = New-TaskPilotBackup $Root "pre-restore"
  foreach ($rel in @($mj.files)) {
    $relS = [string]$rel
    if ($relS -match '(^|/)\.\.(/|$)' -or [System.IO.Path]::IsPathRooted($relS)) { throw "invalid path in backup" }
    $src = Join-Path $dir $relS
    if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }
    $dst = Join-Path $Root $relS
    $parent = Split-Path -Parent $dst
    if ($parent -and -not (Test-Path -LiteralPath $parent -PathType Container)) { [void](New-Item -ItemType Directory -Force -Path $parent) }
    [System.IO.File]::Copy($src, $dst, $true)
  }
  return [ordered]@{ ok = $true; restored = $Name; safetyBackup = $safety.name }
}

function Add-TaskPilotIntakeTask([string]$Root, $InputProps) {
  if ($null -eq $InputProps) { throw "missing intake body" }
  $props = @{}
  foreach ($k in @("title","request","folder","requester","priority","agent","model","session","notBefore","template","criteria")) {
    if ($InputProps.PSObject.Properties.Name -contains $k) { $props[$k] = [string]$InputProps.$k }
  }
  if ($InputProps.PSObject.Properties.Name -contains "requiresReview") { $props["requiresReview"] = [bool]$InputProps.requiresReview }
  if (-not $props.ContainsKey("title") -or [string]::IsNullOrWhiteSpace($props["title"])) { throw "title is required" }
  if (-not $props.ContainsKey("request")) { $props["request"] = $props["title"] }
  if (-not $props.ContainsKey("agent") -or [string]::IsNullOrWhiteSpace($props["agent"])) { $props["agent"] = "opencode" }
  if (-not $props.ContainsKey("folder")) { $props["folder"] = "" }
  $mut = { param($data, $ctx) return (New-TaskPilotTask $data $ctx $Root) }
  $tx = Invoke-TaskPilotBoardTransaction -Root $Root -Mutator $mut -Context $props
  return [ordered]@{ ok = $true; task = (Get-TaskPilotSummary $tx.Result); snapshot = $tx.Snapshot }
}
