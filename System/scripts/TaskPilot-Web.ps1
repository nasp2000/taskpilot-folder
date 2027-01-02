# TaskPilot network web server (native PowerShell 5.1 / 7, no dependencies).
# Serves System/index.html on 0.0.0.0 (default port 8098) and saves edits back to System/index.html
# with snapshots + conflict detection (same contract as the local bridge, no scheduler/run endpoints).
# HTTP Basic auth is enabled only when both TASKPILOT_WEB_USER and a password/hash are configured.
# With no credentials the page is open on the local network so the user can set them on first use.
param(
  [string]$Root = "",
  [int]$Port = 8098,
  [string]$BindAddress = "0.0.0.0",
  [string]$WebUser = "",
  [string]$WebPass = "",
  [string]$WebPassHash = ""
)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "TaskPilot-Core.ps1")
. (Join-Path $PSScriptRoot "TaskPilot-Models.ps1")
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../.."))
}
$Root = [System.IO.Path]::GetFullPath($Root)
$indexPath = Join-Path $Root "System/index.html"
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
if ([string]::IsNullOrWhiteSpace($WebUser)) { $WebUser = [string]$env:TASKPILOT_WEB_USER }
if ([string]::IsNullOrWhiteSpace($WebPass)) { $WebPass = [string]$env:TASKPILOT_WEB_PASS }
if ([string]::IsNullOrWhiteSpace($WebPassHash)) { $WebPassHash = [string]$env:TASKPILOT_WEB_PASS_HASH }
if ($WebUser -match '[\r\n"\\]') { [Console]::Error.WriteLine("TaskPilot-Web: user must not contain newlines, quotes or backslashes"); exit 1 }
if ($WebPass -match '[\r\n]') { [Console]::Error.WriteLine("TaskPilot-Web: password must not contain newlines"); exit 1 }
function Get-Sha256Hex([string]$Text) {
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Text)
    return ([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant())
  } finally { $sha.Dispose() }
}
if (-not [string]::IsNullOrWhiteSpace($WebPassHash) -and [string]::IsNullOrWhiteSpace($WebUser)) {
  [Console]::Error.WriteLine("TaskPilot-Web: web user is required when a password hash is set"); exit 1
}
if ([string]::IsNullOrWhiteSpace($WebPassHash) -and -not [string]::IsNullOrWhiteSpace($WebPass) -and -not [string]::IsNullOrWhiteSpace($WebUser)) {
  $WebPassHash = Get-Sha256Hex ($WebUser + ":" + $WebPass)
}
$authEnabled = $false
$expectedHash = ""
if (-not [string]::IsNullOrWhiteSpace($WebUser) -or -not [string]::IsNullOrWhiteSpace($WebPassHash)) {
  if ([string]::IsNullOrWhiteSpace($WebUser) -or [string]::IsNullOrWhiteSpace($WebPassHash)) {
    [Console]::Error.WriteLine("TaskPilot-Web: set both web user and password, or leave both empty for open access")
    exit 1
  }
  $expectedHash = $WebPassHash.Trim().ToLowerInvariant()
  if ($expectedHash -notmatch '^[0-9a-f]{64}$') { [Console]::Error.WriteLine("TaskPilot-Web: invalid password hash (expected SHA-256 hex)"); exit 1 }
  $authEnabled = $true
}

