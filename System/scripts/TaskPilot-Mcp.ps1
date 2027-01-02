# TaskPilot-Mcp.ps1 - TaskPilot board MCP server (stdio) and CLI.
# Runs on Windows PowerShell 5.1+, pwsh 7+ and Raspberry Pi. No admin, no extra runtime.
#
# MCP (stdio JSON-RPC, newline-delimited):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Mcp.ps1 -Root <root> -Mcp
#   pwsh -NoProfile -File System/scripts/TaskPilot-Mcp.ps1 -Root <root> -Mcp
#
# CLI:
#   ... -Command list [-Json '{"filter":"active"}']
#   ... -Command get -Id T1
#   ... -Command add -Json '{"title":"...","folder":"Excel","request":"...","requiresReview":true}'
#   ... -Command claim -Id T1
#   ... -Command update -Id T1 -Json '{"state":"IN_PROGRESS","checkpoint":"...","checkpointReady":true}'
#   ... -Command complete -Id T1 -Json '{"output":"Excel/T1_report.xlsx","lastProgress":"..."}'
#   ... -Command block -Id T1 -Json '{"missing":"..."}'
#   ... -Command approve -Id T1
#   ... -Command reject -Id T1 -Json '{"note":"..."}'
param(
  [string]$Root = "",
  [switch]$Mcp,
  [string]$Command = "",
  [string]$Id = "",
  [string]$Json = "",
  [switch]$Config,
  [string]$ConfigFormat = "mcpServers",
  [string]$AgentId = ""
)
$ErrorActionPreference = "Stop"
try {
  [Console]::InputEncoding = New-Object System.Text.UTF8Encoding($false)
  [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false)
} catch { }
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")

if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
} else {
  $Root = [System.IO.Path]::GetFullPath($Root)
}
if (-not (Test-Path -LiteralPath (Join-Path $Root "System/index.html") -PathType Leaf)) {
  throw ("System/index.html not found in TaskPilot root: " + $Root)
}

$script:TaskPilotStatesList = @('NEW','STARTED','IN_PROGRESS','BLOCKED','REVIEW','DONE','REOPEN','CANCELLED')
$script:McpAgentId = $AgentId
if ([string]::IsNullOrWhiteSpace($script:McpAgentId)) {
  if ($env:TASKPILOT_MCP_AGENT) { $script:McpAgentId = $env:TASKPILOT_MCP_AGENT }
  elseif ($env:TASKPILOT_AGENT) { $script:McpAgentId = $env:TASKPILOT_AGENT }
}
$script:McpAgentId = ([string]$script:McpAgentId).Trim()

function Test-TaskPilotToolPermission([string]$Name, [hashtable]$ArgsMap) {
  if ([string]::IsNullOrWhiteSpace($script:McpAgentId)) { return $true }
  $permFile = Join-Path (Join-Path $Root 'System') 'permissions.json'
  if (-not (Test-Path -LiteralPath $permFile -PathType Leaf)) { throw ("permission denied: System/permissions.json missing for caller " + $script:McpAgentId) }
  $permRoot = $null
  try { $permRoot = Read-TaskPilotUtf8 $permFile | ConvertFrom-Json } catch { throw "permission denied: invalid System/permissions.json" }
  $callers = Get-TaskPilotProp $permRoot 'callers' $null
  $perm = $null
  if ($null -ne $callers) {
    foreach ($pr in $callers.PSObject.Properties) { if ($pr.Name -ieq $script:McpAgentId) { $perm = $pr.Value; break } }
  }
  if ($null -eq $perm) { throw ("permission denied: caller '" + $script:McpAgentId + "' is not configured") }
  $tools = @(Get-TaskPilotProp $perm 'tools' @())
  $allowed = $false
  foreach ($t in $tools) { $ts = [string]$t; if ($ts -eq '*' -or $ts -ieq $Name) { $allowed = $true; break } }
  if (-not $allowed) { throw ("permission denied: caller '" + $script:McpAgentId + "' cannot use " + $Name) }
  $ownOnly = ConvertTo-TaskPilotBool (Get-TaskPilotProp $perm 'ownTasksOnly' $false)
  if ($ownOnly -and @('taskpilot_claim','taskpilot_update','taskpilot_complete','taskpilot_block','taskpilot_approve','taskpilot_reject','taskpilot_dispatch') -contains $Name) {
    $tid = Get-TaskPilotArgString $ArgsMap 'id'
    if ($tid) {
      $b = Read-TaskPilotBoard $Root
      $task = Find-TaskPilotTask $b.Data $tid
      if ($null -eq $task) { throw ('task not found: ' + $tid) }
      $ta = [string](Get-TaskPilotProp $task 'agent' '')
      if ($ta -ine $script:McpAgentId) { throw ("permission denied: task " + $tid + " belongs to agent " + $ta) }
    }
  }
  return $true
}

