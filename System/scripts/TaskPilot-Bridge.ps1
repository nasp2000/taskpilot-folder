<#
.SYNOPSIS
  TaskPilot local bridge: serves System/index.html on http://127.0.0.1:<port>/ and applies the
  automation (Task Scheduler watcher + keep-awake) from the page. No admin rights, loopback only.

.DESCRIPTION
  Launched hidden by System/scripts/TaskPilot.vbs (or TaskPilot.cmd), or manually for debugging.
  Plain System.Net.Sockets.TcpListener on 127.0.0.1 (no HTTP.sys URL ACL / admin needed).

  Routes (all /api requests except /api/ping must send header X-TaskPilot: 1):
    GET  /                  System/index.html (always read fresh from disk)
    GET  /api/ping          bridge identity
    GET  /api/block         raw JSON of the taskpilot-tasks block (conflict detection)
    GET  /api/status        Task Scheduler / Startup status + last watch-state.json summary
    POST /api/run           run TaskPilot-Watch.ps1 -Once -RunNow now (manual Run now button;
                            bypasses closed schedule, 15-min settle wait and cooldown) -> output + watchState
    POST /api/save          {html, base} -> snapshot to System/Archive/index-snapshots/, write System/index.html
                            (409 conflict when disk block differs from base)
    POST /api/schedule      {everyMinutes, scheduler, keepAwake} -> Install-TaskPilotScheduler.ps1

  Never touches Work/, Done/, the ledger or the database. Single instance via mutex
  Local\TaskPilotBridge; a second launch just opens the browser.

.PARAMETER Root
  TaskPilot folder. Default: two levels above this script.

.PARAMETER Port
  Loopback port (default 47800).

.PARAMETER Open
  Open http://127.0.0.1:<port>/ in the default browser after listening.

.PARAMETER NoBrowser
  Never open a browser (second launch / tests).

.PARAMETER SchedulerDryRun
  Pass -DryRun to Install-TaskPilotScheduler.ps1 (no Task Scheduler changes; tests / preview).

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\TaskPilot-Bridge.ps1 -Open
#>
[CmdletBinding()]
param(
  [string]$Root = "",
  [int]$Port = 47800,
  [switch]$Open,
  [switch]$NoBrowser,
  [switch]$SchedulerDryRun
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")
. (Join-Path $PSScriptRoot "TaskPilot-Models.ps1")
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
}
$Root = (Resolve-Path -LiteralPath $Root).Path
$Inv = [System.Globalization.CultureInfo]::InvariantCulture
$indexPath = Join-Path $Root "System/index.html"
$installerPath = Join-Path $PSScriptRoot "Install-TaskPilotScheduler.ps1"
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
$baseUrl = "http://127.0.0.1:" + $Port + "/"

$mutex = $null
try {
  $created = $false
  $mutex = New-Object System.Threading.Mutex($true, "Local\TaskPilotBridge", [ref]$created)
  if (-not $created) {
    if (-not $NoBrowser) { try { Start-Process $baseUrl } catch { } }
    Write-Output ("TaskPilot-Bridge already running at " + $baseUrl)
    return
  }
} catch { $mutex = $null }

function Read-Utf8([string]$Path) {
  return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}

function Write-Utf8NoBom([string]$Path, [string]$Text) {
  $enc = New-Object System.Text.UTF8Encoding($false)
  [System.IO.File]::WriteAllText($Path, $Text, $enc)
}

function Get-TaskBlock([string]$Html) {
  $m = [regex]::Match($Html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  if (-not $m.Success) { return $null }
  return $m.Groups[1].Value.Trim()
}
function Get-TextSha256([string]$Text) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    return ([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant())
  } finally { $sha.Dispose() }
}