function Get-WebEnvFilePath {
  if ($onWindows) { return "" }
  $base = $env:XDG_CONFIG_HOME
  if ([string]::IsNullOrWhiteSpace($base)) {
    if ([string]::IsNullOrWhiteSpace($env:HOME)) { return "" }
    $base = Join-Path $env:HOME '.config'
  }
  return (Join-Path $base 'taskpilot-web.env')
}
function Set-WebRuntimeAuth([string]$User, [string]$Pass, [string]$Hash) {
  $u = ([string]$User).Trim()
  $p = [string]$Pass
  $h = ([string]$Hash).Trim().ToLowerInvariant()
  if ($u -match '[\r\n"\\]') { throw 'web user must not contain newlines, quotes or backslashes' }
  if ($p -match '[\r\n]') { throw 'web password must not contain newlines' }
  if (-not [string]::IsNullOrWhiteSpace($h) -and [string]::IsNullOrWhiteSpace($u)) { throw 'web user is required when a password hash is set' }
  if ([string]::IsNullOrWhiteSpace($h) -and -not [string]::IsNullOrWhiteSpace($p)) {
    if ([string]::IsNullOrWhiteSpace($u)) { throw 'web user is required when setting a password' }
    $h = Get-Sha256Hex ($u + ':' + $p)
  }
  if (-not [string]::IsNullOrWhiteSpace($u) -or -not [string]::IsNullOrWhiteSpace($h)) {
    if ([string]::IsNullOrWhiteSpace($u) -or [string]::IsNullOrWhiteSpace($h)) { throw 'set both web user and password, or leave both empty for open access' }
    if ($h -notmatch '^[0-9a-f]{64}$') { throw 'invalid password hash (expected SHA-256 hex)' }
    $script:WebUser = $u
    $script:expectedHash = $h
    $script:authEnabled = $true
  } else {
    $script:WebUser = ''
    $script:expectedHash = ''
    $script:authEnabled = $false
  }
  $envPath = Get-WebEnvFilePath
  if ($envPath) {
    $envText = "# TaskPilot web: open access until user and password are set`n"
    if ($script:authEnabled) { $envText = 'TASKPILOT_WEB_USER="' + $script:WebUser + '"' + "`n" + 'TASKPILOT_WEB_PASS_HASH="' + $script:expectedHash + '"' + "`n" }
    Write-TaskPilotFileAtomic $envPath $envText
    try { & chmod 600 $envPath 2>$null } catch { }
  }
  return [ordered]@{ auth = $script:authEnabled; user = $script:WebUser }
}
function Read-Utf8([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return "" }
  return [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
}
function Write-Utf8NoBom([string]$Path, [string]$Text) {
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}
function Get-TaskBlock([string]$Html) {
  $m = [regex]::Match($Html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  if (-not $m.Success) { return $null }
  return $m.Groups[1].Value.Trim()
}
function Send-WebResponse($Stream, [int]$Status, [string]$ContentType, [byte[]]$BodyBytes, [string]$ExtraHeaders = "") {
  $reason = "OK"
  if ($Status -eq 204) { $reason = "No Content" }
  elseif ($Status -eq 400) { $reason = "Bad Request" }
  elseif ($Status -eq 401) { $reason = "Unauthorized" }
  elseif ($Status -eq 403) { $reason = "Forbidden" }
  elseif ($Status -eq 404) { $reason = "Not Found" }
  elseif ($Status -eq 405) { $reason = "Method Not Allowed" }
  elseif ($Status -eq 409) { $reason = "Conflict" }
  elseif ($Status -eq 423) { $reason = "Locked" }
  elseif ($Status -eq 413) { $reason = "Payload Too Large" }
  elseif ($Status -eq 500) { $reason = "Internal Server Error" }
  elseif ($Status -eq 503) { $reason = "Service Unavailable" }
  $extraPart = ""
  if (-not [string]::IsNullOrWhiteSpace($ExtraHeaders)) { $extraPart = $ExtraHeaders.Trim() + "`r`n" }
  $head = "HTTP/1.1 " + $Status + " " + $reason + "`r`nContent-Type: " + $ContentType +
    "`r`nContent-Length: " + $BodyBytes.Length + "`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n" +
    $extraPart + "`r`n"
  $hb = [System.Text.Encoding]::ASCII.GetBytes($head)
  $Stream.Write($hb, 0, $hb.Length)
  if ($BodyBytes.Length -gt 0) { $Stream.Write($BodyBytes, 0, $BodyBytes.Length) }
  $Stream.Flush()
}
function Send-WebJson($Stream, [int]$Status, $Obj, [string]$ExtraHeaders = "") {
  $json = ($Obj | ConvertTo-Json -Depth 8 -Compress)
  if ($null -eq $json) { $json = "null" }
  Send-WebResponse $Stream $Status "application/json; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes($json)) $ExtraHeaders
}
function Read-WebRequest($Stream) {
  $ms = New-Object System.IO.MemoryStream
  $buf = New-Object byte[] 8192
  $headerEnd = -1
  while ($headerEnd -lt 0) {
    $n = $Stream.Read($buf, 0, $buf.Length)
    if ($n -le 0) { return $null }
    $ms.Write($buf, 0, $n)
    $arr = $ms.ToArray()
    if ($arr.Length -gt 262144) { return @{ Oversize = $true } }
    for ($i = 0; $i -le $arr.Length - 4; $i++) {
      if ($arr[$i] -eq 13 -and $arr[$i + 1] -eq 10 -and $arr[$i + 2] -eq 13 -and $arr[$i + 3] -eq 10) { $headerEnd = $i; break }
    }
  }
  $all = $ms.ToArray()
  $headText = [System.Text.Encoding]::ASCII.GetString($all, 0, $headerEnd)
  $lines = $headText -split "`r`n"
  $first = ($lines[0] -split " ")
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
  if ($contentLength -gt 10485760) { return @{ Oversize = $true } }
  $bodyStart = $headerEnd + 4
  $bodyMs = New-Object System.IO.MemoryStream
  $have = $all.Length - $bodyStart
  if ($have -gt 0) { $bodyMs.Write($all, $bodyStart, [Math]::Min($have, $contentLength)) }
  while ($bodyMs.Length -lt $contentLength) {
    $n = $Stream.Read($buf, 0, $buf.Length)
    if ($n -le 0) { break }
    $bodyMs.Write($buf, 0, [Math]::Min($n, $contentLength - [int]$bodyMs.Length))
  }
  $bodyText = ""
  if ($bodyMs.Length -gt 0) { $bodyText = [System.Text.Encoding]::UTF8.GetString($bodyMs.ToArray()) }
  return @{ Method = $method; Path = $path; Headers = $headers; Body = $bodyText; Oversize = $false }
}

function Add-WebLog([string]$Line) {
  try {
    $logs = Join-Path $Root "System/logs"
    if (-not (Test-Path -LiteralPath $logs)) { [void](New-Item -ItemType Directory -Force -Path $logs) }
    Add-Content -LiteralPath (Join-Path $logs "web.log") -Value ("- " + (Get-Date).ToString("yyyy-MM-dd HH:mm:ss") + " | " + $Line) -Encoding UTF8
  } catch { }
}

function Test-WebAuth($Req) {
  if (-not $Req.Headers.ContainsKey("authorization")) { return $false }
  $a = [string]$Req.Headers["authorization"]
  if ($a.Length -lt 6 -or $a.Substring(0, 6).ToLowerInvariant() -ne "basic ") { return $false }
  try { $provided = [System.Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($a.Substring(6).Trim())) } catch { return $false }
  return ((Get-Sha256Hex $provided) -eq $expectedHash)
}

function Handle-WebRequest($Stream, $Req) {
  $body = $Req.Body
  $method = $Req.Method
  $path = $Req.Path
  $headers = $Req.Headers
  if ($Req.Oversize) { Send-WebJson $Stream 413 @{ ok = $false; error = "request too large" }; return }
  if ($authEnabled -and -not (Test-WebAuth $Req)) {
    Send-WebJson $Stream 401 @{ ok = $false; error = "authentication required" } 'WWW-Authenticate: Basic realm="TaskPilot"'
    return
  }
  if ($path -eq "/healthz") {
    Send-WebJson $Stream 200 @{ ok = $true; service = "TaskPilot-Web"; port = $Port }
    return
  }
  if ($path -eq "/" -or $path -eq "/index.html") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-WebJson $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $html = Read-Utf8 $indexPath
    $inject = "<script>window.__TASKPILOT_NETWORK__=true;</script>"
    if ($html -match '(?i)</head>') {
      $html = [regex]::Replace($html, '</head>', ($inject + '</head>'), 1)
    } else {
      $html = $inject + $html
    }
    Send-WebResponse $Stream 200 "text/html; charset=utf-8" ([System.Text.Encoding]::UTF8.GetBytes($html))
    return
  }
  if ($path -eq "/favicon.ico") { Send-WebResponse $Stream 204 "image/x-icon" ([byte[]]@()); return }
  if (-not $path.StartsWith("/api/")) { Send-WebJson $Stream 404 @{ ok = $false; error = "not found" }; return }
  $token = ""
  if ($headers.ContainsKey("x-taskpilot")) { $token = [string]$headers["x-taskpilot"] }
  if ($token -ne "1") { Send-WebJson $Stream 403 @{ ok = $false; error = "missing X-TaskPilot header" }; return }

  if ($path -eq "/api/ping") {
    Send-WebJson $Stream 200 @{ ok = $true; bridge = "TaskPilot-Web"; network = $true; port = $Port; windows = $onWindows; auth = $authEnabled }
    return
  }
  if ($path -eq "/api/status") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $map = [ordered]@{}
    try {
      $inst = Join-Path $PSScriptRoot "Install-TaskPilotScheduler.ps1"
      $ps = Get-TaskPilotPowerShellCommand
      $ia = @()
      if ($onWindows) { $ia += @('-ExecutionPolicy','Bypass') }
      $ia += @('-NoProfile','-File',$inst,'-Root',$Root,'-Status')
      $res = Invoke-TaskPilotProcess -FilePath $ps -Arguments $ia -WorkingDirectory $Root -TimeoutSeconds 30
      foreach ($ln in [regex]::Split([string]$res.StdOut, '\r?\n')) {
        $t = $ln.Trim(); if (-not $t) { continue }
        $eq = $t.IndexOf('=')
        if ($eq -gt 0) { $map[$t.Substring(0, $eq).Trim()] = $t.Substring($eq + 1).Trim() }
      }
    } catch { }
    Send-WebJson $Stream 200 @{ ok = $true; scheduler = $map }
    return
  }
  if ($path -eq "/api/schedule") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $reqObj = $null
    try { $reqObj = if ($body) { $body | ConvertFrom-Json } else { $null } } catch { Send-WebJson $Stream 400 @{ ok = $false; error = "invalid JSON body" }; return }
    $every = 20
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "everyMinutes") { try { $every = [int]$reqObj.everyMinutes } catch { $every = 0 } }
    if ($every -lt 15 -or $every -gt 1440) { Send-WebJson $Stream 400 @{ ok = $false; error = "everyMinutes must be between 15 and 1440" }; return }
    $wantScheduler = $true; $wantAwake = $true; $wantWeb = $true; $wantRunner = $false; $wantUpdates = $true
    $webUser = ""; $webPass = ""; $webPassHash = ""
    if ($null -ne $reqObj) {
      if ($reqObj.PSObject.Properties.Name -contains "scheduler") { $wantScheduler = [bool]$reqObj.scheduler }
      if ($reqObj.PSObject.Properties.Name -contains "keepAwake") { $wantAwake = [bool]$reqObj.keepAwake }
      if ($reqObj.PSObject.Properties.Name -contains "web") { $wantWeb = [bool]$reqObj.web }
      if ($reqObj.PSObject.Properties.Name -contains "runner") { $wantRunner = [bool]$reqObj.runner }
      if ($reqObj.PSObject.Properties.Name -contains "updates") { $wantUpdates = [bool]$reqObj.updates }
      if ($reqObj.PSObject.Properties.Name -contains "webUser") { $webUser = [string]$reqObj.webUser }
      if ($reqObj.PSObject.Properties.Name -contains "webPass") { $webPass = [string]$reqObj.webPass }
      if ($reqObj.PSObject.Properties.Name -contains "webPassHash") { $webPassHash = [string]$reqObj.webPassHash }
    }
    $authResult = $null
    if ($wantWeb) {
      try { $authResult = Set-WebRuntimeAuth $webUser $webPass $webPassHash } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message }; return }
    }
    if ($wantScheduler) {
      try {
        $inst = Join-Path $PSScriptRoot "Install-TaskPilotScheduler.ps1"
        $ps = Get-TaskPilotPowerShellCommand
        $ia = @()
        if ($onWindows) { $ia += @('-ExecutionPolicy','Bypass') }
        $ia += @('-NoProfile','-File',$inst,'-Root',$Root,'-EveryMinutes',[string]$every,'-NoWeb','-NoRunner')
        if (-not $wantUpdates) { $ia += '-NoSelfUpdate' }
        [void](Invoke-TaskPilotProcess -FilePath $ps -Arguments $ia -WorkingDirectory $Root -TimeoutSeconds 60)
      } catch { }
    }
    Send-WebJson $Stream 200 @{ ok = $true; everyMinutes = $every; scheduler = $wantScheduler; keepAwake = $wantAwake; web = $wantWeb; webAuth = $(if ($authResult) { [bool]$authResult.auth } else { $authEnabled }); runner = $wantRunner; updates = $wantUpdates; lines = @() }
    return
  }
  if ($path -eq "/api/agent-status") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $st = $null
    $stPath = Join-Path $Root "System/state/runner-state.json"
    if (Test-Path -LiteralPath $stPath -PathType Leaf) {
      try { $st = (Read-Utf8 $stPath | ConvertFrom-Json) } catch { $st = $null }
    }
    Send-WebJson $Stream 200 @{ ok = $true; state = $st; paused = (Test-Path -LiteralPath (Join-Path $Root 'System/state/runner-paused.txt') -PathType Leaf) }
    return
  }
  if ($path -eq "/api/agent-run") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $reqObj = $null
      if ($body) { try { $reqObj = $body | ConvertFrom-Json } catch { $reqObj = $null } }
      $tid = ""
      if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "taskId") { $tid = [string]$reqObj.taskId }
      [void](Start-TaskPilotRunnerBackground $Root $tid)
      Send-WebJson $Stream 200 @{ ok = $true; started = $true }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folder-zip") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      $zf = Get-TaskPilotFolderZipBytes $Root $fk $fp
      $sent = if ($true) { $zb = @($zf.Bytes); Send-WebResponse $Stream 200 "application/zip" ([byte[]]$zb) }
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folder-file") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      $ff = Resolve-TaskPilotFolderFile $Root $fk $fp
      Send-WebResponse $Stream 200 "application/octet-stream" ([System.IO.File]::ReadAllBytes($ff.FullName))
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/backup") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-WebJson $Stream 200 (New-TaskPilotBackup $Root) } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/restore") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $bo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $bn = if ($bo -and $bo.PSObject.Properties.Name -contains "name") { [string]$bo.name } else { "" }
      Send-WebJson $Stream 200 (Restore-TaskPilotBackup $Root $bn)
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/history") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-WebJson $Stream 200 (Get-TaskPilotHistory $Root) } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/history-file") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $ho = if ($body) { $body | ConvertFrom-Json } else { $null }
      $hk = if ($ho) { [string]$ho.kind } else { "" }
      $hr = if ($ho -and $ho.PSObject.Properties.Name -contains "path") { [string]$ho.path } else { "" }
      $hf = Resolve-TaskPilotHistoryFile $Root $hk $hr
      Send-WebResponse $Stream 200 "application/octet-stream" ([System.IO.File]::ReadAllBytes($hf.FullName))
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/folders") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $fo = if ($body) { $body | ConvertFrom-Json } else { $null }
      $fk = if ($fo) { [string]$fo.kind } else { "" }
      $fp = if ($fo -and $fo.PSObject.Properties.Name -contains "path") { [string]$fo.path } else { "" }
      Send-WebJson $Stream 200 (Get-TaskPilotFolderListing $Root $fk $fp)
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agents") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-WebJson $Stream 200 (Get-TaskPilotAgentAvailability $Root) } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-WebJson $Stream 200 (Get-TaskPilotModelsReport $Root) } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models/save") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $mo = $body | ConvertFrom-Json
      $mf = [string]$mo.file
      Save-TaskPilotModelSelections $Root $mf $mo.selections | Out-Null
      Send-WebJson $Stream 200 (Get-TaskPilotModelsReport $Root)
    } catch { Send-WebJson $Stream 400 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/models/refresh") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $started = @(Start-TaskPilotModelRefresh $Root)
      $msg = if ($started.Count -gt 0) { "Updating (no LLM): " + ($started -join ", ") + " - reload in ~1 min" } else { "Lists reloaded from TaskPilot System state." }
      Send-WebJson $Stream 200 @{ ok = $true; started = $started; message = $msg }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/go-usage") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try { Send-WebJson $Stream 200 (Get-TaskPilotGoUsage $Root) } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/update/status") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    Send-WebJson $Stream 200 @{ ok = $true; state = (Get-TaskPilotUpdateState $Root) }
    return
  }
  if ($path -eq "/api/update") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $dry = $false
    try { if ($body) { $obj = $body | ConvertFrom-Json; if ($null -ne $obj -and $obj.PSObject.Properties.Name -contains "dryRun") { $dry = [bool]$obj.dryRun } } } catch { $dry = $false }
    try {
      $ur = Invoke-TaskPilotSelfUpdate $Root $dry
      Send-WebJson $Stream 200 @{ ok = ($ur.ExitCode -eq 0 -and -not $ur.TimedOut); exitCode = $ur.ExitCode; timedOut = $ur.TimedOut; output = $ur.StdOut; error = $ur.StdErr; state = (Get-TaskPilotUpdateState $Root) }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agent-pause") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $paused = $false
    try { if ($body) { $po = $body | ConvertFrom-Json; if ($null -ne $po -and $po.PSObject.Properties.Name -contains "paused") { $paused = [bool]$po.paused } } } catch { $paused = $false }
    $pf = Join-Path $Root "System/state/runner-paused.txt"
    try {
      if ($paused) { [System.IO.File]::WriteAllText($pf, ("paused at " + (Get-Date).ToString("yyyy-MM-dd HH:mm")), (New-Object System.Text.UTF8Encoding($false))) }
      elseif (Test-Path -LiteralPath $pf) { Remove-Item -LiteralPath $pf -Force }
      Send-WebJson $Stream 200 @{ ok = $true; paused = $paused }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  if ($path -eq "/api/agent-cancel") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $tid = ""
    try { if ($body) { $co = $body | ConvertFrom-Json; if ($null -ne $co -and $co.PSObject.Properties.Name -contains "taskId") { $tid = [string]$co.taskId } } } catch { }
    if ($tid -notmatch '^T[0-9]+$') { Send-WebJson $Stream 400 @{ ok = $false; error = "taskId must be T<n>" }; return }
    try {
      $cf = Join-Path $Root ("System/state/cancel-" + $tid + ".txt")
      [System.IO.File]::WriteAllText($cf, (Get-Date).ToString("yyyy-MM-dd HH:mm"), (New-Object System.Text.UTF8Encoding($false)))
      Send-WebJson $Stream 200 @{ ok = $true; taskId = $tid }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  $as = [regex]::Match($path, '^/api/agent-sessions/([A-Za-z0-9_.-]+)$')
  if ($as.Success) {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $ss = Get-TaskPilotAgentSessions $Root $as.Groups[1].Value
      Send-WebJson $Stream 200 @{ ok = $true; agent = $ss.Agent; executable = $ss.Executable; sessions = @($ss.Sessions) }
    } catch { Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message } }
    return
  }
  $am = [regex]::Match($path, '^/api/agent-models/([A-Za-z0-9_.-]+)$')
  if ($am.Success) {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    try {
      $m = Get-TaskPilotAgentModels $Root $am.Groups[1].Value
      Send-WebJson $Stream 200 @{ ok = $true; agent = $m.Agent; executable = $m.Executable; models = @($m.Models); recommended = @($m.Recommended) }
    } catch {
      Send-WebJson $Stream 500 @{ ok = $false; error = $_.Exception.Message }
    }
    return
  }

  if ($path -eq "/api/block") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-WebJson $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $curHtml = Read-Utf8 $indexPath
    $block = Get-TaskBlock $curHtml
    if ($null -eq $block) { Send-WebJson $Stream 500 @{ ok = $false; error = "task JSON block not found" }; return }
    Send-WebJson $Stream 200 @{ ok = $true; block = $block; hash = (Get-Sha256Hex $curHtml); network = $true }
    return
  }
  if ($path -eq "/api/page") {
    if ($method -ne "GET") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-WebJson $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $curHtml = Read-Utf8 $indexPath
    Send-WebJson $Stream 200 @{ ok = $true; html = $curHtml; hash = (Get-Sha256Hex $curHtml); network = $true }
    return
  }
  if ($path -eq "/api/save") {
    if ($method -ne "POST") { Send-WebJson $Stream 405 @{ ok = $false; error = "method not allowed" }; return }
    $reqObj = $null
    try { $reqObj = $Req.Body | ConvertFrom-Json } catch { Send-WebJson $Stream 400 @{ ok = $false; error = "invalid JSON body" }; return }
    $html = ""
    $base = ""
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "html") { $html = [string]$reqObj.html }
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "base") { $base = [string]$reqObj.base }
    $baseHash = ""
    if ($null -ne $reqObj -and $reqObj.PSObject.Properties.Name -contains "baseHash") { $baseHash = [string]$reqObj.baseHash }
    if ([string]::IsNullOrWhiteSpace($html)) { Send-WebJson $Stream 400 @{ ok = $false; error = "html required" }; return }
    $newBlock = Get-TaskBlock $html
    if ($null -eq $newBlock) { Send-WebJson $Stream 400 @{ ok = $false; error = "html has no task JSON block" }; return }
    try { $newData = $newBlock | ConvertFrom-Json; Test-TaskPilotBoardIntegrity $newData | Out-Null } catch { Send-WebJson $Stream 400 @{ ok = $false; error = ("task JSON block invalid: " + $_.Exception.Message) }; return }
    if (-not (Test-Path -LiteralPath $indexPath)) { Send-WebJson $Stream 404 @{ ok = $false; error = "System/index.html not found" }; return }
    $writeLock = New-Object System.Threading.Mutex($false, "Local\TaskPilotBoardWrite")
    $writeLocked = $false
    try { $writeLocked = $writeLock.WaitOne(30000) } catch [System.Threading.AbandonedMutexException] { $writeLocked = $true }
    if (-not $writeLocked) { try { $writeLock.Dispose() } catch { }; Send-WebJson $Stream 503 @{ ok = $false; error = "board busy, retry" }; return }
    try {
      try { Assert-TaskPilotBoardWriterLease $Root } catch { Send-WebJson $Stream 423 @{ ok = $false; error = $_.Exception.Message }; return }
      $current = Read-Utf8 $indexPath
      $currentBlock = Get-TaskBlock $current
      $updated = $false
      $snapRel = ""
      $curHash = Get-Sha256Hex $current
      if ([string]::IsNullOrWhiteSpace($baseHash) -or $baseHash.Trim().ToLowerInvariant() -ne $curHash -or ($base -and $currentBlock -ne $base)) {
        Send-WebJson $Stream 409 @{ ok = $false; error = "conflict"; block = $currentBlock; hash = $curHash }
        return
      }
      try {
        $oldData = $currentBlock | ConvertFrom-Json
        $newIds = @{}
        foreach ($nt in @(Get-TaskPilotTasks $newData)) { $newIds[[string](Get-TaskPilotProp $nt 'id' '')] = $true }
        foreach ($ot in @(Get-TaskPilotTasks $oldData)) {
          $oid = [string](Get-TaskPilotProp $ot 'id' '')
          if (-not $oid -or $newIds.ContainsKey($oid)) { continue }
          [void](Save-TaskPilotTaskArchive $Root $ot '')
        }
      } catch { }
      if ($html -ne $current) {
        $snapDir = Join-Path $Root "System/Archive/index-snapshots"
        if (-not (Test-Path -LiteralPath $snapDir)) { [void](New-Item -ItemType Directory -Force -Path $snapDir) }
        $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
        $snapName = "index-" + $stamp + ".html"
        $n = 2
        while (Test-Path -LiteralPath (Join-Path $snapDir $snapName)) { $snapName = "index-" + $stamp + "-" + $n + ".html"; $n++ }
        Write-TaskPilotFileAtomic (Join-Path $snapDir $snapName) $current
        $snapRel = "System/Archive/index-snapshots/" + $snapName
        Write-TaskPilotBoardVerified $indexPath $html $current
        $updated = $true
      }
      $savedHtml = if ($updated) { $html } else { $current }
      Send-WebJson $Stream 200 @{ ok = $true; updated = $updated; block = $newBlock; hash = (Get-Sha256Hex $savedHtml); snapshot = $snapRel; network = $true }
      return
    } finally {
      try { $writeLock.ReleaseMutex() } catch { }
      try { $writeLock.Dispose() } catch { }
    }
  }
  Send-WebJson $Stream 404 @{ ok = $false; error = "not found" }
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Parse($BindAddress), $Port)
try { $listener.Start() } catch {
  [Console]::Error.WriteLine("TaskPilot-Web cannot listen on " + $BindAddress + ":" + $Port + " - " + $_.Exception.Message)
  exit 1
}
Add-WebLog ("TaskPilot-Web listening on http://" + $BindAddress + ":" + $Port + "/ (root " + $Root + ", Basic auth on)")
Write-Output ("TaskPilot-Web listening on http://" + $BindAddress + ":" + $Port + "/")
while ($true) {
  $client = $null
  try {
    $client = $listener.AcceptTcpClient()
    $client.ReceiveTimeout = 15000
    $client.SendTimeout = 15000
    $stream = $client.GetStream()
    $req = Read-WebRequest $stream
    if ($null -ne $req) { Handle-WebRequest $stream $req }
  } catch {
    Add-WebLog ("request error: " + $_.Exception.Message)
  } finally {
    if ($null -ne $client) { try { $client.Close() } catch { } }
  }
}