function Get-TaskPilotArg([hashtable]$Map, [string]$Name, $Default = $null) {
  if ($null -ne $Map -and $Map.ContainsKey($Name)) {
    $v = $Map[$Name]
    if ($null -ne $v) { return $v }
  }
  return $Default
}
function Get-TaskPilotArgString([hashtable]$Map, [string]$Name, [string]$Default = "") {
  $v = Get-TaskPilotArg $Map $Name $null
  if ($null -eq $v) { return $Default }
  return ([string]$v)
}
function ConvertTo-TaskPilotArgs([string]$JsonText, [string]$IdText) {
  $map = @{}
  if (-not [string]::IsNullOrWhiteSpace($JsonText)) {
    $obj = $JsonText | ConvertFrom-Json
    if ($null -ne $obj) {
      foreach ($p in $obj.PSObject.Properties) { $map[$p.Name] = $p.Value }
    }
  }
  if (-not [string]::IsNullOrWhiteSpace($IdText)) { $map['id'] = $IdText }
  return $map
}
function Get-TaskPilotTaskOrThrow($Data, [string]$TaskId) {
  if ([string]::IsNullOrWhiteSpace($TaskId)) { throw 'id is required' }
  $task = Find-TaskPilotTask $Data $TaskId
  if ($null -eq $task) { throw ('task not found: ' + $TaskId) }
  return $task
}

function Invoke-TaskPilotList([string]$RootPath, [hashtable]$ArgsMap) {
  $filter = (Get-TaskPilotArgString $ArgsMap 'filter' 'all').ToLowerInvariant()
  if (@('active','waiting','review','done','all') -notcontains $filter) { throw 'filter must be active, waiting, review, done or all' }
  $board = Read-TaskPilotBoard $RootPath
  $active = @{ NEW = $true; STARTED = $true; IN_PROGRESS = $true; REOPEN = $true }
  $out = New-Object System.Collections.ArrayList
  foreach ($t in @(Get-TaskPilotTasks $board.Data)) {
    $state = [string](Get-TaskPilotProp $t 'state' '')
    $keep = $false
    if ($filter -eq 'all') { $keep = $true }
    elseif ($filter -eq 'active') { $keep = [bool]$active[$state] }
    elseif ($filter -eq 'waiting') { $keep = ($state -eq 'BLOCKED' -or $state -eq 'REVIEW') }
    elseif ($filter -eq 'review') { $keep = ($state -eq 'REVIEW') }
    elseif ($filter -eq 'done') { $keep = ($state -eq 'DONE') }
    if ($keep) { [void]$out.Add((Get-TaskPilotSummary $t)) }
  }
  $arr = @($out.ToArray())
  return [ordered]@{ count = $arr.Count; filter = $filter; tasks = $arr }
}
function Invoke-TaskPilotGet([string]$RootPath, [hashtable]$ArgsMap) {
  $board = Read-TaskPilotBoard $RootPath
  $task = Get-TaskPilotTaskOrThrow $board.Data (Get-TaskPilotArgString $ArgsMap 'id')
  return $task
}
function Invoke-TaskPilotMutate([string]$RootPath, [scriptblock]$Mutator, [hashtable]$ArgsMap, [bool]$SyncHandover = $true) {
  $tx = Invoke-TaskPilotBoardTransaction -Root $RootPath -Mutator $Mutator -Context $ArgsMap
  $hand = @()
  if ($SyncHandover) {
    try { $hand = @(Sync-TaskPilotHandovers -Root $RootPath) } catch { }
  }
  return [ordered]@{
    ok = $true
    task = (Get-TaskPilotSummary $tx.Result)
    snapshot = $tx.Snapshot
    handovers = @($hand)
  }
}