function Send-Response($Stream, [int]$Status, [string]$ContentType, [byte[]]$BodyBytes) {
  $reason = "OK"
  if ($Status -eq 204) { $reason = "No Content" }
  elseif ($Status -eq 400) { $reason = "Bad Request" }
  elseif ($Status -eq 403) { $reason = "Forbidden" }
  elseif ($Status -eq 404) { $reason = "Not Found" }
  elseif ($Status -eq 405) { $reason = "Method Not Allowed" }
  elseif ($Status -eq 409) { $reason = "Conflict" }
  elseif ($Status -eq 500) { $reason = "Internal Server Error" }
  $head = "HTTP/1.1 " + $Status + " " + $reason + "`r`nContent-Type: " + $ContentType +
    "`r`nContent-Length: " + $BodyBytes.Length + "`r`nCache-Control: no-store`r`nConnection: close`r`n`r`n"
  $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
  $Stream.Write($hb, 0, $hb.Length)
  if ($BodyBytes.Length -gt 0) { $Stream.Write($BodyBytes, 0, $BodyBytes.Length) }
  $Stream.Flush()
}

function Send-Json($Stream, [int]$Status, $Obj) {
  $json = ($Obj | ConvertTo-Json -Depth 8 -Compress)
  if ($null -eq $json) { $json = "null" }
  Send-Response $Stream $Status "application/json; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes($json))
}

function Read-Request($Stream) {
  $ms = New-Object System.IO.MemoryStream
  $buf = New-Object byte[] 8192
  $headerEnd = -1
  while ($headerEnd -lt 0) {
    $n = $Stream.Read($buf, 0, $buf.Length)
    if ($n -le 0) { return $null }
    $ms.Write($buf, 0, $n)
    $arr = $ms.ToArray()
    if ($arr.Length -gt 262144) { return $null }
    for ($i = 0; $i -le $arr.Length - 4; $i++) {
      if ($arr[$i] -eq 13 -and $arr[$i + 1] -eq 10 -and $arr[$i + 2] -eq 13 -and $arr[$i + 3] -eq 10) {
        $headerEnd = $i
        break
      }
    }
  }
  $all = $ms.ToArray()
  $headText = [System.Text.Encoding]::ASCII.GetString($all, 0, $headerEnd)
  $lines = $headText -split "`r`n"
  $first = ($lines[0] -split " ")[0..1]
  if ($first.Length -lt 2) { return $null }
  $method = $first[0].ToUpperInvariant()
  $path = ($first[1] -split '\?')[0]
  $headers = @{}
  for ($j = 1; $j -lt $lines.Length; $j++) {
    $idx = $lines[$j].IndexOf(":")
    if ($idx -gt 0) {
      $k = $lines[$j].Substring(0, $idx).Trim().ToLowerInvariant()
      $headers[$k] = $lines[$j].Substring($idx + 1).Trim()
    }
  }
  $contentLength = 0
  if ($headers.ContainsKey("content-length")) { [void][int]::TryParse($headers["content-length"], [ref]$contentLength) }
  if ($contentLength -lt 0) { $contentLength = 0 }
  if ($contentLength -gt 10485760) { return $null }
  $bodyStart = $headerEnd + 4
  $have = $all.Length - $bodyStart
  $bodyMs = New-Object System.IO.MemoryStream
  if ($have -gt 0) { $bodyMs.Write($all, $bodyStart, [Math]::Min($have, $contentLength)) }
  while ($bodyMs.Length -lt $contentLength) {
    $want = [Math]::Min($buf.Length, $contentLength - [int]$bodyMs.Length)
    $n = $Stream.Read($buf, 0, $want)
    if ($n -le 0) { break }
    $bodyMs.Write($buf, 0, $n)
  }
  $bodyText = ""
  if ($bodyMs.Length -gt 0) { $bodyText = [System.Text.Encoding]::UTF8.GetString($bodyMs.ToArray()) }
  return @{ Method = $method; Path = $path; Headers = $headers; Body = $bodyText }
}