$script:MutatorAdd = {
  param($data, $ctx)
  $props = @{}
  foreach ($k in $ctx.Keys) { $props[[string]$k] = $ctx[$k] }
  return (New-TaskPilotTask $data $props $Root)
}
$script:MutatorClaim = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $state = [string](Get-TaskPilotProp $task 'state' '')
  if (@('NEW','REOPEN','STARTED','IN_PROGRESS') -notcontains $state) {
    throw ('task ' + [string]$task.id + ' cannot be claimed from state ' + $state)
  }
  if (Test-TaskPilotActiveClaim $Root $task) {
    throw ('task ' + [string]$task.id + ' already has an active claim since ' + [string](Get-TaskPilotProp $task 'claimedAt' '')) 
  }
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'state' 'STARTED'
  Set-TaskPilotProp $task 'attempts' ([Math]::Max(0, [int](Get-TaskPilotProp $task 'attempts' 0)) + 1)
  Set-TaskPilotProp $task 'claimedAt' $now
  Set-TaskPilotProp $task 'checkpointReady' $false
  Set-TaskPilotProp $task 'retryAfter' ''
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}
$script:MutatorUpdate = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $allowed = @('state','lastProgress','missing','output','checkpoint','checkpointReady','attempts','failures','claimedAt','retryAfter','archivedAt')
  $oldState = [string](Get-TaskPilotProp $task 'state' '')
  $oldClaimedAt = [string](Get-TaskPilotProp $task 'claimedAt' '')
  $activeClaim = $false
  if (@('STARTED','IN_PROGRESS') -contains $oldState.ToUpperInvariant()) { try { $activeClaim = Test-TaskPilotActiveClaim $Root $task } catch { $activeClaim = $false } }
  if ($activeClaim -and $ctx.ContainsKey('state') -and (@('NEW','REOPEN') -contains ([string]$ctx['state']).ToUpperInvariant())) {
    throw ('task ' + [string]$task.id + ' has an active claim since ' + $oldClaimedAt + '; wait for it to finish or cancel it first')
  }
  if ($activeClaim -and $ctx.ContainsKey('claimedAt') -and [string]::IsNullOrWhiteSpace([string]$ctx['claimedAt'])) {
    throw ('task ' + [string]$task.id + ' has an active claim since ' + $oldClaimedAt + '; cannot clear claimedAt while running')
  }
  $explicitAttempts = $false; $explicitFailures = $false
  $touched = 0
  foreach ($k in @($ctx.Keys)) {
    $key = [string]$k
    if ($key -ieq 'id') { continue }
    $canonical = @($allowed) | Where-Object { $_ -ieq $key } | Select-Object -First 1
    if (-not $canonical) { throw ('field not allowed: ' + $key) }
    $val = $ctx[$k]
    if ($canonical -eq 'state') {
      $s = [string]$val
      if ($script:TaskPilotStatesList -notcontains $s) { throw ('invalid state: ' + $s) }
      $review = ConvertTo-TaskPilotBool (Get-TaskPilotProp $task 'requiresReview' $false)
      if ($s -eq 'DONE' -and $review) { throw 'task requires review; use taskpilot_approve (after REVIEW) or taskpilot_complete' }
      Set-TaskPilotProp $task 'state' $s
    } elseif ($canonical -eq 'checkpointReady') {
      Set-TaskPilotProp $task 'checkpointReady' (ConvertTo-TaskPilotBool $val)
    } elseif ($canonical -eq 'attempts' -or $canonical -eq 'failures') {
      $n = 0
      try { $n = [int]$val } catch { throw ($key + ' must be a non-negative integer') }
      if ($n -lt 0) { throw ($key + ' must be a non-negative integer') }
      if ($canonical -eq 'attempts') { $explicitAttempts = $true } else { $explicitFailures = $true }
      Set-TaskPilotProp $task $canonical $n
    } else {
      Set-TaskPilotProp $task $canonical ([string]$val)
    }
    $touched++
  }
  if ($touched -eq 0) { throw 'no update fields supplied' }
  if ([string](Get-TaskPilotProp $task 'state' '') -eq 'REOPEN' -and $oldState -ne 'REOPEN') {
    if (-not $explicitAttempts) { Set-TaskPilotProp $task 'attempts' 0 }
    if (-not $explicitFailures) { Set-TaskPilotProp $task 'failures' 0 }
  }
  Set-TaskPilotProp $task 'updatedAt' (Get-TaskPilotNowText)
  return $task
}
$script:MutatorDispatch = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $state = [string](Get-TaskPilotProp $task 'state' '')
  if (@('NEW','REOPEN') -notcontains $state) { throw ('task ' + [string]$task.id + ' can only be dispatched from NEW or REOPEN (state=' + $state + ')') }
  $agentId = [string](Get-TaskPilotArgString $ctx 'agent')
  if ([string]::IsNullOrWhiteSpace($agentId)) { throw 'agent is required' }
  $ag = Get-TaskPilotAgent $Root $agentId
  if ($null -eq $ag) { throw ('agent not found: ' + $agentId) }
  if (-not (Test-TaskPilotAgentOnHost $ag)) { throw ('agent not available on this host: ' + $agentId) }
  $model = ''
  if ($ctx.ContainsKey('model') -and $null -ne $ctx['model']) { $model = ([string]$ctx['model']).Trim() }
  $canonicalAgent = [string](Get-TaskPilotProp $ag 'id' $agentId)
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'agent' $canonicalAgent
  Set-TaskPilotProp $task 'model' $model
  Set-TaskPilotProp $task 'session' ''
  $line = $now + ' — Dispatched to ' + $canonicalAgent + $(if ($model) { ' (' + $model + ')' } else { '' })
  $prev = [string](Get-TaskPilotProp $task 'lastProgress' '')
  if ($prev.Trim()) { Set-TaskPilotProp $task 'lastProgress' ($prev.TrimEnd() + "`n" + $line) } else { Set-TaskPilotProp $task 'lastProgress' $line }
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}
$script:MutatorComplete = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $state = [string](Get-TaskPilotProp $task 'state' '')
  if ($state -eq 'DONE') { throw ('task ' + [string]$task.id + ' is already DONE') }
  if ($state -eq 'CANCELLED') { throw ('task ' + [string]$task.id + ' is CANCELLED') }
  $out = Get-TaskPilotArgString $ctx 'output' ''
  if ([string]::IsNullOrWhiteSpace($out)) { $out = [string](Get-TaskPilotProp $task 'output' '') }
  if ([string]::IsNullOrWhiteSpace($out)) { throw 'output is required (e.g. Excel/T1_report.xlsx)' }
  $review = ConvertTo-TaskPilotBool (Get-TaskPilotProp $task 'requiresReview' $false)
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'output' $out.Trim()
  $prog = Get-TaskPilotArgString $ctx 'lastProgress' ''
  if (-not [string]::IsNullOrWhiteSpace($prog)) { Set-TaskPilotProp $task 'lastProgress' $prog.Trim() }
  Set-TaskPilotProp $task 'state' $(if ($review) { 'REVIEW' } else { 'DONE' })
  Set-TaskPilotProp $task 'missing' ''
  Set-TaskPilotProp $task 'retryAfter' ''
  Set-TaskPilotProp $task 'checkpoint' ''
  Set-TaskPilotProp $task 'checkpointReady' $false
  Set-TaskPilotProp $task 'failures' 0
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}
$script:MutatorBlock = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $missing = Get-TaskPilotArgString $ctx 'missing' ''
  if ([string]::IsNullOrWhiteSpace($missing)) { throw 'missing is required (what the task needs to continue)' }
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'state' 'BLOCKED'
  Set-TaskPilotProp $task 'missing' $missing.Trim()
  $prog = Get-TaskPilotArgString $ctx 'lastProgress' ''
  if (-not [string]::IsNullOrWhiteSpace($prog)) { Set-TaskPilotProp $task 'lastProgress' $prog.Trim() }
  if ($ctx.ContainsKey('checkpoint')) { Set-TaskPilotProp $task 'checkpoint' ([string]$ctx['checkpoint']) }
  Set-TaskPilotProp $task 'checkpointReady' $false
  Set-TaskPilotProp $task 'retryAfter' ''
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}
$script:MutatorApprove = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $state = [string](Get-TaskPilotProp $task 'state' '')
  if ($state -ne 'REVIEW') { throw ('task ' + [string]$task.id + ' is not in REVIEW (state=' + $state + ')') }
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'state' 'DONE'
  Set-TaskPilotProp $task 'missing' ''
  Set-TaskPilotProp $task 'retryAfter' ''
  Set-TaskPilotProp $task 'checkpoint' ''
  Set-TaskPilotProp $task 'checkpointReady' $false
  Set-TaskPilotProp $task 'failures' 0
  $prev = [string](Get-TaskPilotProp $task 'lastProgress' '')
  $line = 'Approved by user ' + $now
  if (-not $prev.Trim()) { Set-TaskPilotProp $task 'lastProgress' $line }
  elseif ($prev -notmatch 'Approved by user ') { Set-TaskPilotProp $task 'lastProgress' ($prev.TrimEnd() + "`n" + $line) }
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}
$script:MutatorReject = {
  param($data, $ctx)
  $task = Get-TaskPilotTaskOrThrow $data (Get-TaskPilotArgString $ctx 'id')
  $state = [string](Get-TaskPilotProp $task 'state' '')
  if ($state -ne 'REVIEW') { throw ('task ' + [string]$task.id + ' is not in REVIEW (state=' + $state + ')') }
  $note = Get-TaskPilotArgString $ctx 'note' ''
  if ([string]::IsNullOrWhiteSpace($note)) { throw 'note is required (what should change)' }
  $now = Get-TaskPilotNowText
  Set-TaskPilotProp $task 'state' 'REOPEN'
  Set-TaskPilotProp $task 'attempts' 0
  Set-TaskPilotProp $task 'failures' 0
  Set-TaskPilotProp $task 'reopenNote' $note.Trim()
  Set-TaskPilotProp $task 'missing' ''
  Set-TaskPilotProp $task 'retryAfter' ''
  Set-TaskPilotProp $task 'checkpointReady' $false
  Set-TaskPilotProp $task 'updatedAt' $now
  return $task
}

function Invoke-TaskPilotOrchestration([string]$Command, [hashtable]$ArgsMap) {
  $orch = Join-Path $PSScriptRoot "TaskPilot-Orchestration.ps1"
  if (-not (Test-Path -LiteralPath $orch -PathType Leaf)) { throw "TaskPilot-Orchestration.ps1 not found" }
  $ps = Get-TaskPilotPowerShellCommand
  $a = @()
  if ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT) { $a += @("-ExecutionPolicy", "Bypass") }
  $a += @("-NoProfile", "-File", $orch, "-Root", $Root, "-Command", $Command)
  $get = { param($k) if ($ArgsMap.ContainsKey($k) -and $null -ne $ArgsMap[$k]) { [string]$ArgsMap[$k] } else { "" } }
  switch ($Command) {
    "qget" { $a += @("-TaskId", (& $get "id")) }
    "launch" { $a += @("-TaskId", (& $get "id")); if ($ArgsMap["dryRun"] -eq $true) { $a += "-DryRun" } }
    "gate" {
      $a += @("-GateAction", (& $get "action")); if (& $get "lane") { $a += @("-Lane", (& $get "lane")) }
      if (& $get "id") { $a += @("-Id", (& $get "id")) }
      if (& $get "pid") { $a += @("-ProcessId", (& $get "pid")) }
      if (& $get "limitMinutes") { $a += @("-LimitMinutes", (& $get "limitMinutes")) }
      if (& $get "board") { $a += @("-Board", (& $get "board")) }
    }
    "brief-similarity" { $a += @("-Brief", (& $get "brief"), "-PreviousBrief", (& $get "previousBrief")) }
    "qdetect" { $a += @("-LogPath", (& $get "logPath")); if (& $get "provider") { $a += @("-Provider", (& $get "provider")) } }
    "mark-limit" { $a += @("-Verdict", (& $get "verdict"), "-TaskId", (& $get "id")); if (& $get "provider") { $a += @("-Provider", (& $get "provider")) }; if (& $get "retryMin") { $a += @("-RetryMin", (& $get "retryMin")) } }
  }
  $res = Invoke-TaskPilotProcess -FilePath $ps -Arguments $a -WorkingDirectory $Root -TimeoutSeconds 60
  $txt = ([string]$res.StdOut).Trim()
  if ($txt) { try { return (ConvertFrom-Json -InputObject $txt) } catch { } }
  $err = (([string]$res.StdErr) + " " + $txt).Trim()
  if ($err) { throw ("orchestration " + $Command + " failed (exit " + $res.ExitCode + "): " + $err) }
  return [ordered]@{ ok = ($res.ExitCode -eq 0); exitCode = $res.ExitCode }
}