function Invoke-Installer([hashtable]$Params) {
  if (-not (Test-Path -LiteralPath $installerPath)) { return @("InstallerError=Install-TaskPilotScheduler.ps1 missing") }
  try {
    $out = & $installerPath @Params 2>&1 | ForEach-Object { [string]$_ }
    return @($out)
  } catch {
    return @("InstallerError=" + $_.Exception.Message)
  }
}

function Get-StatusObject {
  $lines = Invoke-Installer @{ Root = $Root; Status = $true }
  $map = [ordered]@{}
  foreach ($ln in $lines) {
    $idx = $ln.IndexOf("=")
    if ($idx -gt 0) {
      $map[$ln.Substring(0, $idx).Trim()] = $ln.Substring($idx + 1).Trim()
    }
  }
  return $map
}

function Get-WatchState {
  $p = Join-Path $Root "System/state/watch-state.json"
  if (-not (Test-Path -LiteralPath $p)) { return $null }
  try { return ((Read-Utf8 $p) | ConvertFrom-Json) } catch { return $null }
}

function Quote-ProcessArg([string]$Value) {
  if ($Value -notmatch '[\s"]') { return $Value }
  $escaped = $Value -replace '(\\*)"', '$1$1\"'
  $escaped = $escaped -replace '(\\+)$', '$1$1'
  return '"' + $escaped + '"'
}

function Invoke-WatchNow {
  $watch = Join-Path $PSScriptRoot "TaskPilot-Watch.ps1"
  if (-not (Test-Path -LiteralPath $watch)) {
    return @{ ok = $false; triggered = $false; exitCode = -1; timedOut = $false; error = "TaskPilot-Watch.ps1 missing"; output = "" }
  }
  try {
    $psExe = (Get-Process -Id $PID).Path
    if ([string]::IsNullOrWhiteSpace($psExe)) { $psExe = "powershell.exe" }
    $argItems = @("-NoProfile", "-ExecutionPolicy", "Bypass", "-File", $watch, "-Root", $Root, "-Once", "-RunNow")
    if (-not $onWindows) { $argItems += "-NoOpen" }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $psExe
    $psi.Arguments = (($argItems | ForEach-Object { Quote-ProcessArg ([string]$_) }) -join " ")
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardInput = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.WorkingDirectory = $Root
    $proc = [System.Diagnostics.Process]::Start($psi)
    try { $proc.StandardInput.Close() } catch { }
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $timedOut = $false
    if (-not $proc.WaitForExit(120000)) {
      $timedOut = $true
      try { $proc.Kill() } catch { }
      try { [void]$proc.WaitForExit(5000) } catch { }
    }
    $outText = ""
    $errText = ""
    try { $outText = [string]$outTask.Result } catch { }
    try { $errText = [string]$errTask.Result } catch { }
    $text = ($outText + "`n" + $errText).Trim()
    $code = -1
    try { $code = $proc.ExitCode } catch { }
    $ok = ((-not $timedOut) -and ($code -eq 0))
    $error = ""
    if ($timedOut) { $error = "watcher timed out" }
    elseif (-not $ok) { $error = ($errText.Trim() -replace '\s+', ' ') }
    return @{
      ok = $ok
      triggered = [bool]($outText -match 'triggered via ')
      exitCode = $code
      timedOut = $timedOut
      error = $error
      output = $text
    }
  } catch {
    return @{ ok = $false; triggered = $false; exitCode = -1; timedOut = $false; error = $_.Exception.Message; output = "" }
  }
}