function Invoke-TaskPilotTool([string]$Name, [hashtable]$ArgsMap) {
  [void](Test-TaskPilotToolPermission $Name $ArgsMap)
  switch ($Name) {
    'taskpilot_list' { return (Invoke-TaskPilotList $Root $ArgsMap) }
    'taskpilot_get' { return (Invoke-TaskPilotGet $Root $ArgsMap) }
    'taskpilot_add' { return (Invoke-TaskPilotMutate $Root $script:MutatorAdd $ArgsMap) }
    'taskpilot_claim' { return (Invoke-TaskPilotMutate $Root $script:MutatorClaim $ArgsMap) }
    'taskpilot_update' { return (Invoke-TaskPilotMutate $Root $script:MutatorUpdate $ArgsMap) }
    'taskpilot_dispatch' { return (Invoke-TaskPilotMutate $Root $script:MutatorDispatch $ArgsMap) }
    'taskpilot_complete' { return (Invoke-TaskPilotMutate $Root $script:MutatorComplete $ArgsMap) }
    'taskpilot_block' { return (Invoke-TaskPilotMutate $Root $script:MutatorBlock $ArgsMap) }
    'taskpilot_approve' { return (Invoke-TaskPilotMutate $Root $script:MutatorApprove $ArgsMap) }
    'taskpilot_reject' { return (Invoke-TaskPilotMutate $Root $script:MutatorReject $ArgsMap) }
    'taskpilot_eligible' { return (Invoke-TaskPilotOrchestration 'eligible' $ArgsMap) }
    'taskpilot_qget' { return (Invoke-TaskPilotOrchestration 'qget' $ArgsMap) }
    'taskpilot_launch' { return (Invoke-TaskPilotOrchestration 'launch' $ArgsMap) }
    'taskpilot_runner_status' { return (Invoke-TaskPilotOrchestration 'runner-status' $ArgsMap) }
    'taskpilot_gate' { return (Invoke-TaskPilotOrchestration 'gate' $ArgsMap) }
    'taskpilot_brief_similarity' { return (Invoke-TaskPilotOrchestration 'brief-similarity' $ArgsMap) }
    'taskpilot_qdetect' { return (Invoke-TaskPilotOrchestration 'qdetect' $ArgsMap) }
    default { throw ('unknown taskpilot tool: ' + $Name) }
  }
}