function Select-InstallerLines([string[]]$Lines) {
  $out = @()
  foreach ($ln in $Lines) {
    if ($ln -match '^(TaskName|EveryMinutes|Installed|Mode|StartupShortcut|StartupShortcutError|StartupArgs|Startup=|StartupError|StartupScript|StartupShortcut=|TaskSchedulerError|TaskNotInstalled|Removed|WouldRemove|WatchInstalled|AwakeInstalled|WatchStartup|AwakeStartup|Windows|Scheduler|CronSchedule|CronInstalled|CronCommand|CronBootCommand|CronError|WebInstalled|WebPort|WebMode|WebDetail|WebError|WebRemoved|WebUnit|WouldInstallWeb|WouldRemoveWeb|SelfUpdateInstalled|SelfUpdateError|SelfUpdateRemoved|WouldInstallSelfUpdate|WouldRemoveSelfUpdate|RunnerInstalled|RunnerMode|RunnerDetail|RunnerRemoved|RunnerError|WouldInstallRunner|WouldRemoveRunner|Kind|Script|WatchScript|Interval)=') {
      $out += $ln
    }
  }
  return @($out)
}

function Handle-Request($Stream, $Req) {
  $method = $Req.Method
  $path = $Req.Path
  $headers = $Req.Headers
  $body = $Req.Body

  $hostHeader = ""
  if ($headers.ContainsKey("host")) { $hostHeader = ([string]$headers["host"]).ToLowerInvariant() }
  if (@(("127.0.0.1:" + $Port), ("localhost:" + $Port)) -notcontains $hostHeader) {
    Send-Json $Stream 403 @{ ok = $false; error = "invalid host header" }
    return
  }

  if ($path -eq "/" -or $path -eq "/index.html") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-Json $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    Send-Response $Stream 200 "text/html; charset=utf-8" ([System.IO.File]::ReadAllBytes($indexPath))
    return
  }
  if ($path -eq "/favicon.ico") {
    Send-Response $Stream 204 "image/x-icon" ([byte[]]@())
    return
  }
  if ($path -eq "/api/ping") {
    Send-Json $Stream 200 @{ ok = $true; bridge = "TaskPilot-Bridge"; root = $Root; port = $Port; windows = $onWindows }
    return
  }
  if (-not $path.StartsWith("/api/")) { Send-Json $Stream 404 @{ ok = $false; error = "not found" }; return }

  $token = ""
  if ($headers.ContainsKey("x-taskpilot")) { $token = [string]$headers["x-taskpilot"] }
  if ($token -ne "1") { Send-Json $Stream 403 @{ ok = $false; error = "missing X-TaskPilot header" }; return }

  if ($path -eq "/api/agent-status") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $st = $null
    $stPath = Join-Path $Root "System/state/runner-state.json"
    if (Test-Path -LiteralPath $stPath -PathType Leaf) {
      try { $st = (Read-TaskPilotUtf8 $stPath | ConvertFrom-Json) } catch { $st = $null }
    }
    Send-Json $Stream 200 @{ ok = $true; state = $st; paused = (Test-Path -LiteralPath (Join-Path $Root 'System/state/runner-paused.txt') -PathType Leaf) }
    return
  }
  if ($path -eq "/api/agent-run") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $reqObj = $null
      if ($body) { try { $reqObj = $body | ConvertFrom-Json } catch { $reqObj = $null } }
      $tid = ""
      if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "taskId") { $tid = [string]$reqObj.taskId }
      Start-TaskPilotRunnerBackground $Root $tid
      Send-Json $Stream 200 @{ ok = $true; started = $true }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folder-zip") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      $zf = Get-TaskPilotFolderZipBytes $Root $fk $fp
      $sent = if ($true) { $zb = @($zf.Bytes); Send-Response $Stream 200 "application/zip" ([byte[]]$zb) }
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folder-file") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      $ff = Resolve-TaskPilotFolderFile $Root $fk $fp
      Send-Response $Stream 200 "application/octet-stream" ([System.IO.File]::ReadAllBytes($ff.FullName))
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/intake") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $io = if ($body) { $body | ConvertFrom-Json } else { $null }
      $itok = if ($io -and $io.PSObject.Properties.Name -contains "token") { [string]$io.token } else { "" }
      $ibb = Read-TaskPilotBoard $Root
      $iau = Get-TaskPilotProp (Get-TaskPilotProp $ibb.Data 'settings' $null) 'automation' $null
      $wantTok = [string](Get-TaskPilotProp $iau 'intakeToken' '')
      if (-not $wantTok) { Send-Json $Stream 403 @{ ok = $false; error = "inbound intake is disabled (set an intake token in Settings)" }; return }
      if ($itok -ne $wantTok) { Send-Json $Stream 403 @{ ok = $false; error = "invalid intake token" }; return }
      $ires = Add-TaskPilotIntakeTask $Root $io
      Send-Json $Stream 200 $ires
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/backup") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-Json $Stream 200 (New-TaskPilotBackup $Root) } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/restore") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $bo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $bn = if ($bo -and $bo.PSObject.Properties.Name -contains "name") { [string]$bo.name } else { "" }
      Send-Json $Stream 200 (Restore-TaskPilotBackup $Root $bn)
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/history") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-Json $Stream 200 (Get-TaskPilotHistory $Root) } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/history-file") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $ho = if ($body) { $body | ConvertFrom-Json } else { $null }
      $hk = if ($ho) { [string]$ho.kind } else { "" }
      $hr = if ($ho -and $ho.PSObject.Properties.Name -contains "path") { [string]$ho.path } else { "" }
      $hf = Resolve-TaskPilotHistoryFile $Root $hk $hr
      Send-Response $Stream 200 "application/octet-stream" ([System.IO.File]::ReadAllBytes($hf.FullName))
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folders") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      Send-Json $Stream 200 (Get-TaskPilotFolderListing $Root $fk $fp)
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agents") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-Json $Stream 200 (Get-TaskPilotAgentAvailability $Root) } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-Json $Stream 200 (Get-TaskPilotModelsReport $Root) } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models/save") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $mo = $body | ConvertFrom-Json
      $mf = [string]$mo.file
      Save-TaskPilotModelSelections $Root $mf $mo.selections | Out-Null
      Send-Json $Stream 200 (Get-TaskPilotModelsReport $Root)
    } catch { Send-Json $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models/refresh") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $started = @(Start-TaskPilotModelRefresh $Root)
      $msg = if ($started.Count -gt 0) { "Updating (no LLM): " + ($started -join ", ") + " - reload in ~1 min" } else { "Lists reloaded from TaskPilot System state." }
      Send-Json $Stream 200 @{ ok = $true; started = $started; message = $msg }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/go-usage") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-Json $Stream 200 (Get-TaskPilotGoUsage $Root) } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/update/status") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    Send-Json $Stream 200 @{ ok = $true; state = (Get-TaskPilotUpdateState $Root) }
    return
  }
  if ($path -eq "/api/update") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $dry = $false
    try { if ($body) { $obj = $body | ConvertFrom-Json; if ($null -ne $obj -and $obj.PSObject.Properties.Name -contains "dryRun") { $dry = [bool]$obj.dryRun } } } catch { $dry = $false }
    try {
      $ur = Invoke-TaskPilotSelfUpdate $Root $dry
      Send-Json $Stream 200 @{ ok = ($ur.ExitCode -eq 0 -and -not $ur.TimedOut); exitCode = $ur.ExitCode; timedOut = $ur.TimedOut; output = $ur.StdOut; error = $ur.StdErr; state = (Get-TaskPilotUpdateState $Root) }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agent-pause") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $paused = $false
    try { if ($body) { $po = $body | ConvertFrom-Json; if ($null -ne $po -and $po.PSObject.Properties.Name -contains "paused") { $paused = [bool]$po.paused } } } catch { $paused = $false }
    $pf = Join-Path $Root "System/state/runner-paused.txt"
    try {
      if ($paused) { [System.IO.File]::WriteAllText($pf, ("paused at " + (Get-Date).ToString("yyyy-MM-dd HH:mm")), (New-Object System.Text.UTF8Encoding($false))) }
      elseif (Test-Path -LiteralPath $pf) { Remove-Item -LiteralPath $pf -Force }
      Send-Json $Stream 200 @{ ok = $true; paused = $paused }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agent-cancel") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $tid = ""
    try { if ($body) { $co = $body | ConvertFrom-Json; if ($null -ne $co -and $co.PSObject.Properties.Name -contains "taskId") { $tid = [string]$co.taskId } } } catch { }
    if ($tid -notmatch '^T[0-9]+$') { Send-Json $Stream 400 @{ ok = $false; error = "taskId must be T<n>" }; return }
    try {
      $cf = Join-Path $Root ("System/state/cancel-" + $tid + ".txt")
      [System.IO.File]::WriteAllText($cf, (Get-Date).ToString("yyyy-MM-dd HH:mm"), (New-Object System.Text.UTF8Encoding($false)))
      Send-Json $Stream 200 @{ ok = $true; taskId = $tid }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  $as = [regex]::Match($path, '^/api/agent-sessions/([A-Za-z0-9_.-]+)$')
  if ($as.Success) {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $ss = Get-TaskPilotAgentSessions $Root $as.Groups[1].Value
      Send-Json $Stream 200 @{ ok = $true; agent = $ss.Agent; executable = $ss.Executable; sessions = @($ss.Sessions) }
    } catch { Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  $am = [regex]::Match($path, '^/api/agent-models/([A-Za-z0-9_.-]+)$')
  if ($am.Success) {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $m = Get-TaskPilotAgentModels $Root $am.Groups[1].Value
      Send-Json $Stream 200 @{ ok = $true; agent = $m.Agent; executable = $m.Executable; models = @($m.Models); recommended = @($m.Recommended) }
    } catch {
      Send-Json $Stream 500 @{ ok = $false; error = $_.Exception.Message }
    }
    return
  }

  if ($path -eq "/api/block") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-Json $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $curHtml = Read-Utf8 $indexPath
    $block = Get-TaskBlock $curHtml
    if ($null -eq $block) { Send-Json $Stream 500 @{ ok = $false; error = "task JSON block not found" }; return }
    Send-Json $Stream 200 @{ ok = $true; block = $block; hash = (Get-TextSha256 $curHtml) }
    return
  }

  if ($path -eq "/api/status") {
    if ($method -ne "GET") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    Send-Json $Stream 200 @{
      ok = $true
      windows = $onWindows
      schedulerDryRun = [bool]$SchedulerDryRun
      scheduler = Get-StatusObject
      watchState = Get-WatchState
      root = $Root
      port = $Port
    }
    return
  }

  if ($path -eq "/api/run") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $res = Invoke-WatchNow
    Send-Json $Stream 200 @{
      ok = [bool]$res.ok
      triggered = [bool]$res.triggered
      exitCode = [int]$res.exitCode
      timedOut = [bool]$res.timedOut
      error = [string]$res.error
      output = [string]$res.output
      watchState = Get-WatchState
    }
    return
  }

  if ($path -eq "/api/save") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $reqObj = $null
    try { $reqObj = $body | ConvertFrom-Json } catch { Send-Json $Stream 400 @{ ok = $false; error = "invalid JSON body" }; return }
    if ($null -eq $reqObj -or $null -eq $reqObj.html) { Send-Json $Stream 400 @{ ok = $false; error = "html required" }; return }
    $html = [string]$reqObj.html
    $base = ""
    if ($reqObj.PSObject.Properties.Name -contains "base") { $base = [string]$reqObj.base }
    $baseHash = ""
    if ($reqObj.PSObject.Properties.Name -contains "baseHash") { $baseHash = [string]$reqObj.baseHash }
    $newBlock = Get-TaskBlock $html
    if ($null -eq $newBlock) { Send-Json $Stream 400 @{ ok = $false; error = "task JSON block missing from html" }; return }
    try { $null = ($newBlock | ConvertFrom-Json) } catch { Send-Json $Stream 400 @{ ok = $false; error = "task JSON block is not valid JSON" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-Json $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $writeLock = New-Object System.Threading.Mutex($false, "Local\TaskPilotBoardWrite")
    $writeLocked = $false
    try { $writeLocked = $writeLock.WaitOne(30000) } catch [System.Threading.AbandonedMutexException] { $writeLocked = $true }
    if (-not $writeLocked) { try { $writeLock.Dispose() } catch { }; Send-Json $Stream 503 @{ ok = $false; error = "board busy, retry" }; return }
    try {
      $current = Read-Utf8 $indexPath
      $curBlock = Get-TaskBlock $current
      if ($null -eq $curBlock) { Send-Json $Stream 500 @{ ok = $false; error = "current System/index.html has no task JSON block" }; return }
      $curHash = Get-TextSha256 $current
      if ([string]::IsNullOrWhiteSpace($baseHash) -or $baseHash.Trim().ToLowerInvariant() -ne $curHash -or $curBlock -ne $base.Trim()) {
        Send-Json $Stream 409 @{ ok = $false; error = "conflict"; block = $curBlock; hash = $curHash }
        return
      }
      $snapRel = ""
      if ($current -ne $html) {
        $snapDir = Join-Path $Root "System/Archive/index-snapshots"
        if (-not (Test-Path -LiteralPath $snapDir)) { [void](New-Item -ItemType Directory -Path $snapDir -Force) }
        $stamp = (Get-Date).ToString("yyyyMMdd-HHmmss", $Inv)
        $snapName = "index-" + $stamp + ".html"
        $n = 2
        while (Test-Path -LiteralPath (Join-Path $snapDir $snapName)) {
          $snapName = "index-" + $stamp + "-" + $n + ".html"
          $n++
        }
        Write-Utf8NoBom (Join-Path $snapDir $snapName) $current
        try {
          $tmp = Join-Path $Root ("System/Temp/index-" + [guid]::NewGuid().ToString("N") + ".html")
          $tmpDir = Split-Path -Parent $tmp
          if (-not (Test-Path -LiteralPath $tmpDir)) { [void](New-Item -ItemType Directory -Path $tmpDir -Force) }
          Write-Utf8NoBom $tmp $html
          Move-Item -LiteralPath $tmp -Destination $indexPath -Force
        } catch {
          Write-Utf8NoBom $indexPath $html
        }
        $snapRel = "System/Archive/index-snapshots/" + $snapName
      }
      $savedHtml = if ($current -ne $html) { $html } else { $current }
      Send-Json $Stream 200 @{ ok = $true; block = $newBlock; hash = (Get-TextSha256 $savedHtml); snapshot = $snapRel }
      return
    } finally {
      try { $writeLock.ReleaseMutex() } catch { }
      try { $writeLock.Dispose() } catch { }
    }
  }

  if ($path -eq "/api/schedule") {
    if ($method -ne "POST") { Send-Json $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $reqObj = $null
    try { $reqObj = $body | ConvertFrom-Json } catch { Send-Json $Stream 400 @{ ok = $false; error = "invalid JSON body" }; return }
    $every = 30
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "everyMinutes") {
      try { $every = [int]$reqObj.everyMinutes } catch { $every = 0 }
    }
    if ($every -lt 1 -or $every -gt 1440) { Send-Json $Stream 400 @{ ok = $false; error = "everyMinutes must be between 1 and 1440" }; return }
    $wantScheduler = $true
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "scheduler") { $wantScheduler = [bool]$reqObj.scheduler }
    $wantAwake = $true
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "keepAwake") { $wantAwake = [bool]$reqObj.keepAwake }
    $wantWeb = $false
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "web") { $wantWeb = [bool]$reqObj.web }
    $webUser = ""; $webPass = ""; $webPassHash = ""
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "webUser") { $webUser = [string]$reqObj.webUser }
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "webPass") { $webPass = [string]$reqObj.webPass }
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "webPassHash") { $webPassHash = [string]$reqObj.webPassHash }
    $wantRunner = $false
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "runner") { $wantRunner = [bool]$reqObj.runner }
    $wantUpdates = $true
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "updates") { $wantUpdates = [bool]$reqObj.updates }

    $raw = @()
    if ($wantScheduler) {
      $a = @{ Root = $Root; EveryMinutes = $every }
      if ($wantWeb) { $a["Web"] = $true; if ($webUser) { $a["WebUser"] = $webUser }; if ($webPass) { $a["WebPass"] = $webPass }; if ($webPassHash) { $a["WebPassHash"] = $webPassHash } }
      if (-not $wantUpdates) { $a["NoSelfUpdate"] = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
      if (-not $wantWeb) {
        $a = @{ Root = $Root; NoWeb = $true }
        if ($SchedulerDryRun) { $a["DryRun"] = $true }
        $raw += Invoke-Installer $a
      }
    } else {
      $a = @{ Root = $Root; Remove = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
      if ($wantWeb) {
        $a = @{ Root = $Root; Web = $true; WebOnly = $true }
        if ($webUser) { $a["WebUser"] = $webUser }
        if ($webPass) { $a["WebPass"] = $webPass }
        if ($webPassHash) { $a["WebPassHash"] = $webPassHash }
        if ($SchedulerDryRun) { $a["DryRun"] = $true }
        $raw += Invoke-Installer $a
      } else {
        $a = @{ Root = $Root; NoWeb = $true }
        if ($SchedulerDryRun) { $a["DryRun"] = $true }
        $raw += Invoke-Installer $a
      }
    }
    if ($wantRunner) {
      $a = @{ Root = $Root; Runner = $true; RunnerOnly = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
    } else {
      $a = @{ Root = $Root; NoRunner = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
    }
    if ($wantAwake) {
      $a = @{ Root = $Root; Awake = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
    } else {
      $a = @{ Root = $Root; Awake = $true; Remove = $true }
      if ($SchedulerDryRun) { $a["DryRun"] = $true }
      $raw += Invoke-Installer $a
    }
    $lines = Select-InstallerLines $raw
    Send-Json $Stream 200 @{
      ok = $true
      everyMinutes = $every
      scheduler = $wantScheduler
      keepAwake = $wantAwake
      web = $wantWeb
      runner = $wantRunner
      updates = $wantUpdates
      lines = $lines
      schedulerStatus = Get-StatusObject
    }
    return
  }

  Send-Json $Stream 404 @{ ok = $false; error = "not found" }
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
try {
  $listener.Start()
} catch {
  $pingOk = $false
  try {
    $p = Invoke-RestMethod -Uri ($baseUrl + "api/ping") -TimeoutSec 2
    if ($p -and $p.ok) { $pingOk = $true }
  } catch { }
  if ($pingOk -and -not $NoBrowser) { try { Start-Process $baseUrl } catch { } }
  Write-Output ("TaskPilot-Bridge could not listen on 127.0.0.1:" + $Port + " - " + $_.Exception.Message)
  if ($mutex) { try { $mutex.ReleaseMutex() } catch { } }
  if (-not $pingOk) { exit 1 }
  return
}

Write-Output ("TaskPilot-Bridge listening at " + $baseUrl + " (root: " + $Root + ")")
if ($Open -and -not $NoBrowser) { try { Start-Process $baseUrl } catch { } }

try {
  while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
      $client.ReceiveTimeout = 15000
      $client.SendTimeout = 15000
      $stream = $client.GetStream()
      $req = Read-Request $stream
      if ($null -ne $req) {
        try { Handle-Request $stream $req } catch {
          try { Send-Json $stream 500 @{ ok = $false; error = $_.Exception.Message } } catch { }
        }
      }
    } catch {
      # client disconnected / timeout: keep serving
    } finally {
      try { $client.Close() } catch { }
    }
  }
} finally {
  try { $listener.Stop() } catch { }
  if ($mutex) { try { $mutex.ReleaseMutex() } catch { } }
}