function Get-TaskPilotToolDefinitions {
  $reviewNote = 'Set true if the task should stop in REVIEW for human approval before DONE.'
  $tools = @(
    [ordered]@{
      name = 'taskpilot_list'
      description = 'List TaskPilot board tasks (summaries). Use filter active, waiting (BLOCKED+REVIEW), review, done or all.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          filter = [ordered]@{ type = 'string'; enum = @('active','waiting','review','done','all'); description = 'Which tasks to return (default all).' }
        }
      }
    }
    [ordered]@{
      name = 'taskpilot_get'
      description = 'Get one TaskPilot task by id (e.g. T1), including request, criteria, checkpoint, output and state.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{ id = [ordered]@{ type = 'string'; description = 'Task id, e.g. T1.' } }
        required = @('id')
      }
    }
    [ordered]@{
      name = 'taskpilot_add'
      description = 'Add a queued task to the TaskPilot board. Returns the new task (id auto-assigned).'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          title = [ordered]@{ type = 'string'; description = 'Short task title.' }
          request = [ordered]@{ type = 'string'; description = 'What to do.' }
          folder = [ordered]@{ type = 'string'; description = 'Folder under Work/ and Done/ (optional).' }
          criteria = [ordered]@{ type = 'string'; description = 'Acceptance criteria (optional).' }
          requester = [ordered]@{ type = 'string'; description = 'Requester name/email (optional).' }
          priority = [ordered]@{ type = 'string'; enum = @('High','Normal','Low') }
          type = [ordered]@{ type = 'string'; enum = @('DOC','CODE','MIXED') }
          template = [ordered]@{ type = 'string'; description = 'Template id (default blank).' }
          tools = [ordered]@{ type = 'string'; description = 'Comma-separated tools (optional).' }
          notes = [ordered]@{ type = 'string'; description = 'Extra notes (optional).' }
          notBefore = [ordered]@{ type = 'string'; description = 'Earliest date YYYY-MM-DD (optional).' }
          requiresReview = [ordered]@{ type = 'boolean'; description = $reviewNote }
          agent = [ordered]@{ type = 'string'; description = 'Execution agent id from System/agents.json (default copilot).' }
          model = [ordered]@{ type = 'string'; description = 'Optional model for CLI agents (e.g. OpenCode provider/model).' }
          session = [ordered]@{ type = 'string'; description = 'Optional CLI agent session id (e.g. OpenCode ses_...).' }
        }
        required = @('title')
      }
    }
    [ordered]@{
      name = 'taskpilot_claim'
      description = 'Claim a NEW/REOPEN task (or recover a stale STARTED/IN_PROGRESS claim): sets STARTED, increments attempts, updates claimedAt, checkpointReady=false. Rejects another active claim.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{ id = [ordered]@{ type = 'string'; description = 'Task id, e.g. T1.' } }
        required = @('id')
      }
    }
    [ordered]@{
      name = 'taskpilot_update'
      description = 'Update agent-owned fields of a task (state, lastProgress, missing, output, checkpoint, checkpointReady, attempts, failures, claimedAt, retryAfter, archivedAt).'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          id = [ordered]@{ type = 'string' }
          state = [ordered]@{ type = 'string'; enum = @('NEW','STARTED','IN_PROGRESS','BLOCKED','REVIEW','DONE','REOPEN','CANCELLED') }
          lastProgress = [ordered]@{ type = 'string' }
          missing = [ordered]@{ type = 'string' }
          output = [ordered]@{ type = 'string' }
          checkpoint = [ordered]@{ type = 'string' }
          checkpointReady = [ordered]@{ type = 'boolean' }
          attempts = [ordered]@{ type = 'integer'; minimum = 0 }
          failures = [ordered]@{ type = 'integer'; minimum = 0 }
          claimedAt = [ordered]@{ type = 'string' }
          retryAfter = [ordered]@{ type = 'string' }
          archivedAt = [ordered]@{ type = 'string' }
        }
        required = @('id')
      }
    }
    [ordered]@{
      name = 'taskpilot_dispatch'
      description = 'Supervisor/orchestrator only: assign a queued NEW/REOPEN task to an available specialized agent (optionally with a model). Clears any previous session; records the dispatch in lastProgress.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          id = [ordered]@{ type = 'string' }
          agent = [ordered]@{ type = 'string'; description = 'Available agent id from System/agents.json (e.g. opencode).' }
          model = [ordered]@{ type = 'string'; description = 'Optional model override for the assigned agent.' }
        }
        required = @('id','agent')
      }
    }
    [ordered]@{
      name = 'taskpilot_complete'
      description = 'Finish a task with its output path. Moves to DONE, or to REVIEW when requiresReview=true (human must approve). Handover sidecar is written for DONE.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          id = [ordered]@{ type = 'string' }
          output = [ordered]@{ type = 'string'; description = 'Output path relative to Done/ (e.g. Excel/T1_report.xlsx).' }
          lastProgress = [ordered]@{ type = 'string'; description = 'Optional final progress note.' }
        }
        required = @('id','output')
      }
    }
    [ordered]@{
      name = 'taskpilot_block'
      description = 'Block a task waiting for the user: sets BLOCKED and records missing (what is needed).'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          id = [ordered]@{ type = 'string' }
          missing = [ordered]@{ type = 'string'; description = 'What is missing / needs user action.' }
          lastProgress = [ordered]@{ type = 'string' }
          checkpoint = [ordered]@{ type = 'string' }
        }
        required = @('id','missing')
      }
    }
    [ordered]@{
      name = 'taskpilot_approve'
      description = 'Approve a task in REVIEW: sets DONE, records approval, and writes the Done handover sidecar.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{ id = [ordered]@{ type = 'string' } }
        required = @('id')
      }
    }
    [ordered]@{
      name = 'taskpilot_reject'
      description = 'Reject a task in REVIEW: sets REOPEN with a reopenNote explaining what to change.'
      inputSchema = [ordered]@{
        type = 'object'
        properties = [ordered]@{
          id = [ordered]@{ type = 'string' }
          note = [ordered]@{ type = 'string'; description = 'What should change.' }
        }
        required = @('id','note')
      }
    }
    [ordered]@{ name = 'taskpilot_eligible'; description = 'List runnable TaskPilot tasks (NEW/REOPEN) ordered by priority and board order.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{} } }
    [ordered]@{ name = 'taskpilot_qget'; description = 'Choose the model for a runnable task using TaskPilot policy (free/Go, quota, peak, cooldowns, holds). Returns {ok,blocked,taskId,model,reason,retryAfterEpoch}.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{ id = [ordered]@{ type = 'string'; description = 'Task id, e.g. T1.' } }; required = @('id') } }
    [ordered]@{ name = 'taskpilot_launch'; description = 'Launch the TaskPilot runner detached for a runnable task (checks model policy and parallel slots). Returns {ok,taskId,pid,model,log}.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{ id = [ordered]@{ type = 'string' }; dryRun = [ordered]@{ type = 'boolean' } }; required = @('id') } }
    [ordered]@{ name = 'taskpilot_runner_status'; description = 'Return runner status: paused flag, last runner state, quota state, active holds and model list availability.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{} } }
    [ordered]@{ name = 'taskpilot_gate'; description = 'Heavy-work gate (build/pipe lanes, mutually exclusive): action=status|check|acquire|release|reap|who with lane, id, pid, limitMinutes, board.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{ action = [ordered]@{ type = 'string'; enum = @('status','check','acquire','release','reap','who') }; lane = [ordered]@{ type = 'string'; enum = @('build','pipe') }; id = [ordered]@{ type = 'string' }; pid = [ordered]@{ type = 'integer' }; limitMinutes = [ordered]@{ type = 'integer' }; board = [ordered]@{ type = 'string' } }; required = @('action') } }
    [ordered]@{ name = 'taskpilot_brief_similarity'; description = 'Compare two brief files; returns similarity 0..1 and blocked when >= 0.99.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{ brief = [ordered]@{ type = 'string' }; previousBrief = [ordered]@{ type = 'string' } }; required = @('brief','previousBrief') } }
    [ordered]@{ name = 'taskpilot_qdetect'; description = 'Classify an agent run log (OK/FREE_LIMIT/PAID_LIMIT/AUTH_ERROR) and return retry minutes.'; inputSchema = [ordered]@{ type = 'object'; properties = [ordered]@{ logPath = [ordered]@{ type = 'string' }; provider = [ordered]@{ type = 'string' } }; required = @('logPath') } }
  )
  return $tools
}

function New-TaskPilotToolResult($Value, [bool]$IsError = $false) {
  $text = ""
  if ($Value -is [string]) { $text = $Value }
  else { $text = ConvertTo-Json -InputObject $Value -Depth 25 -Compress }
  $content = @([ordered]@{ type = 'text'; text = $text })
  return [ordered]@{ content = $content; isError = $IsError }
}

function Invoke-TaskPilotMcpServer {
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  $stdin = New-Object System.IO.StreamReader([Console]::OpenStandardInput(), $utf8, $true)
  $stdout = New-Object System.IO.StreamWriter([Console]::OpenStandardOutput(), $utf8)
  $stdout.AutoFlush = $true
  $tools = Get-TaskPilotToolDefinitions
  if ($script:McpAgentId) {
    $tools = @($tools | Where-Object { try { Test-TaskPilotToolPermission ([string]$_.name) @{}; $true } catch { $false } })
  }
  $instructions = "TaskPilot board tools. Use taskpilot_claim before starting a NEW/REOPEN task, update checkpoint/lastProgress while working, and finish with taskpilot_complete (which moves to REVIEW instead of DONE when requiresReview=true). Use taskpilot_block when the user must provide something. Read System/AGENT.md for the full task rules."
  while ($true) {
    $line = $stdin.ReadLine()
    if ($null -eq $line) { break }
    if ($line.Length -gt 0 -and $line[0] -eq [char]0xFEFF) { $line = $line.Substring(1) }
    $brace = $line.IndexOfAny([char[]]@('{', '['))
    if ($brace -gt 0) { $line = $line.Substring($brace) }
    if ([string]::IsNullOrWhiteSpace($line)) { continue }
    $req = $null
    try { $req = $line | ConvertFrom-Json }
    catch {
      $errResp = [ordered]@{ jsonrpc = '2.0'; id = $null; error = [ordered]@{ code = -32700; message = 'Parse error' } }
      $stdout.WriteLine((ConvertTo-Json -InputObject $errResp -Depth 10 -Compress))
      $stdout.Flush()
      continue
    }
    if ($null -eq $req) { continue }
    $hasId = $null -ne $req.PSObject.Properties['id']
    if (-not $hasId) { continue }  # notification (e.g. notifications/initialized)
    $reqId = $req.id
    $method = [string](Get-TaskPilotProp $req 'method' '')
    $resp = $null
    try {
      if ($method -eq 'initialize') {
        $pv = '2024-11-05'
        $params = Get-TaskPilotProp $req 'params' $null
        if ($null -ne $params) {
          $cpv = [string](Get-TaskPilotProp $params 'protocolVersion' '')
          if ($cpv) { $pv = $cpv }
        }
        $resp = [ordered]@{
          jsonrpc = '2.0'
          id = $reqId
          result = [ordered]@{
            protocolVersion = $pv
            capabilities = [ordered]@{ tools = [ordered]@{} }
            serverInfo = [ordered]@{ name = 'TaskPilot'; version = '1.0.0' }
            instructions = $instructions
          }
        }
      } elseif ($method -eq 'ping') {
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; result = [ordered]@{} }
      } elseif ($method -eq 'tools/list') {
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; result = [ordered]@{ tools = $tools } }
      } elseif ($method -eq 'tools/call') {
        $params = Get-TaskPilotProp $req 'params' $null
        $name = [string](Get-TaskPilotProp $params 'name' '')
        $argObj = Get-TaskPilotProp $params 'arguments' $null
        $argMap = ConvertTo-TaskPilotTaskMap $argObj
        try {
          $toolRes = Invoke-TaskPilotTool $name $argMap
          $mcpResult = New-TaskPilotToolResult $toolRes $false
        } catch {
          $mcpResult = New-TaskPilotToolResult ('Error: ' + $_.Exception.Message) $true
        }
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; result = $mcpResult }
      } elseif ($method -eq 'resources/list') {
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; result = [ordered]@{ resources = @() } }
      } elseif ($method -eq 'prompts/list') {
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; result = [ordered]@{ prompts = @() } }
      } else {
        $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; error = [ordered]@{ code = -32601; message = ('Method not found: ' + $method) } }
      }
    } catch {
      $resp = [ordered]@{ jsonrpc = '2.0'; id = $reqId; error = [ordered]@{ code = -32603; message = $_.Exception.Message } }
    }
    if ($null -ne $resp) {
      $stdout.WriteLine((ConvertTo-Json -InputObject $resp -Depth 30 -Compress))
      $stdout.Flush()
    }
  }
}

if ($Config) {
  $isWin = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
  $mcpScript = Join-Path $PSScriptRoot "TaskPilot-Mcp.ps1"
  $fmt = if ($ConfigFormat) { $ConfigFormat.Trim().ToLowerInvariant() } else { 'mcpservers' }
  $callerId = ([string]$AgentId).Trim()
  if (-not $callerId -and $fmt -eq 'opencode') { $callerId = 'opencode' }
  if ($isWin) { $exe = 'powershell.exe'; $argsList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $mcpScript, '-Root', $Root, '-Mcp') }
  else {
    $exe = 'pwsh'
    $cand = Join-Path $HOME '.local/share/taskpilot-pwsh/pwsh'
    if (Test-Path -LiteralPath $cand -PathType Leaf) { $exe = $cand }
    elseif ($env:TASKPILOT_PWSH -and (Test-Path -LiteralPath $env:TASKPILOT_PWSH -PathType Leaf)) { $exe = $env:TASKPILOT_PWSH }
    $argsList = @('-NoProfile', '-File', $mcpScript, '-Root', $Root, '-Mcp')
  }
  if ($callerId) { $argsList += @('-AgentId', $callerId) }
  if ($fmt -eq 'opencode') {
    $out = [ordered]@{ mcp = [ordered]@{ taskpilot = [ordered]@{ type = 'local'; command = @($exe) + $argsList; enabled = $true } } }
  } elseif ($fmt -eq 'vscode') {
    $out = [ordered]@{ servers = [ordered]@{ taskpilot = [ordered]@{ type = 'stdio'; command = $exe; args = $argsList } } }
  } else {
    $out = [ordered]@{ mcpServers = [ordered]@{ taskpilot = [ordered]@{ command = $exe; args = $argsList } } }
  }
  Write-Output (ConvertTo-Json -InputObject $out -Depth 8)
  exit 0
}

if ($Mcp -or $Command -ieq 'mcp') {
  Invoke-TaskPilotMcpServer
  exit 0
}

$cmd = $Command.Trim().ToLowerInvariant()
if (-not $cmd) {
  [Console]::Error.WriteLine('ERROR: -Command is required (list|get|add|claim|update|dispatch|complete|block|approve|reject) or use -Mcp')
  exit 2
}
try {
  $argsMap = ConvertTo-TaskPilotArgs $Json $Id
  $result = $null
  switch ($cmd) {
    'list' { $result = Invoke-TaskPilotList $Root $argsMap }
    'get' { $result = Invoke-TaskPilotGet $Root $argsMap }
    'add' { $result = Invoke-TaskPilotMutate $Root $script:MutatorAdd $argsMap }
    'claim' { $result = Invoke-TaskPilotMutate $Root $script:MutatorClaim $argsMap }
    'update' { $result = Invoke-TaskPilotMutate $Root $script:MutatorUpdate $argsMap }
    'dispatch' { $result = Invoke-TaskPilotMutate $Root $script:MutatorDispatch $argsMap }
    'complete' { $result = Invoke-TaskPilotMutate $Root $script:MutatorComplete $argsMap }
    'block' { $result = Invoke-TaskPilotMutate $Root $script:MutatorBlock $argsMap }
    'approve' { $result = Invoke-TaskPilotMutate $Root $script:MutatorApprove $argsMap }
    'reject' { $result = Invoke-TaskPilotMutate $Root $script:MutatorReject $argsMap }
    'eligible' { $result = Invoke-TaskPilotOrchestration 'eligible' $argsMap }
    'qget' { $result = Invoke-TaskPilotOrchestration 'qget' $argsMap }
    'launch' { $result = Invoke-TaskPilotOrchestration 'launch' $argsMap }
    'runner-status' { $result = Invoke-TaskPilotOrchestration 'runner-status' $argsMap }
    'gate' { $result = Invoke-TaskPilotOrchestration 'gate' $argsMap }
    'brief-similarity' { $result = Invoke-TaskPilotOrchestration 'brief-similarity' $argsMap }
    'qdetect' { $result = Invoke-TaskPilotOrchestration 'qdetect' $argsMap }
    default { throw ('unknown command: ' + $cmd) }
  }
  $text = ConvertTo-Json -InputObject $result -Depth 25
  [Console]::Out.WriteLine($text)
  exit 0
} catch {
  [Console]::Error.WriteLine('ERROR: ' + $_.Exception.Message)
  exit 1
}
