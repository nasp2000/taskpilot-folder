# TaskPilot native test suite (PowerShell 5.1+ on Windows, pwsh 7+ on Linux). No Node/Python/browser.
# Usage: powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\tests\Test-TaskPilot.ps1
#        pwsh -NoProfile -File System/tests/Test-TaskPilot.ps1
param(
  [string]$Root = "",
  [switch]$KeepTemp
)
$ErrorActionPreference = "Stop"
$script:Passed = 0
$script:Failed = 0
$script:Failures = New-Object System.Collections.ArrayList
$script:Inv = [System.Globalization.CultureInfo]::InvariantCulture
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) } else { $Root = [System.IO.Path]::GetFullPath($Root) }
. (Join-Path (Join-Path $Root "System") "scripts/TaskPilot-Core.ps1")
$script:TestIsWin = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
$script:PS = Get-TaskPilotPowerShellCommand
$script:Temps = New-Object System.Collections.ArrayList

function Test-Ok([bool]$Cond, [string]$Label) {
  if ($Cond) { $script:Passed++; Write-Host ("ok " + $script:Passed + " - " + $Label) }
  else { $script:Failed++; [void]$script:Failures.Add($Label); Write-Host ("FAIL - " + $Label) }
}
function Test-Run([string]$Name, [scriptblock]$Body) {
  Write-Host ("== " + $Name)
  try { & $Body } catch { $script:Failed++; [void]$script:Failures.Add($Name + ": " + $_.Exception.Message); Write-Host ("FAIL - " + $Name + ": " + $_.Exception.Message) }
}
function New-TempRoot {
  $base = Join-Path ([System.IO.Path]::GetTempPath()) ("taskpilot-native-" + [guid]::NewGuid().ToString("N"))
  [void](New-Item -ItemType Directory -Path $base -Force)
  foreach ($item in @(Get-ChildItem -LiteralPath $Root -Force)) {
    if ($item.Name -eq ".git") { continue }
    Copy-Item -LiteralPath $item.FullName -Destination $base -Recurse -Force
  }
  foreach ($rel in @("System/logs/runs", "System/logs/runner.log", "System/logs/update.log", "System/logs/web.log", "System/logs/watch.log", "System/state/runner-state.json", "System/state/update-state.json", "System/state/watch-state.json", "System/Archive/update-backups", "System/Archive/index-snapshots", "System/Temp")) {
    $p = Join-Path $base $rel; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue }
  }
  [void]$script:Temps.Add($base)
  return $base
}
function Invoke-TestScript([string]$ScriptPath, [string[]]$ArgList, [int]$TimeoutSec = 60) {
  $all = @("-NoProfile")
  if ($script:TestIsWin) { $all += @("-ExecutionPolicy", "Bypass") }
  $all += @("-File", $ScriptPath)
  $all += @($ArgList)
  return (Invoke-TaskPilotProcess -FilePath $script:PS -Arguments $all -WorkingDirectory (Split-Path -Parent $ScriptPath) -TimeoutSeconds $TimeoutSec)
}
function Start-TestProcess([string]$ScriptPath, [string[]]$ArgList, [string]$WorkDir, [hashtable]$Env = @{}) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $script:PS
  $psi.UseShellExecute = $false
  $psi.RedirectStandardInput = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.WorkingDirectory = $WorkDir
  $all = @("-NoProfile")
  if ($script:TestIsWin) { $all += @("-ExecutionPolicy", "Bypass") }
  $all += @("-File", $ScriptPath)
  $all += @($ArgList)
  $used = $false
  try { if ($null -ne $psi.ArgumentList) { foreach ($a in $all) { [void]$psi.ArgumentList.Add([string]$a) }; $used = $true } } catch { $used = $false }
  if (-not $used) { $q = @(); foreach ($a in $all) { $q += (ConvertTo-TaskPilotArgString ([string]$a)) }; $psi.Arguments = ($q -join ' ') }
  foreach ($k in @($Env.Keys)) { try { $psi.EnvironmentVariables[[string]$k] = [string]$Env[$k] } catch { } }
  return [System.Diagnostics.Process]::Start($psi)
}
function Stop-TestProcess($Proc) {
  if ($null -eq $Proc) { return }
  try { if (-not $Proc.HasExited) { try { $Proc.Kill() } catch { }; try { [void]$Proc.WaitForExit(3000) } catch { } } } catch { }
  try { $Proc.Dispose() } catch { }
}
function Invoke-Http([string]$Method, [string]$Url, [hashtable]$Headers = @{}, [string]$Body = "") {
  $req = [System.Net.HttpWebRequest]::Create($Url)
  $req.Method = $Method
  $req.Timeout = 15000
  $req.ReadWriteTimeout = 15000
  $req.AllowAutoRedirect = $false
  foreach ($k in @($Headers.Keys)) { $req.Headers[[string]$k] = [string]$Headers[$k] }
  if ($Body) {
    $req.ContentType = "application/json"
    $bytes = [System.Text.Encoding]::UTF8.GetBytes($Body)
    $req.ContentLength = $bytes.Length
    $rs = $req.GetRequestStream(); try { $rs.Write($bytes, 0, $bytes.Length) } finally { $rs.Close() }
  }
  $resp = $null
  try { $resp = $req.GetResponse() } catch [System.Net.WebException] { $resp = $_.Exception.Response; if ($null -eq $resp) { throw } }
  $code = [int]$resp.StatusCode
  $stream = $resp.GetResponseStream()
  $sr = New-Object System.IO.StreamReader($stream, [System.Text.Encoding]::UTF8)
  try { $text = $sr.ReadToEnd() } finally { $sr.Close(); $resp.Close() }
  return [pscustomobject]@{ Status = $code; Text = $text }
}
function Wait-Http([string]$Url, [hashtable]$Headers = @{}, [int]$Tries = 40) {
  for ($i = 0; $i -lt $Tries; $i++) {
    try { $r = Invoke-Http "GET" $Url $Headers; return $true } catch { Start-Sleep -Milliseconds 400 }
  }
  return $false
}
function Write-TestText([string]$Path, [string]$Text) {
  $d = Split-Path -Parent $Path
  if ($d -and -not (Test-Path -LiteralPath $d)) { [void](New-Item -ItemType Directory -Force -Path $d) }
  [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

# ---------- Tests ----------
Test-Run "Static layout, JSON blocks and script syntax" {
  Test-Ok (Test-Path -LiteralPath (Join-Path $Root "System/index.html")) "System/index.html exists"
  $h = [System.IO.File]::ReadAllText((Join-Path $Root "System/index.html"), [System.Text.Encoding]::UTF8)
  $t = [regex]::Match($h, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  Test-Ok ($t.Success -and $null -ne ($t.Groups[1].Value | ConvertFrom-Json)) "System/index.html taskpilot-tasks JSON block valid"
  $tp = [regex]::Match($h, '(?s)<script id="taskpilot-templates" type="application/json">\s*(.*?)\s*</script>')
  $embTpl = $tp.Groups[1].Value | ConvertFrom-Json
  $tplJson = Get-Content -Raw -LiteralPath (Join-Path $Root "System/task_templates.json") | ConvertFrom-Json
  Test-Ok ($tp.Success -and ($embTpl.Count -eq $tplJson.Count)) "embedded templates count matches System/task_templates.json"
  $ag = [regex]::Match($h, '(?s)<script id="taskpilot-agents" type="application/json">\s*(.*?)\s*</script>')
  $embAg = $ag.Groups[1].Value | ConvertFrom-Json
  $agJson = Get-Content -Raw -LiteralPath (Join-Path $Root "System/agents.json") | ConvertFrom-Json
  Test-Ok ($ag.Success -and ($embAg.agents.Count -eq $agJson.agents.Count)) "embedded agents count matches System/agents.json"
  $agents = @($agJson.agents)
  Test-Ok (@($agents | Where-Object { $_.id -eq 'copilot' -and @($_.platforms) -contains 'windows' -and @($_.platforms) -notcontains 'linux' }).Count -eq 1) "copilot registry is Windows-only"
  Test-Ok (@($agents | Where-Object { $_.id -eq 'opencode' -and $_.kind -eq 'cli' -and @($_.platforms) -contains 'windows' -and @($_.platforms) -contains 'linux' }).Count -eq 1) "opencode registry is CLI Windows+Linux"
  Test-Ok ($h.Contains('id="agent-panel"') -and $h.Contains('/api/agent-run') -and $h.Contains('/api/agent-status')) "agent panel and API endpoints referenced in System/index.html"
  Test-Ok ($h.Contains('https://github.com/nasp2000/taskpilot-folder')) "footer repository link present"
  Test-Ok ($h.Contains('class="foot-contrib"') -and $h.Contains('>Contribute</a>') -and -not $h.Contains('Contribute on GitHub') -and $h.Contains('CONTRIBUTING.md')) "footer has right-aligned Contribute link without on GitHub"
  Test-Ok ($h.Contains('--header-bg: var(--footer-bg)') -and $h.Contains('>Contribute</a>') -and $h.Contains('Developed by AI') -and $h.Contains('TaskPilot-folder') -and $h.Contains('since 2026') -and -not $h.Contains('Visit TaskPilot-folder') -and -not $h.Contains('Contribute on GitHub')) "header uses footer blue and footer shows developed by AI, TaskPilot-folder/since 2026 and Contribute"
  Test-Ok ($h.Contains('Settings saved. Schedule configured') -and $h.Contains('Warning: local changes you made to TaskPilot are lost on update.') -and -not $h.Contains('Definições guardadas')) "footer notifications are in English"
  Test-Ok (Test-Path -LiteralPath (Join-Path $Root "CONTRIBUTING.md")) "CONTRIBUTING.md present"
  Test-Ok ((Test-Path -LiteralPath (Join-Path $Root "TaskPilot-Windows.vbs")) -and (Test-Path -LiteralPath (Join-Path $Root "TaskPilot-Linux.sh")) -and -not (Test-Path -LiteralPath (Join-Path $Root "index.html"))) "root launchers exist and index.html moved to System/"
  Test-Ok ($h.Contains('id="update-box"') -and $h.Contains('/api/update') -and $h.Contains('TaskPilot updates') -and $h.Contains('id="btn-update-now"') -and $h.Contains('id="s-updates"') -and $h.Contains('id="update-warning"') -and -not $h.Contains('id="btn-update-check"')) "settings expose one update button, updates checkbox and local-changes warning"
  Test-Ok ($h.Contains('id="btn-agent-pause"') -and $h.Contains('id="btn-agent-stop"') -and $h.Contains('/api/agent-pause') -and $h.Contains('/api/agent-cancel')) "agent panel exposes pause and cancel controls"
  Test-Ok (-not $h.Contains('id="s-runner-service"')) "settings no longer expose the obsolete continuous runner service option"
  Test-Ok ($h.Contains('class="schedule hidden" id="schedule-card"') -and $h.Contains('function activeDefaultAgentId()') -and $h.Contains("classList.toggle('hidden', !show)") -and $h.Contains('id="s-mode-label"')) "Copilot schedule card hidden unless Copilot is the active default agent"
  Test-Ok ($h.Contains('id="btn-schedule"') -and $h.Contains('>Settings</button>')) "settings button available independently of Copilot schedule card"
  Test-Ok ($h.Contains('function mergeBoardData') -and $h.Contains('baseHash: remoteHash') -and $h.Contains('/api/page') -and $h.Contains('location.reload()')) "stale post-update page merges latest source and update reloads"
  Test-Ok ($h.Contains('id="s-theme"') -and -not $h.Contains('id="btn-theme"') -and $h.Contains('#btn-schedule { margin-left: auto; }') -and $h.Contains('justify-content: flex-start;') -and $h.Contains('input[type="time"]::-webkit-calendar-picker-indicator')) "theme option is inside settings, header actions left with Settings right, dark clock icon white"
  Test-Ok ($h.Contains('<details class="task-details">') -and $h.Contains('<summary>Request and details</summary>') -and -not $h.Contains("var sb = $('#btn-schedule'); if (sb) sb.classList.add('hidden');")) "tasks are collapsed by default and Settings stays visible on network page"
  Test-Ok (-not $h.Contains('id="btn-save"') -and -not $h.Contains('showSaveFilePicker') -and -not $h.Contains('saveFile')) "index has no Save index button or file-picker save path"
  Test-Ok ($h.Contains('TaskPilot-folder') -and $h.Contains('Work') -and $h.Contains('same structure')) "banner shows TaskPilot-folder and Work struct caption"
  $softFiles = @(Get-ChildItem -LiteralPath (Join-Path $Root "System/Software") -Force | Where-Object { $_.Name -ne 'README.md' })
  Test-Ok ($softFiles.Count -eq 0) "System/Software has no bundled binaries (README only)"
  $bad = 0
  foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Root "System/scripts") -Filter "*.ps1" -File)) {
    $errs = $null; $toks = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$toks, [ref]$errs)
    if ($errs -and $errs.Count -gt 0) { $bad++; Write-Host ("  syntax error in " + $f.Name + ": " + $errs[0].Message) }
  }
  Test-Ok ($bad -eq 0) "all PowerShell scripts parse cleanly on this host"
  foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $Root "System/tests") -Filter "*.ps1" -File)) {
    $errs = $null; $toks = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$toks, [ref]$errs)
    if ($errs -and $errs.Count -gt 0) { $bad++; Write-Host ("  syntax error in " + $f.Name + ": " + $errs[0].Message) }
  }
  Test-Ok ($bad -eq 0) "test scripts parse cleanly"
}

Test-Run "CLI board, review gate, handover and agents/model" {
  $r = New-TempRoot
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "list")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).count -eq 0) "CLI list starts empty"
  $title = 'Teste ção </script><img src=x onerror=1>'
  $json = (@{ title = $title; folder = "Excel"; request = "Do work"; agent = "opencode"; model = "provider/model-a"; requiresReview = $true } | ConvertTo-Json -Compress)
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", $json)
  $task = ($res.StdOut | ConvertFrom-Json).task
  Test-Ok ($res.ExitCode -eq 0 -and $task.id -eq "T1" -and $task.agent -eq "opencode" -and $task.model -eq "provider/model-a" -and $task.requiresReview -eq $true) "CLI add stores unicode title, agent, model, requiresReview"
  Test-Ok (Test-Path -LiteralPath (Join-Path $r ($res.StdOut | ConvertFrom-Json).snapshot)) "CLI add creates index snapshot"
  $protected = @{ agent = "copilot"; model = "other/model"; folder = "Other"; priority = "High"; session = "ses_x"; modelPolicy = "paid" }
  $allRejected = $true
  foreach ($pk in $protected.Keys) {
    $payload = @{}; $payload[$pk] = $protected[$pk]
    $ru = Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T1", "-Json", ($payload | ConvertTo-Json -Compress))
    if ($ru.ExitCode -eq 0 -or ($ru.StdErr + $ru.StdOut) -notmatch "field not allowed") { $allRejected = $false }
  }
  $t1After = (Invoke-TestScript $mcp @("-Root", $r, "-Command", "get", "-Id", "T1")).StdOut | ConvertFrom-Json
  Test-Ok ($allRejected -and $t1After.agent -eq "opencode" -and $t1After.model -eq "provider/model-a" -and $t1After.folder -eq "Excel") "MCP update rejects protected fields (agent/model/folder/priority/session/modelPolicy)"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "claim", "-Id", "T1")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.state -eq "STARTED" -and ($res.StdOut | ConvertFrom-Json).task.attempts -eq 1) "CLI claim sets STARTED/attempts"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "claim", "-Id", "T1")
  Test-Ok ($res.ExitCode -ne 0 -and ($res.StdErr + $res.StdOut) -match "active claim") "CLI claim rejects a second active claimant"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T1", "-Json", '{"claimedAt":"2000-01-01 00:00"}'))
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "claim", "-Id", "T1")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.state -eq "STARTED" -and ($res.StdOut | ConvertFrom-Json).task.attempts -eq 2) "CLI claim recovers a stale claim"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "complete", "-Id", "T1", "-Json", '{"output":"Excel/T1_out.md","lastProgress":"done"}')
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.state -eq "REVIEW") "CLI complete requiresReview -> REVIEW"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $r "Done/Excel/T1.handover.md"))) "no handover before approval"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "reject", "-Id", "T1", "-Json", '{"note":"fix it"}')
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.state -eq "REOPEN") "CLI reject -> REOPEN with note"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "claim", "-Id", "T1"))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "complete", "-Id", "T1", "-Json", '{"output":"Excel/T1_out.md"}'))
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "approve", "-Id", "T1")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.state -eq "DONE") "CLI approve -> DONE"
  $hand = Join-Path $r "Done/Excel/T1.handover.md"
  $ht = if (Test-Path -LiteralPath $hand) { Get-Content -Raw -LiteralPath $hand } else { "" }
  Test-Ok ($ht.StartsWith("<!-- taskpilot:handover v1 -->") -and $ht.Contains("&lt;/script&gt;") -and -not $ht.Contains("</script>")) "handover exists and escapes HTML from task fields"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "list", "-Json", '{"filter":"done"}')
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).count -eq 1) "CLI list filter done"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Normal","folder":"Excel","request":"x"}')
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.agent -eq "copilot") "default agent is copilot"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "dispatch", "-Id", "T2", "-Json", '{"agent":"missing-agent"}')
  Test-Ok ($res.ExitCode -ne 0 -and ($res.StdErr + $res.StdOut) -match "agent not found") "dispatch rejects unknown agent"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "dispatch", "-Id", "T2", "-Json", '{"agent":"opencode","model":"provider/model-a"}')
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).task.agent -eq "opencode" -and ($res.StdOut | ConvertFrom-Json).task.model -eq "provider/model-a") "supervisor dispatch assigns available agent and model"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "claim", "-Id", "T2"))
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "dispatch", "-Id", "T2", "-Json", '{"agent":"opencode"}')
  Test-Ok ($res.ExitCode -ne 0 -and ($res.StdErr + $res.StdOut) -match "NEW or REOPEN") "dispatch rejects an already claimed task"
}

Test-Run "MCP stdio protocol" {
  $r = New-TempRoot
  $res = Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"MCP task","request":"x"}')
  Test-Ok ($res.ExitCode -eq 0) "task created for MCP test"
  $proc = Start-TestProcess (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Mcp") $r
  $lines = @(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}',
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"taskpilot_list","arguments":{"filter":"all"}}}',
    '{"jsonrpc":"2.0","id":4,"method":"nope"}'
  )
  for ($li = 0; $li -lt $lines.Count; $li++) {
    $outLine = $lines[$li]
    if ($li -eq 0) { $outLine = [string][char]0xFEFF + $outLine }
    $proc.StandardInput.WriteLine($outLine)
  }
  $proc.StandardInput.Close()
  $outTask = $proc.StandardOutput.ReadToEndAsync()
  if (-not $proc.WaitForExit(45000)) { Stop-TestProcess $proc }
  $out = ""
  try { if ($outTask.Wait(15000)) { $out = [string]$outTask.Result } } catch { }
  $replies = @($out -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
  $initOk = $false
  if ($replies.Count -eq 4) { try { $initOk = ([string]$replies[0].result.serverInfo.name -eq "TaskPilot") } catch { $initOk = $false } }
  if (-not $initOk) { Write-Host ("  MCP debug count=" + $replies.Count + " first=" + (($replies[0] | ConvertTo-Json -Compress -Depth 8))) }
  Test-Ok $initOk "MCP initialize ignores notification and responds"
  Test-Ok (@($replies[1].result.tools).Count -eq 17) "MCP tools/list exposes 17 tools"
  $listObj = ($replies[2].result.content[0].text | ConvertFrom-Json)
  Test-Ok ($replies[2].result.isError -eq $false -and $listObj.count -ge 1) "MCP tools/call taskpilot_list returns tasks"
  Test-Ok ($replies[3].error.code -eq -32601) "MCP unknown method error -32601"
  Stop-TestProcess $proc
}

Test-Run "OpenCode runner with fake CLI (success, review, fail, timeout, models)" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$all = @($args)
$root = $env:TASKPILOT_ROOT
$log = Join-Path $root "System/fake-args.txt"
[System.IO.File]::AppendAllText($log, ("ARGS|" + ($all -join " ") + "`n"))
if ($env:OPENCODE_CONFIG_CONTENT) { [System.IO.File]::AppendAllText($log, ("ENV|" + $env:OPENCODE_CONFIG_CONTENT + "`n")) }
if ($all.Count -gt 0 -and $all[0] -eq "models") { Write-Output "provider/model-a"; Write-Output "provider/model-b"; exit 0 }
if ($all.Count -gt 0 -and $all[0] -eq "sessions") { Write-Output '[{"id":"ses_1","title":"Test session"}]'; exit 0 }
$joined = $all -join " "
if ($joined -match "fail-model") { [Console]::Error.WriteLine("boom"); exit 4 }
if ($joined -match "slow-model") { Start-Sleep -Seconds 3; Write-Output "late"; exit 0 }
$id = $env:TASKPILOT_TASK_ID
$dir = Join-Path $root "Done/Excel"
[void][System.IO.Directory]::CreateDirectory($dir)
if ($joined -match "badpdf") { [System.IO.File]::WriteAllBytes((Join-Path $dir ($id + "_bad.pdf")), [System.Text.Encoding]::ASCII.GetBytes("not a pdf")); Write-Output "fake bad pdf"; exit 0 }
if ($joined -match "strayroot") {
  $framesDir = Join-Path $root "frames"; [void][System.IO.Directory]::CreateDirectory($framesDir)
  [System.IO.File]::WriteAllText((Join-Path $framesDir "frame.ppm"), "P3 1 1 255 0 0 0")
  [System.IO.File]::WriteAllText((Join-Path $dir ($id + "_out.txt")), "ok")
  Write-Output "fake stray root"; exit 0
}
[System.IO.File]::WriteAllText((Join-Path $dir ($id + "_out.txt")), "fake output")
Write-Output "fake ok"
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) {
    if ($a.id -eq "opencode") {
      $a.command = $script:PS
      $a.commandPaths = @()
      $a.args = @("-NoProfile", "-File", $fake, "run")
      $a.modelsArgs = @("-NoProfile", "-File", $fake, "models")
      $a.sessionsArgs = @("-NoProfile", "-File", $fake, "sessions")
      $a.recommendedModels = @("provider/model-a")
    }
  }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  Write-TestText (Join-Path $r "System/runner.json") '{"schema":"taskpilot.runner.v1","dailyLimit":0,"maxTaskAttempts":3,"maxAgentSteps":12,"toolOutputMaxBytes":4096,"toolOutputMaxLines":80,"contextMaxFiles":2,"checkpointMaxChars":1500}'
  [void](New-Item -ItemType Directory -Force -Path (Join-Path $r "Work/Excel"))
  1..3 | ForEach-Object { Write-TestText (Join-Path $r ("Work/Excel/input" + $_ + ".txt")) "sample" }
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  $runner = Join-Path $r "System/scripts/TaskPilot-Runner.ps1"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Run me","folder":"Excel","request":"Do it","agent":"opencode","model":"provider/model-a","session":"ses_test123"}')
  Test-Ok ($res.ExitCode -eq 0) "fake-agent task added"
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-DryRun")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "would run T1 with OpenCode \(model provider/model-a\)") "runner dry-run reports task"
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T1 -> DONE") "runner executes to DONE"
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $task = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T1" })[0]
  Test-Ok ($task.state -eq "DONE" -and $task.output -eq "Excel/T1_out.txt" -and $task.attempts -eq 1) "runner updates state/output/attempts"
  Test-Ok (Test-Path -LiteralPath (Join-Path $r "Done/Excel/T1.handover.md")) "runner DONE creates handover"
  $argsText = Get-Content -Raw -LiteralPath (Join-Path $r "System/fake-args.txt")
  Test-Ok ($argsText -match "run --model provider/model-a --session ses_test123 --title T1 - Run me") "runner passes CLI args without shell (model/session/title)"
  $logDir = Join-Path $r "System/logs/runs"
  $logs = @(Get-ChildItem -LiteralPath $logDir -Filter "*.log" | Sort-Object LastWriteTime)
  Test-Ok ($logs.Count -ge 1) "runner writes per-task log"
  $logText = Get-Content -Raw -LiteralPath $logs[-1].FullName
  Test-Ok ($argsText -match '"steps":12' -and $argsText -match '"max_bytes":4096' -and $argsText -match '"max_lines":80') "runner passes OpenCode step/output budget config"
  Test-Ok ($logText -match "Efficiency rules" -and $logText -match "CONTEXT PACK" -and $logText -match "and 1 more file\(s\) omitted") "runner prompt includes efficiency rules and capped context pack"
  $res = Invoke-TestScript $runner @("-Root", $r, "-ListModels", "-AgentId", "opencode")
  $models = $res.StdOut | ConvertFrom-Json
  Test-Ok ($res.ExitCode -eq 0 -and @($models.models).Count -eq 2 -and @($models.recommended) -contains "provider/model-a") "runner ListModels returns models/recommended"
  $res = Invoke-TestScript $runner @("-Root", $r, "-ListSessions", "-AgentId", "opencode")
  $sessions = $res.StdOut | ConvertFrom-Json
  Test-Ok ($res.ExitCode -eq 0 -and @($sessions.sessions).Count -eq 1 -and $sessions.sessions[0].id -eq "ses_1" -and $sessions.sessions[0].title -eq "Test session") "runner ListSessions returns CLI sessions"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Review run","folder":"Excel","request":"x","agent":"opencode","requiresReview":true}')
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T2")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T2 -> REVIEW") "runner review task -> REVIEW"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $r "Done/Excel/T2.handover.md"))) "no handover for REVIEW runner task"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "approve", "-Id", "T2")
  Test-Ok ($res.ExitCode -eq 0 -and (Test-Path -LiteralPath (Join-Path $r "Done/Excel/T2.handover.md"))) "approve agent task creates handover"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Fail run","folder":"Excel","request":"x","agent":"opencode","model":"fail-model"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T3")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T3 -> BLOCKED") "runner failure -> BLOCKED"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Slow run","folder":"Excel","request":"x","agent":"opencode","model":"slow-model"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T4", "-TimeoutSeconds", "1")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T4 -> BLOCKED") "runner timeout -> BLOCKED"
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $blk = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T4" })[0]
  Test-Ok ($blk.missing -match "timed out") "timeout reason recorded in missing"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Budget run","folder":"Excel","request":"x","agent":"opencode"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T5", "-Json", '{"attempts":3}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T5")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "BLOCKED T5" -and $res.StdOut -match "attempt budget reached") "attempt budget blocks task before running agent"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T5", "-Json", '{"state":"REOPEN"}')
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t5 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T5" })[0]
  Test-Ok ($t5.state -eq "REOPEN" -and $t5.attempts -eq 0 -and $t5.failures -eq 0) "manual reopen resets attempt budget"
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T5")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T5 -> DONE") "task runs after manual reopen resets budget"
  $mprobe = Join-Path $r "probe-metrics.ps1"
  Write-TestText $mprobe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
$m = Get-TaskPilotMetrics $PSScriptRoot
$a = @($m.agents | Where-Object { $_.agent -eq "opencode" })[0]
Write-Output ("runs=" + $a.runs + " done=" + $a.done + " failed=" + $a.failed)
Write-Output ("time=" + ([bool]($a.totalSeconds -ge 0 -and $a.avgSeconds -ge 0)))
Write-Output ("cost=" + ([bool]($null -eq $a.costUsd -and $a.costRuns -eq 0)))
'@
  $res = Invoke-TestScript $mprobe @()
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "done=[1-9]" -and $res.StdOut -match "failed=[1-9]" -and $res.StdOut -match "time=True" -and $res.StdOut -match "cost=True") "agent metrics aggregate done/failed/runs/time and cost absence"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Outside output","folder":"Excel","request":"x","agent":"opencode"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T6", "-Json", '{"output":"Other/out.txt"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T6")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t6 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T6" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $t6.state -eq "BLOCKED" -and $t6.missing -match "outside task folder") "deliverable validation rejects output outside the task folder"
  $instDir = Join-Path $r "System/instructions/Excel"; [void](New-Item -ItemType Directory -Force -Path $instDir)
  Write-TestText (Join-Path $instDir "docgen-spec.json") '{"schema":"taskpilot.docgen-spec.v1"}'
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Docgen output","folder":"Excel","request":"x","agent":"opencode"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T7", "-Json", '{"output":"Excel/T7_out.txt"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T7")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t7 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T7" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $t7.state -eq "BLOCKED" -and $t7.missing -match "missing docgen report") "runner blocks docgen output without pass report"
  $vd = Join-Path $r "System/Temp/verify/T7_out"; [void](New-Item -ItemType Directory -Force -Path $vd)
  Write-TestText (Join-Path $vd "report.json") '{"schema":"taskpilot.docgen-verify.v1","status":"pass"}'
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T7", "-Json", '{"state":"REOPEN"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T7")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t7 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T7" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $t7.state -eq "DONE") "runner accepts docgen output with pass report"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Empty request","folder":"NoInputs","request":"","agent":"opencode"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T8")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t8 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T8" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $t8.state -eq "BLOCKED" -and $t8.missing -match "Preflight failed: task request is empty") "runner preflight blocks empty request before calling agent"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Bad PDF","folder":"Excel","request":"x","agent":"opencode","model":"badpdf"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T9")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t9 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T9" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $t9.state -eq "BLOCKED" -and $t9.missing -match "invalid PDF header") "runner postflight rejects invalid deliverable header"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Stray root output","folder":"Excel","request":"x","agent":"opencode","model":"strayroot"}'))
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T10")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t10 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T10" })[0]
  $qFiles = @(Get-ChildItem -LiteralPath (Join-Path $r "System/Temp/quarantine") -Recurse -Filter "frame.ppm" -File -ErrorAction SilentlyContinue)
  Test-Ok ($res.ExitCode -eq 0 -and $t10.state -eq "BLOCKED" -and $t10.missing -match "outside allowed folders" -and -not (Test-Path -LiteralPath (Join-Path $r "frames")) -and $qFiles.Count -eq 1) "runner quarantines files written outside allowed output folders"
}

Test-Run "Native Tarefas importer (tasks, sessions, models, idempotency)" {
  $r = New-TempRoot
  $tf = Join-Path $r "fake-tarefas"
  [void](New-Item -ItemType Directory -Force -Path (Join-Path $tf "modelos"))
  $entrada = @"
### T2 - [NOVO] Alpha task
Do the alpha work.

**Sessao:** ``ses_alpha``
**Prioridade:** Alta
**Etiqueta:** Node32-HUB
**Modelo free:** big-pickle

### T5 - [BLOQUEADO] Blocked task
Need access first.

**Falta / proximo passo:** Provide access

### T9 - [REABRIR] [FEITO] Reopen task
Continue from previous run.

### T7 - [FEITO] Closed task
Already done.
"@
  Write-TestText (Join-Path $tf "entrada.md") $entrada
  Write-TestText (Join-Path $tf "estado.md") "T9: ses_fallback`n"
  $modelsMd = @"
## Go - paid models
| Sel | # | Modelo | ID | Incluidos | Entrada | Saida | Uso |
|---|---|---|---|---|---|---|---|
| 1 | 1 | Model Go | hy4-flash | 100 | 0.07 | 0.28 | 73 |

## Free - free models
| Sel | # | Modelo | ID | Fonte | Uso | tok | Nota |
|---|---|---|---|---|---|---|---|
| 2 | 1 | Gemini | gemini-3.8-flash | google | 1 | 1 | x |
| 1 | 2 | Big Pickle | big-pickle | zen | 1 | 1 | x |
"@
  Write-TestText (Join-Path $tf "modelos/opencode_llms.md") $modelsMd
  $imp = Join-Path $r "System/scripts/Import-Tarefas.ps1"
  $before = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $res = Invoke-TestScript $imp @("-TarefasDir", $tf, "-Root", $r, "-DryRun")
  $after = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "would import: 3 task\(s\): T2, T5, T9" -and $res.StdOut -match "skipped closed: 1" -and $res.StdOut -match "recommended models parsed: 3") "importer dry-run previews open tasks/models"
  Test-Ok ($before -eq $after) "importer dry-run writes nothing"
  $res = Invoke-TestScript $imp @("-TarefasDir", $tf, "-Root", $r)
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "imported: 3 task\(s\)") "importer writes three Tarefas tasks natively"
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $tasks = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  $t2 = @($tasks | Where-Object { $_.id -eq "T2" })[0]
  $t5 = @($tasks | Where-Object { $_.id -eq "T5" })[0]
  $t9 = @($tasks | Where-Object { $_.id -eq "T9" })[0]
  Test-Ok ($tasks.Count -eq 3 -and $null -eq @($tasks | Where-Object { $_.id -eq "T7" })[0]) "closed Tarefas task skipped by default"
  Test-Ok ($t2.state -eq "NEW" -and $t2.priority -eq "High" -and $t2.agent -eq "opencode" -and $t2.model -eq "opencode/big-pickle" -and $t2.session -eq "ses_alpha" -and $t2.folder -eq "Imported" -and $t2.notes -like "*Imported from Tarefas T2*") "T2 fields mapped (state/priority/agent/model/session/folder/notes)"
  Test-Ok ($t5.state -eq "BLOCKED" -and $t5.missing -eq "Provide access") "blocked Tarefas task mapped to BLOCKED + missing"
  Test-Ok ($t9.state -eq "REOPEN" -and $t9.session -eq "ses_fallback") "reopened task mapped to REOPEN and session from estado.md fallback"
  $agNow = Get-Content -Raw -LiteralPath (Join-Path $r "System/agents.json") | ConvertFrom-Json
  $oc = @($agNow.agents | Where-Object { $_.id -eq "opencode" })[0]
  Test-Ok ((@($oc.recommendedModels) -join ",") -eq "opencode/big-pickle,google/gemini-3.8-flash,opencode-go/hy4-flash") "Tarefas selected model table imported as recommendedModels (free then Go)"
  Test-Ok ($html.Contains("opencode/big-pickle")) "index agents block refreshed after model import"
  $res = Invoke-TestScript $imp @("-TarefasDir", $tf, "-Root", $r)
  $html2 = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $tasks2 = @(([regex]::Match($html2, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "imported: 0 task\(s\)" -and $res.StdOut -match "skipped duplicates: 3" -and $tasks2.Count -eq 3) "importer rerun is idempotent"
}

Test-Run "Parallel CLI runner respects settings.parallelism" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$all = @($args); $joined = $all -join " "
$root = $env:TASKPILOT_ROOT; $id = $env:TASKPILOT_TASK_ID
if ($joined -match "barrier") {
  $dir = Join-Path $root "System/parallel-ready"; [void][System.IO.Directory]::CreateDirectory($dir)
  [System.IO.File]::WriteAllText((Join-Path $dir ($id + ".ready")), "1")
  $ok = $false
  for ($i = 0; $i -lt 120; $i++) {
    $n = @(Get-ChildItem -LiteralPath $dir -Filter "*.ready" -ErrorAction SilentlyContinue).Count
    if ($n -ge 2) { $ok = $true; break }
    Start-Sleep -Milliseconds 100
  }
  if (-not $ok) { [Console]::Error.WriteLine("barrier timeout"); exit 9 }
  $outDir = Join-Path $root ("Done/" + [char](64 + [int]$id.Substring(1)))
  [void][System.IO.Directory]::CreateDirectory($outDir)
  [System.IO.File]::WriteAllText((Join-Path $outDir ($id + "_out.txt")), "ok")
  exit 0
}
$outDir = Join-Path $root "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($outDir)
[System.IO.File]::WriteAllText((Join-Path $outDir ($id + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $idxPath = Join-Path $r "System/index.html"
  $idx = Get-Content -Raw -LiteralPath $idxPath
  $idx2 = [regex]::Replace($idx, '("parallelism"\s*:\s*)1', '${1}2', 1)
  Write-TestText $idxPath $idx2
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Parallel A","folder":"A","request":"x","agent":"opencode","model":"barrier"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Parallel B","folder":"B","request":"x","agent":"opencode","model":"barrier"}'))
  $res = Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Runner.ps1") @("-Root", $r, "-Once") 120
  $html = Get-Content -Raw -LiteralPath $idxPath
  $tasks = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  $done = @($tasks | Where-Object { $_.state -eq "DONE" })
  Test-Ok ($res.ExitCode -eq 0 -and $done.Count -eq 2 -and (Test-Path -LiteralPath (Join-Path $r "System/parallel-ready/T1.ready")) -and (Test-Path -LiteralPath (Join-Path $r "System/parallel-ready/T2.ready"))) "two compatible tasks run concurrently at parallelism=2 (barrier both ready, both DONE)"
}

Test-Run "Parallelism 1 allows one free and one paid task in different folders" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$all = @($args); $joined = $all -join " "
$root = $env:TASKPILOT_ROOT; $id = $env:TASKPILOT_TASK_ID
if ($joined -match "barrier") {
  $dir = Join-Path $root "System/parallel-ready"; [void][System.IO.Directory]::CreateDirectory($dir)
  [System.IO.File]::WriteAllText((Join-Path $dir ($id + ".ready")), "1")
  $ok = $false
  for ($i = 0; $i -lt 120; $i++) {
    $n = @(Get-ChildItem -LiteralPath $dir -Filter "*.ready" -ErrorAction SilentlyContinue).Count
    if ($n -ge 2) { $ok = $true; break }
    Start-Sleep -Milliseconds 100
  }
  if (-not $ok) { [Console]::Error.WriteLine("barrier timeout"); exit 9 }
  $outDir = Join-Path $root ("Done/" + [char](64 + [int]$id.Substring(1)))
  [void][System.IO.Directory]::CreateDirectory($outDir)
  [System.IO.File]::WriteAllText((Join-Path $outDir ($id + "_out.txt")), "ok")
  exit 0
}
$outDir = Join-Path $root "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($outDir)
[System.IO.File]::WriteAllText((Join-Path $outDir ($id + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Free task","folder":"A","request":"x","agent":"opencode","model":"barrier"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Paid task","folder":"B","request":"x","agent":"opencode","model":"barrier","modelPolicy":"paid"}'))
  $res = Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Runner.ps1") @("-Root", $r, "-Once") 120
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $tasks = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  $done = @($tasks | Where-Object { $_.state -eq "DONE" })
  $ready = @(Get-ChildItem -LiteralPath (Join-Path $r "System/parallel-ready") -Filter "*.ready" -ErrorAction SilentlyContinue)
  Test-Ok ($res.ExitCode -eq 0 -and $done.Count -eq 2 -and $ready.Count -eq 2) "mixed free+paid tasks run concurrently with parallelism=1 in different folders"
  $probe = Join-Path $r "mixed-probe.ps1"
  Write-TestText $probe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
$a = [pscustomobject]@{ folder = "A"; tools = ""; modelPolicy = "free_daily" }
$b = [pscustomobject]@{ folder = "B"; tools = ""; modelPolicy = "paid" }
$c = [pscustomobject]@{ folder = "A/sub"; tools = ""; modelPolicy = "paid" }
Write-Output ("mixed=" + (Test-TaskPilotMixedPolicyPair $a $b))
Write-Output ("compatAB=" + (Test-TaskPilotParallelCompatible $a $b))
Write-Output ("compatSame=" + (Test-TaskPilotParallelCompatible $a $c))
'@
  $pr = Invoke-TestScript $probe @()
  Test-Ok ($pr.ExitCode -eq 0 -and $pr.StdOut -match "mixed=True" -and $pr.StdOut -match "compatAB=True" -and $pr.StdOut -match "compatSame=False") "mixed-policy helper requires paid+free and different folders"
}

Test-Run "Runner policy (daily limit and peak hold)" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$root = $env:TASKPILOT_ROOT; $id = $env:TASKPILOT_TASK_ID
$dir = Join-Path $root "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($dir)
[System.IO.File]::WriteAllText((Join-Path $dir ($id + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  $runner = Join-Path $r "System/scripts/TaskPilot-Runner.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"One","folder":"Excel","request":"x","agent":"opencode"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Two","folder":"Excel","request":"x","agent":"opencode"}'))
  Write-TestText (Join-Path $r "System/runner.json") '{"schema":"taskpilot.runner.v1","dailyLimit":1,"peak":{"enabled":false}}'
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $tasks = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T1 -> DONE" -and $res.StdOut -match "policy hold" -and ($tasks | Where-Object { $_.id -eq "T2" }).state -eq "NEW") "dailyLimit stops after one run and leaves next task queued"
  $st = Get-Content -Raw -LiteralPath (Join-Path $r "System/state/runner-state.json") | ConvertFrom-Json
  Test-Ok ($st.runsToday -eq 1 -and $st.dailyLimit -eq 1) "runner-state tracks runsToday/dailyLimit"
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T2")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t2 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T2" })[0]
  Test-Ok ($t2.state -eq "NEW" -and $res.StdOut -match "policy hold" -and $res.StdOut -match "daily limit") "dailyLimit persists across invocations"
  $now = Get-Date
  $dayNames = @("Sun","Mon","Tue","Wed","Thu","Fri","Sat")
  $today = $dayNames[[int]$now.DayOfWeek]
  $start = $now.AddHours(-1).ToString("HH:mm")
  $end = $now.AddHours(1).ToString("HH:mm")
  $peakJson = ConvertTo-Json -Compress -InputObject @{ schema = "taskpilot.runner.v1"; dailyLimit = 0; peak = @{ enabled = $true; start = $start; end = $end; weekdays = @($today); skipDuringPeak = $true; blockedModelPatterns = @() } }
  Write-TestText (Join-Path $r "System/runner.json") $peakJson
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T2")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t2 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T2" })[0]
  $st = Get-Content -Raw -LiteralPath (Join-Path $r "System/state/runner-state.json") | ConvertFrom-Json
  Test-Ok ($t2.state -eq "NEW" -and $res.StdOut -match "policy hold" -and $res.StdOut -match "peak" -and $st.state -eq "HOLD") "peak skipDuringPeak holds queued task and reports HOLD"
  Write-TestText (Join-Path $r "System/runner.json") '{"schema":"taskpilot.runner.v1","dailyLimit":0,"peak":{"enabled":false}}'
  $res = Invoke-TestScript $runner @("-Root", $r, "-Once", "-TaskId", "T2")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "T2 -> DONE") "task runs after policy hold clears"
}

Test-Run "Watcher skips OpenCode tasks and invokes runner" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$root = $env:TASKPILOT_ROOT; $id = $env:TASKPILOT_TASK_ID
$dir = Join-Path $root "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($dir)
[System.IO.File]::WriteAllText((Join-Path $dir ($id + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Watcher opencode","folder":"Excel","request":"x","agent":"opencode"}'))
  $watch = Join-Path $r "System/scripts/TaskPilot-Watch.ps1"
  $res = Invoke-TestScript $watch @("-Root", $r, "-Once", "-DryRun", "-NoOpen")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $t1 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T1" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "no pending work" -and $t1.state -eq "NEW") "watcher dry-run ignores OpenCode task"
  $res = Invoke-TestScript $watch @("-Root", $r, "-Once", "-NoOpen") 60
  $t1 = $null
  for ($i = 0; $i -lt 80; $i++) {
    $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
    $t1 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T1" })[0]
    if ($t1.state -eq "DONE") { break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok ($res.ExitCode -eq 0 -and $t1.state -eq "DONE") "watcher launches detached runner and OpenCode task completes"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $r "System/state/last-trigger-prompt.txt"))) "OpenCode-only task does not trigger Copilot prompt"
}

Test-Run "Copilot follow-up pulls next task immediately on close" {
  $r = New-TempRoot
  $stub = Join-Path $r "System/scripts/TaskPilot-Watch.ps1"
  Write-TestText $stub @'
param([string]$Root="",[switch]$Once,[switch]$WaitScan)
$m = Join-Path $Root "Done/copilot-next.txt"
[System.IO.File]::WriteAllText($m, "next-triggered")
exit 0
'@
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Copilot probe","folder":"Excel","request":"x","agent":"copilot"}'))
  $fp = $null
  try {
    $fp = Start-TaskPilotCopilotFollowBackground $r "T1"
    Start-Sleep -Seconds 2
    $premature = Test-Path -LiteralPath (Join-Path $r "Done/copilot-next.txt")
    [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T1", "-Json", '{"state":"STARTED","claimedAt":"2027-01-01 20:00"}'))
    Start-Sleep -Seconds 2
    $premature2 = Test-Path -LiteralPath (Join-Path $r "Done/copilot-next.txt")
    [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T1", "-Json", '{"state":"DONE"}'))
    $marked = $false
    for ($i = 0; $i -lt 30; $i++) {
      if (Test-Path -LiteralPath (Join-Path $r "Done/copilot-next.txt")) { $marked = $true; break }
      Start-Sleep -Milliseconds 500
    }
    Test-Ok ($null -ne $fp -and (-not $premature) -and (-not $premature2) -and $marked) "copilot follow-up waits for NEW->STARTED, then triggers next watch scan on close"
  } finally {
    if ($null -ne $fp) {
      try { if (-not $fp.HasExited) { $fp.Kill() } } catch { }
      try { $fp.Dispose() } catch { }
    }
  }
}

Test-Run "Watcher treats request.txt alone in Work folder as drop-in input" {
  $r = New-TempRoot
  $wdir = Join-Path $r "Work/Excel"
  [void](New-Item -ItemType Directory -Path $wdir -Force)
  $req = Join-Path $wdir "request.txt"
  Write-TestText $req "Process this request."
  $old = (Get-Date).AddMinutes(-30)
  (Get-Item -LiteralPath $req).LastWriteTime = $old
  try { (Get-Item -LiteralPath $req).CreationTime = $old } catch { }
  $watch = Join-Path $r "System/scripts/TaskPilot-Watch.ps1"
  $res = Invoke-TestScript $watch @("-Root", $r, "-Once", "-DryRun", "-NoOpen")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "Excel/request\.txt" -and $res.StdOut -match "workFiles=1") "request-only folder is pending drop-in work"
  $inp = Join-Path $wdir "input.txt"
  Write-TestText $inp "Input data."
  (Get-Item -LiteralPath $inp).LastWriteTime = $old
  try { (Get-Item -LiteralPath $inp).CreationTime = $old } catch { }
  $res2 = Invoke-TestScript $watch @("-Root", $r, "-Once", "-DryRun", "-NoOpen")
  Test-Ok ($res2.ExitCode -eq 0 -and $res2.StdOut -notmatch "Excel/request\.txt" -and $res2.StdOut -match "Excel/input\.txt") "request.txt beside normal inputs stays metadata only"
}

Test-Run "Watcher auto-creates drop-in tasks and runner updates work ledger" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$root = $env:TASKPILOT_ROOT; $id = $env:TASKPILOT_TASK_ID
$dir = Join-Path $root "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($dir)
[System.IO.File]::WriteAllText((Join-Path $dir ($id + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $idxPath = Join-Path $r "System/index.html"
  $html0 = [System.IO.File]::ReadAllText($idxPath, [System.Text.Encoding]::UTF8)
  $m0 = [regex]::Match($html0, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  $obj0 = $m0.Groups[1].Value | ConvertFrom-Json
  if ($null -eq $obj0.settings.automation) { $obj0.settings | Add-Member -NotePropertyName automation -NotePropertyValue ([pscustomobject]@{}) -Force }
  $obj0.settings.automation | Add-Member -NotePropertyName defaultAgent -NotePropertyValue "opencode" -Force
  $block0 = ConvertTo-Json -InputObject $obj0 -Depth 12
  Write-TestText $idxPath ($html0.Substring(0, $m0.Groups[1].Index) + $block0 + $html0.Substring($m0.Groups[1].Index + $m0.Groups[1].Length))
  $wdir = Join-Path $r "Work/Excel"; [void](New-Item -ItemType Directory -Force -Path $wdir)
  $req = Join-Path $wdir "request.txt"; Write-TestText $req "Summarise the input file."
  $inp = Join-Path $wdir "input.txt"; Write-TestText $inp "hello data"
  $old = (Get-Date).AddMinutes(-30)
  foreach ($f in @($req, $inp)) { (Get-Item -LiteralPath $f).LastWriteTime = $old; try { (Get-Item -LiteralPath $f).CreationTime = $old } catch { } }
  $watch = Join-Path $r "System/scripts/TaskPilot-Watch.ps1"
  $res = Invoke-TestScript $watch @("-Root", $r, "-Once", "-NoOpen") 60
  $t1 = $null
  for ($i = 0; $i -lt 80; $i++) {
    $html = [System.IO.File]::ReadAllText($idxPath, [System.Text.Encoding]::UTF8)
    $t1 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T1" })[0]
    if ($null -ne $t1 -and $t1.state -eq "DONE") { break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok ($null -ne $t1 -and $t1.state -eq "DONE" -and $t1.folder -eq "Excel" -and $t1.agent -eq "opencode" -and $t1.request -match "Summarise the input file" -and $t1.request -match "Work/Excel/input.txt") "watcher creates drop-in task with request.txt metadata and runner completes it"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $r "System/state/last-trigger-prompt.txt"))) "drop-in handled by OpenCode does not trigger Copilot prompt"
  $ledgerPath = Join-Path $r "System/state/work-ledger.json"
  $led = [System.IO.File]::ReadAllText($ledgerPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $le = $led.files.PSObject.Properties['Excel/input.txt'].Value
  $lreq = $led.files.PSObject.Properties['Excel/request.txt']
  Test-Ok ($null -ne $le -and $le.task -eq "T1" -and $le.state -eq "DONE" -and @($le.outputs) -contains "Excel/T1_out.txt" -and $null -eq $lreq) "runner marks linked Work input DONE with outputs in ledger"
  $markerPath = Join-Path $r "Work/Excel/input.txt.taskpilot-done"
  $markerObj = if (Test-Path -LiteralPath $markerPath) { [System.IO.File]::ReadAllText($markerPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } else { $null }
  Test-Ok ($null -ne $markerObj -and $markerObj.schema -eq "taskpilot.work-done.v1" -and $markerObj.task -eq "T1" -and @($markerObj.outputs) -contains "Excel/T1_out.txt") "processed Work input gets .taskpilot-done marker"
  Test-Ok ((Test-Path -LiteralPath $inp) -and ([System.IO.File]::ReadAllText($inp) -eq "hello data") -and (Test-Path -LiteralPath $req) -and ([System.IO.File]::ReadAllText($req) -eq "Summarise the input file.")) "original Work files stay untouched in Work"
  $execTxt = if (Test-Path -LiteralPath (Join-Path $r "System/logs/execution.md")) { [System.IO.File]::ReadAllText((Join-Path $r "System/logs/execution.md"), [System.Text.Encoding]::UTF8) } else { "" }
  Test-Ok ($execTxt -match "\| T1 \| DONE " -and $execTxt -match "Excel/T1_out.txt") "runner appends DONE line to execution.md"
  $res2 = Invoke-TestScript $watch @("-Root", $r, "-Once", "-NoOpen") 60
  $html2 = [System.IO.File]::ReadAllText($idxPath, [System.Text.Encoding]::UTF8)
  $tasks2 = @(([regex]::Match($html2, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  Test-Ok ($res2.ExitCode -eq 0 -and @($tasks2).Count -eq 1 -and $res2.StdOut -match "no pending work") "settled DONE drop-in is not duplicated on the next scan"
  $fresh = Join-Path $wdir "fresh.txt"; Write-TestText $fresh "still preparing"
  $nowFresh = Get-Date; (Get-Item -LiteralPath $fresh).LastWriteTime = $nowFresh; try { (Get-Item -LiteralPath $fresh).CreationTime = $nowFresh } catch { }
  $res3 = Invoke-TestScript $watch @("-Root", $r, "-Once", "-NoOpen") 60
  $html3 = [System.IO.File]::ReadAllText($idxPath, [System.Text.Encoding]::UTF8)
  $tasks3 = @(([regex]::Match($html3, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks)
  Test-Ok ($res3.ExitCode -eq 0 -and @($tasks3).Count -eq 1 -and $res3.StdOut -match "settle" -and -not (Test-Path -LiteralPath (Join-Path $wdir "fresh.txt.taskpilot-done"))) "fresh Work file waits 15 minutes before auto task creation"
}

Test-Run "Web server auth, save/conflict and agent endpoints (fake CLI)" {
  $r = New-TempRoot
  $oldXdg = $env:XDG_CONFIG_HOME
  $env:XDG_CONFIG_HOME = Join-Path $r "xdg"
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$all = @($args)
if ($all.Count -gt 0 -and $all[0] -eq "models") { Write-Output "provider/model-a"; Write-Output "provider/model-b"; exit 0 }
if ($all.Count -gt 0 -and $all[0] -eq "sessions") { Write-Output '[{"id":"ses_1","title":"Web session"}]'; exit 0 }
$dir = Join-Path $env:TASKPILOT_ROOT "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($dir)
[System.IO.File]::WriteAllText((Join-Path $dir ($env:TASKPILOT_TASK_ID + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run"); $a.modelsArgs = @("-NoProfile", "-File", $fake, "models"); $a.sessionsArgs = @("-NoProfile", "-File", $fake, "sessions") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  $port = 18200 + (Get-Random -Minimum 0 -Maximum 200)
  $env:TASKPILOT_WEB_USER = "test"; $env:TASKPILOT_WEB_PASS = "testpass"
  try { $web = Start-TestProcess (Join-Path $r "System/scripts/TaskPilot-Web.ps1") @("-Root", $r, "-Port", [string]$port, "-BindAddress", "127.0.0.1") $r } finally { }
  $base = "http://127.0.0.1:" + $port
  Test-Ok (Wait-Http ($base + "/healthz") @{} 40) "web server starts on test port"
  $r1 = Invoke-Http "GET" ($base + "/healthz")
  Test-Ok ($r1.Status -eq 401) "web /healthz without auth -> 401"
  $auth = @{ Authorization = ("Basic " + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("test:testpass"))) }
  $r1 = Invoke-Http "GET" ($base + "/") $auth
  Test-Ok ($r1.Status -eq 200 -and $r1.Text.Contains("taskpilot-tasks")) "web / with auth serves board"
  $r1 = Invoke-Http "GET" ($base + "/api/ping") $auth
  Test-Ok ($r1.Status -eq 403) "web /api requires X-TaskPilot"
  $ax = @{ Authorization = $auth.Authorization; "X-TaskPilot" = "1" }
  $r1 = Invoke-Http "GET" ($base + "/api/ping") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).network -eq $true) "web /api/ping returns network metadata"
  $r1 = Invoke-Http "GET" ($base + "/api/update/status") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).ok -eq $true) "web update-status endpoint works"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-models/opencode") $ax
  Test-Ok ($r1.Status -eq 200 -and @(($r1.Text | ConvertFrom-Json).models).Count -eq 2) "web agent-models endpoint lists fake models"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-sessions/opencode") $ax
  Test-Ok ($r1.Status -eq 200 -and @(($r1.Text | ConvertFrom-Json).sessions).Count -eq 1 -and ($r1.Text | ConvertFrom-Json).sessions[0].id -eq "ses_1") "web agent-sessions endpoint lists CLI sessions"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-status") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).ok -eq $true) "web agent-status endpoint works"
  $btn = Invoke-Http "GET" ($base + "/api/block") $ax
  $blk = $btn.Text | ConvertFrom-Json
  $baseBlock = $blk.block
  $baseHash = $blk.hash
  Test-Ok ($baseHash -match '^[0-9a-f]{64}$') "web block returns full-file hash"
  $pgr = Invoke-Http "GET" ($base + "/api/page") $ax
  $pgd = $pgr.Text | ConvertFrom-Json
  Test-Ok ($pgr.Status -eq 200 -and $pgd.ok -eq $true -and $pgd.hash -eq $baseHash -and $pgd.html.Contains("taskpilot-tasks")) "web page endpoint returns current html and hash"
  $uiText = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  Test-Ok ($uiText.Contains('function mergeBoardData') -and $uiText.Contains('/api/page') -and -not $uiText.Contains('changed externally. Click Reload')) "board UI merges external changes instead of failing save"
  $page = (Invoke-Http "GET" ($base + "/") $auth).Text
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $page; base = ($baseBlock + "x"); baseHash = $baseHash } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 409) "web save conflict -> 409"
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $page; base = $baseBlock } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 409) "web save rejects legacy page without hash (post-update overwrite guard)"
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $page; base = $baseBlock; baseHash = ($baseHash + "x") } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 409) "web save rejects stale full-file hash"
  $newPage = $page.Replace('"nextId": 1', '"nextId": 2')
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $newPage; base = $baseBlock; baseHash = $baseHash } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).updated -eq $true -and ($r1.Text | ConvertFrom-Json).hash -match '^[0-9a-f]{64}$') "web save succeeds and snapshots"
  Stop-TestProcess $web
  Remove-Item Env:TASKPILOT_WEB_USER -ErrorAction SilentlyContinue
  Remove-Item Env:TASKPILOT_WEB_PASS -ErrorAction SilentlyContinue
  $logTxt = if (Test-Path -LiteralPath (Join-Path $r "System/logs/web.log")) { Get-Content -Raw -LiteralPath (Join-Path $r "System/logs/web.log") } else { "" }
  Test-Ok (-not $logTxt.Contains("testpass")) "web log does not contain plaintext password"
  $port2 = $port + 1
  $web2 = Start-TestProcess (Join-Path $r "System/scripts/TaskPilot-Web.ps1") @("-Root", $r, "-Port", [string]$port2, "-BindAddress", "127.0.0.1") $r
  try {
    $base2 = "http://127.0.0.1:" + $port2
    Test-Ok (Wait-Http ($base2 + "/healthz") @{} 40) "web server starts without credentials"
    $r1 = Invoke-Http "GET" ($base2 + "/")
    Test-Ok ($r1.Status -eq 200 -and $r1.Text.Contains("taskpilot-tasks")) "open web serves board before first-use credentials"
    $r1 = Invoke-Http "GET" ($base2 + "/api/ping") @{ "X-TaskPilot" = "1" }
    Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).auth -eq $false) "open web reports auth disabled"
    $sha = [System.Security.Cryptography.SHA256]::Create()
    $newHash = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes("newuser:newpass"))).Replace("-", "").ToLowerInvariant()); $sha.Dispose()
    $payload = @{ everyMinutes = 20; scheduler = $false; keepAwake = $true; web = $true; webUser = "newuser"; webPassHash = $newHash; runner = $false; updates = $true } | ConvertTo-Json -Compress
    $r1 = Invoke-Http "POST" ($base2 + "/api/schedule") @{ "X-TaskPilot" = "1" } $payload
    Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).webAuth -eq $true) "web /api/schedule enables first-use auth immediately"
    $r1 = Invoke-Http "GET" ($base2 + "/")
    Test-Ok ($r1.Status -eq 401) "web requires auth after first-use credentials"
    $r1 = Invoke-Http "GET" ($base2 + "/") @{ Authorization = ("Basic " + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("newuser:newpass"))) }
    Test-Ok ($r1.Status -eq 200 -and $r1.Text.Contains("taskpilot-tasks")) "web accepts newly set credentials"
    $envFile = Join-Path $r "xdg/taskpilot-web.env"
    $envTxt = if (Test-Path -LiteralPath $envFile) { Get-Content -Raw -LiteralPath $envFile } else { "" }
    Test-Ok ($envTxt -match "TASKPILOT_WEB_USER=.+newuser" -and $envTxt -match "TASKPILOT_WEB_PASS_HASH=.+[0-9a-f]{64}") "web credentials persist to env file"
  } finally { Stop-TestProcess $web2; if ($null -eq $oldXdg) { Remove-Item Env:XDG_CONFIG_HOME -ErrorAction SilentlyContinue } else { $env:XDG_CONFIG_HOME = $oldXdg } }
}

Test-Run "Bridge endpoints and background agent run" {
  $r = New-TempRoot
  $fake = Join-Path $r "System/fake-agent.ps1"
  Write-TestText $fake @'
$joined = (@($args) -join " ")
if ($joined -match "slow-model") { Start-Sleep -Seconds 30; exit 0 }
$dir = Join-Path $env:TASKPILOT_ROOT "Done/Excel"; [void][System.IO.Directory]::CreateDirectory($dir)
[System.IO.File]::WriteAllText((Join-Path $dir ($env:TASKPILOT_TASK_ID + "_out.txt")), "ok")
'@
  $agPath = Join-Path $r "System/agents.json"
  $ag = Get-Content -Raw -LiteralPath $agPath | ConvertFrom-Json
  foreach ($a in @($ag.agents)) { if ($a.id -eq "opencode") { $a.command = $script:PS; $a.commandPaths = @(); $a.args = @("-NoProfile", "-File", $fake, "run") } }
  Write-TestText $agPath (ConvertTo-Json -InputObject $ag -Depth 10)
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Bridge run","folder":"Excel","request":"x","agent":"opencode"}'))
  $port = 18400 + (Get-Random -Minimum 0 -Maximum 200)
  $br = Start-TestProcess (Join-Path $r "System/scripts/TaskPilot-Bridge.ps1") @("-Root", $r, "-Port", [string]$port, "-NoBrowser", "-SchedulerDryRun") $r
  $base = "http://127.0.0.1:" + $port
  Test-Ok (Wait-Http ($base + "/api/ping") @{} 40) "bridge starts on test port"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-status")
  Test-Ok ($r1.Status -eq 403) "bridge agent-status requires X-TaskPilot"
  $r1 = Invoke-Http "GET" ($base + "/api/update/status")
  Test-Ok ($r1.Status -eq 403) "bridge update-status requires X-TaskPilot"
  $ax = @{ "X-TaskPilot" = "1" }
  $r1 = Invoke-Http "GET" ($base + "/api/update/status") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).ok -eq $true) "bridge update-status endpoint works"
  $r1 = Invoke-Http "POST" ($base + "/api/schedule") $ax (@{ everyMinutes = 14; scheduler = $true; keepAwake = $false; web = $false; updates = $false } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 400 -and $r1.Text -match "between 15 and 1440") "bridge schedule rejects interval below 15 minutes"
  $r1 = Invoke-Http "POST" ($base + "/api/schedule") $ax (@{ everyMinutes = 20; scheduler = $true; keepAwake = $false; web = $false; updates = $false } | ConvertTo-Json -Compress)
  $schedRes = $r1.Text | ConvertFrom-Json
  Test-Ok ($r1.Status -eq 200 -and $schedRes.updates -eq $false -and (@($schedRes.lines) -join " ") -match "WouldRemoveSelfUpdate=true") "bridge schedule API disables auto-update"
  $blk = (Invoke-Http "GET" ($base + "/api/block") $ax).Text | ConvertFrom-Json
  Test-Ok ($blk.hash -match '^[0-9a-f]{64}$') "bridge block returns full-file hash"
  $bpg = Invoke-Http "GET" ($base + "/api/page") $ax
  $bpgd = $bpg.Text | ConvertFrom-Json
  Test-Ok ($bpg.Status -eq 200 -and $bpgd.ok -eq $true -and $bpgd.hash -eq $blk.hash -and $bpgd.html.Contains("taskpilot-tasks")) "bridge page endpoint returns current html and hash"
  $bpage = (Invoke-Http "GET" ($base + "/") @{}).Text
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $bpage; base = $blk.block } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 409) "bridge save rejects legacy page without hash"
  $r1 = Invoke-Http "POST" ($base + "/api/save") $ax (@{ html = $bpage; base = $blk.block; baseHash = $blk.hash } | ConvertTo-Json -Compress)
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).hash -eq $blk.hash) "bridge save accepts current full-file hash"
  $r1 = Invoke-Http "POST" ($base + "/api/agent-run") $ax "{}"
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).started -eq $true) "bridge agent-run starts background runner"
  $done = $false
  for ($i = 0; $i -lt 120; $i++) {
    $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
    $t = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T1" })[0]
    if ($t.state -eq "DONE") { $done = $true; break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok $done "bridge background run completes OpenCode task"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-status") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).state.taskId -eq "T1") "bridge agent-status reflects last run"
  $r1 = Invoke-Http "POST" ($base + "/api/agent-pause") $ax '{"paused":true}'
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).paused -eq $true) "bridge agent-pause sets paused"
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Paused task","folder":"Excel","request":"x","agent":"opencode"}'))
  [void](Invoke-Http "POST" ($base + "/api/agent-run") $ax "{}")
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $tp2 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T2" })[0]
  Test-Ok ($tp2.state -eq "NEW") "paused runner leaves queued task NEW"
  $r1 = Invoke-Http "GET" ($base + "/api/agent-status") $ax
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).paused -eq $true) "agent-status reports paused flag"
  $r1 = Invoke-Http "POST" ($base + "/api/agent-pause") $ax '{"paused":false}'
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).paused -eq $false) "bridge agent-pause resumes"
  $t2done = $false
  for ($i = 0; $i -lt 80; $i++) {
    $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
    $tp2b = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T2" })[0]
    if ($tp2b.state -eq "DONE") { $t2done = $true; break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok $t2done "resume runs queued task T2"
  Start-Sleep -Milliseconds 500
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Cancel task","folder":"Excel","request":"x","agent":"opencode","model":"slow-model"}'))
  [void](Invoke-Http "POST" ($base + "/api/agent-run") $ax '{"taskId":"T3"}')
  $started = $false
  for ($i = 0; $i -lt 80; $i++) {
    $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
    $t3 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T3" })[0]
    if ($t3.state -eq "STARTED") { $started = $true; break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok $started "slow agent task becomes STARTED"
  $r1 = Invoke-Http "POST" ($base + "/api/agent-cancel") $ax '{"taskId":"T3"}'
  Test-Ok ($r1.Status -eq 200 -and ($r1.Text | ConvertFrom-Json).ok -eq $true) "bridge agent-cancel accepts taskId"
  $reopened = $false
  for ($i = 0; $i -lt 60; $i++) {
    $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
    $t3 = @(([regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>').Groups[1].Value | ConvertFrom-Json).tasks | Where-Object { $_.id -eq "T3" })[0]
    if ($t3.state -eq "REOPEN") { $reopened = $true; break }
    Start-Sleep -Milliseconds 500
  }
  Test-Ok $reopened "cancelled running task returns to REOPEN"
  Stop-TestProcess $br
}

Test-Run "Scheduler dry-run and Linux cron fake sandbox" {
  $r = New-TempRoot
  $inst = Join-Path $r "System/scripts/Install-TaskPilotScheduler.ps1"
  $res = Invoke-TestScript $inst @("-Root", $r, "-EveryMinutes", "30", "-Runner", "-DryRun")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "WouldInstallToolsUpdate=true" -and $res.StdOut -match "WouldInstallSelfUpdate=true" -and $res.StdOut -match "WouldInstallRunner=true") "scheduler dry-run reports tools/self-update/runner"
  $res = Invoke-TestScript $inst @("-Root", $r, "-EveryMinutes", "30", "-NoSelfUpdate", "-DryRun")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "WouldRemoveSelfUpdate=true" -and $res.StdOut -notmatch "WouldInstallSelfUpdate=true") "scheduler dry-run honors NoSelfUpdate"
  if (-not $script:TestIsWin) {
    $fakebin = Join-Path $r "fakebin"; [void](New-Item -ItemType Directory -Path $fakebin -Force)
    $cronStore = Join-Path $r "fake-crontab.txt"
    $cronSh = "#!/usr/bin/env bash`nstore=`"`$FAKE_CRONTAB_STORE`"`nif [ `"`$1`" = `"-l`" ]; then if [ -f `"`$store`" ]; then cat `"`$store`"; exit 0; else exit 1; fi; fi`nif [ -f `"`$1`" ]; then cp `"`$1`" `"`$store`"; exit 0; fi`nexit 2`n"
    Write-TestText (Join-Path $fakebin "crontab") $cronSh
    & chmod +x (Join-Path $fakebin "crontab")
    $sysCall = "#!/usr/bin/env bash`necho `"`$0 `$*`" >> `"`${FAKE_SYSTEMD_LOG:-/dev/null}`"`nexit 0`n"
    foreach ($fakeCmd in @("systemctl", "loginctl")) { Write-TestText (Join-Path $fakebin $fakeCmd) $sysCall; & chmod +x (Join-Path $fakebin $fakeCmd) }
    $xdgTmp = Join-Path $r "xdg-config"
    [void](New-Item -ItemType Directory -Force -Path (Join-Path $xdgTmp "systemd/user"))
    $oldPath = $env:PATH; $oldStore = $env:FAKE_CRONTAB_STORE; $oldPwsh = $env:TASKPILOT_PWSH
    $oldXdg = $env:XDG_CONFIG_HOME; $oldSysLog = $env:FAKE_SYSTEMD_LOG
    $env:PATH = $fakebin + [System.IO.Path]::PathSeparator + $oldPath
    $env:FAKE_CRONTAB_STORE = $cronStore
    $env:TASKPILOT_PWSH = $script:PS
    $env:XDG_CONFIG_HOME = $xdgTmp
    $env:FAKE_SYSTEMD_LOG = Join-Path $r "systemd-calls.txt"
    try {
      $res = Invoke-TestScript $inst @("-Root", $r, "-EveryMinutes", "30")
      $cron = if (Test-Path -LiteralPath $cronStore) { Get-Content -Raw -LiteralPath $cronStore } else { "" }
      Test-Ok ($res.ExitCode -eq 0 -and $cron.Contains("# taskpilot:TaskPilot-Watch") -and $cron.Contains("# taskpilot:TaskPilot-Tools-Update") -and $cron.Contains("# taskpilot:TaskPilot-Update")) "Linux installer writes watcher, tools and self-update cron lines"
      $res = Invoke-TestScript $inst @("-Root", $r, "-Status")
      Test-Ok ($res.StdOut -match "WatchInstalled=true" -and $res.StdOut -match "ToolsUpdateInstalled=true" -and $res.StdOut -match "SelfUpdateInstalled=true") "Linux status reports schedules"
      $res = Invoke-TestScript $inst @("-Root", $r, "-EveryMinutes", "30", "-NoSelfUpdate")
      $cron = if (Test-Path -LiteralPath $cronStore) { Get-Content -Raw -LiteralPath $cronStore } else { "" }
      Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "SelfUpdateRemoved=true" -and -not $cron.Contains("# taskpilot:TaskPilot-Update") -and $cron.Contains("# taskpilot:TaskPilot-Watch")) "NoSelfUpdate removes auto-update cron and keeps watcher"
      $res = Invoke-TestScript $inst @("-Root", $r, "-Status")
      Test-Ok ($res.StdOut -match "SelfUpdateInstalled=false") "status reports auto-update off"
      $res = Invoke-TestScript $inst @("-Root", $r, "-Runner", "-RunnerOnly")
      $unitPath = Join-Path $xdgTmp "systemd/user/taskpilot-runner.service"
      $unit = if (Test-Path -LiteralPath $unitPath) { Get-Content -Raw -LiteralPath $unitPath } else { "" }
      Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "RunnerInstalled=true" -and $unit.Contains("TaskPilot-Runner.ps1") -and $unit.Contains("-Loop -IntervalSeconds 60") -and $unit.Contains("Restart=always")) "Linux runner service unit installed (loop 60s)"
      $res = Invoke-TestScript $inst @("-Root", $r, "-Status")
      Test-Ok ($res.StdOut -match "RunnerInstalled=true") "status reports runner service installed"
      $res = Invoke-TestScript $inst @("-Root", $r, "-NoRunner")
      Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "RunnerRemoved=true" -and -not (Test-Path -LiteralPath $unitPath)) "NoRunner removes runner service unit"
      foreach ($k in @("TASKPILOT_WEB_USER", "TASKPILOT_WEB_PASS", "TASKPILOT_WEB_PASS_HASH")) { Remove-Item -Path ("Env:" + $k) -ErrorAction SilentlyContinue }
      $res = Invoke-TestScript $inst @("-Root", $r, "-Web", "-WebOnly")
      $webEnvPath = Join-Path $xdgTmp "taskpilot-web.env"
      $webEnv = if (Test-Path -LiteralPath $webEnvPath) { Get-Content -Raw -LiteralPath $webEnvPath } else { "" }
      Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "WebInstalled=true" -and $webEnv -notmatch "TASKPILOT_WEB_PASS_HASH") "Linux installer allows open web until first-use credentials"
      $res = Invoke-TestScript $inst @("-Root", $r, "-Remove")
      $cron = ""
      if (Test-Path -LiteralPath $cronStore) { $cron = [System.IO.File]::ReadAllText($cronStore) }
      Test-Ok ($res.ExitCode -eq 0 -and -not $cron.Contains("taskpilot:")) "Linux remove clears cron lines"
    } finally {
      $env:PATH = $oldPath
      if ($null -eq $oldStore) { Remove-Item Env:FAKE_CRONTAB_STORE -ErrorAction SilentlyContinue } else { $env:FAKE_CRONTAB_STORE = $oldStore }
      if ($null -eq $oldPwsh) { Remove-Item Env:TASKPILOT_PWSH -ErrorAction SilentlyContinue } else { $env:TASKPILOT_PWSH = $oldPwsh }
      if ($null -eq $oldXdg) { Remove-Item Env:XDG_CONFIG_HOME -ErrorAction SilentlyContinue } else { $env:XDG_CONFIG_HOME = $oldXdg }
      if ($null -eq $oldSysLog) { Remove-Item Env:FAKE_SYSTEMD_LOG -ErrorAction SilentlyContinue } else { $env:FAKE_SYSTEMD_LOG = $oldSysLog }
    }
  } else {
    Test-Ok ($res.StdOut -match "<Command>wscript.exe</Command>") "scheduler dry-run XML includes hidden wscript task action"
  }
}

Test-Run "Self-update from local archive preserves user data" {
  $r = New-TempRoot
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Keep me","folder":"Excel","request":"x"}'))
  $localIndex = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  $srcIndex = Get-Content -Raw -LiteralPath (Join-Path $Root "System/index.html")
  $marker = "<!-- native-update-marker -->"
  $newIndex = $srcIndex.Replace("</body>", $marker + "`n</body>")
  $zip = Join-Path $r "update.zip"
  Add-Type -AssemblyName System.IO.Compression
  Add-Type -AssemblyName System.IO.Compression.FileSystem
  $fs = [System.IO.File]::Open($zip, [System.IO.FileMode]::Create)
  try {
    $za = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
      $entries = @{
        "taskpilot-folder-main/README.md" = "# UPDATED NATIVE`n";
        "taskpilot-folder-main/CONTRIBUTING.md" = "# CONTRIBUTING NATIVE`n";
        "taskpilot-folder-main/.gitignore" = "# UPDATED GITIGNORE`n";
        "taskpilot-folder-main/System/index.html" = $newIndex;
        "taskpilot-folder-main/System/scripts/TaskPilot-Watch.ps1" = (Get-Content -Raw -LiteralPath (Join-Path $r "System/scripts/TaskPilot-Watch.ps1"));
        "taskpilot-folder-main/Work/evil.txt" = "EVIL";
        "taskpilot-folder-main/System/state/work-ledger.json" = '{"evil":true}'
      }
      foreach ($k in @($entries.Keys)) {
        $e = $za.CreateEntry($k)
        $sw = New-Object System.IO.StreamWriter($e.Open(), (New-Object System.Text.UTF8Encoding($false)))
        try { $sw.Write([string]$entries[$k]) } finally { $sw.Close() }
      }
    } finally { $za.Dispose() }
  } finally { $fs.Close() }
  $upd = Join-Path $r "System/scripts/Update-TaskPilot.ps1"
  $mIdx = [regex]::Match($localIndex, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  $objIdx = $mIdx.Groups[1].Value | ConvertFrom-Json
  $objIdx.settings.automation | Add-Member -NotePropertyName updates -NotePropertyValue $false -Force
  $offBlock = ConvertTo-Json -InputObject $objIdx -Depth 12
  $offIndex = $localIndex.Substring(0, $mIdx.Groups[1].Index) + $offBlock + $localIndex.Substring($mIdx.Groups[1].Index + $mIdx.Groups[1].Length)
  Write-TestText (Join-Path $r "System/index.html") $offIndex
  $res = Invoke-TestScript $upd @("-Root", $r, "-ArchivePath", $zip, "-CommitSha", "native123")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "disabled in Settings" -and -not (Get-Content -Raw -LiteralPath (Join-Path $r "README.md")).Contains("UPDATED NATIVE")) "self-update skips when updates disabled in settings"
  Write-TestText (Join-Path $r "System/index.html") $localIndex
  $res = Invoke-TestScript $upd @("-Root", $r, "-ArchivePath", $zip, "-CommitSha", "native123", "-DryRun")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "would update") "self-update dry-run reports change"
  Test-Ok (-not (Get-Content -Raw -LiteralPath (Join-Path $r "README.md")).Contains("UPDATED NATIVE")) "self-update dry-run writes nothing"
  $giPath = Join-Path $r ".gitignore"
  if ($script:TestIsWin) {
    $giAttrs = [int][System.IO.File]::GetAttributes($giPath)
    [System.IO.File]::SetAttributes($giPath, [System.IO.FileAttributes]($giAttrs -bor [int][System.IO.FileAttributes]::ReadOnly -bor [int][System.IO.FileAttributes]::Hidden))
  }
  $res = Invoke-TestScript $upd @("-Root", $r, "-ArchivePath", $zip, "-CommitSha", "native123")
  Test-Ok ($res.ExitCode -eq 0 -and (Get-Content -Raw -LiteralPath (Join-Path $r "README.md")).Contains("UPDATED NATIVE")) "self-update applies source README"
  Test-Ok ((Get-Content -Raw -LiteralPath (Join-Path $r "CONTRIBUTING.md")).Contains("CONTRIBUTING NATIVE")) "self-update applies CONTRIBUTING.md"
  $html = Get-Content -Raw -LiteralPath (Join-Path $r "System/index.html")
  Test-Ok ($html.Contains($marker) -and $html.Contains("Keep me")) "self-update merges new index with local tasks"
  Test-Ok ($html.Contains('"_selfUpdate"') -and $html.Contains('native123')) "self-update marks board block so stale open pages conflict"
  Test-Ok ((Get-Content -Raw -LiteralPath (Join-Path $r ".gitignore")).Contains("UPDATED GITIGNORE")) "self-update replaces read-only/hidden .gitignore on Windows"
  Test-Ok ((Get-Content -Raw -LiteralPath (Join-Path $r "System/state/work-ledger.json")).Contains('"schema"')) "self-update preserves work-ledger state"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $r "Work/evil.txt"))) "self-update does not write Work files"
  $st = Get-Content -Raw -LiteralPath (Join-Path $r "System/state/update-state.json") | ConvertFrom-Json
  Test-Ok ($st.commit -eq "native123" -and (Test-Path -LiteralPath (Join-Path $r ($st.backup + "/README.md")))) "self-update writes state and backup"
}

Test-Run "Core self-update guard respects updates checkbox" {
  $r = New-TempRoot
  $idxPath = Join-Path $r "System/index.html"
  $html = Get-Content -Raw -LiteralPath $idxPath
  $m = [regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
  $obj = $m.Groups[1].Value | ConvertFrom-Json
  $obj.settings.automation | Add-Member -NotePropertyName updates -NotePropertyValue $false -Force
  $block = ConvertTo-Json -InputObject $obj -Depth 12
  $off = $html.Substring(0, $m.Groups[1].Index) + $block + $html.Substring($m.Groups[1].Index + $m.Groups[1].Length)
  Write-TestText $idxPath $off
  $probe = Join-Path $r "probe.ps1"
  Write-TestText $probe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
$res = Invoke-TaskPilotSelfUpdate $PSScriptRoot $false
Write-Output ("exit=" + $res.ExitCode + ";err=" + $res.StdErr)
'@
  $res = Invoke-TestScript $probe @()
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "exit=2" -and $res.StdOut -match "Updates are disabled in Settings") "Core update guard blocks manual API update when disabled"
}

Test-Run "Internal orchestration CLI, model policy, gate and clean sync" {
  $r = New-TempRoot
  $hermesScript = Join-Path $r "System/scripts/TaskPilot-Orchestration.ps1"
  $hh = Join-Path $r "fake-hermes"; [void](New-Item -ItemType Directory -Force -Path (Join-Path $hh "cron"))
  Write-TestText (Join-Path $hh "cron/jobs.json") '{"jobs":[{"id":"legacy1","name":"tarefas-tick","enabled":true,"skills":["joana-email"],"deliver":"telegram:1","workdir":"/old","prompt":"old tarefas"}],"updated_at":""}'
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "install-job", "-HermesHome", $hh)
  $j = Get-Content -Raw -LiteralPath (Join-Path $hh "cron/jobs.json") | ConvertFrom-Json
  $legacy = @($j.jobs | Where-Object { $_.id -eq "legacy1" })[0]
  $job = @($j.jobs | Where-Object { $_.name -eq "taskpilot-tick" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $legacy.prompt -eq "old tarefas" -and $legacy.workdir -eq "/old" -and $job.enabled -eq $false -and $job.workdir -eq $r -and $job.prompt -match "TaskPilot" -and (@($job.skills) -contains "joana-email")) "install-job adds taskpilot job without touching legacy Tarefas job"
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "install-job", "-HermesHome", $hh, "-Enable")
  $j = Get-Content -Raw -LiteralPath (Join-Path $hh "cron/jobs.json") | ConvertFrom-Json
  $job = @($j.jobs | Where-Object { $_.name -eq "taskpilot-tick" })[0]
  Test-Ok ($res.ExitCode -eq 0 -and $job.enabled -eq $true -and @($j.jobs).Count -eq 2) "install-job updates existing TaskPilot job and preserves skills"
  $stDir = Join-Path $r "System/state/hermes"; [void](New-Item -ItemType Directory -Force -Path $stDir)
  Write-TestText (Join-Path $stDir "opencode_llms.md") ("# t`n## Free`n| Sel | # | Model | ID | Source |`n|---|---|---|---|---|`n| 1 | 1 | Free One | free-one | zen |`n| 2 | 2 | Gem One | gem-one | google |`n## Go`n| Sel | # | Model | ID | Incluidos | Entrada | Saida |`n|---|---|---|---|---|---|---|`n| 1 | 3 | Go One | go-one | 100 | 0.1 | 0.2 |`n")
  Write-TestText (Join-Path $stDir "nvidia_llms.json") '{"models":[{"id":"nvidia-one","sel":1}]}' 
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Policy task","folder":"X","request":"x","agent":"opencode"}'))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T1")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "opencode/free-one") "qget selects OpenCode free model first"
  [void](Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "mark-limit", "-Verdict", "FREE_LIMIT", "-Model", "opencode/free-one", "-RetryMin", "30"))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T1")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "google/gem-one") "qget rotates to Gemini API free after OpenCode free limit"
  [void](Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "mark-limit", "-Verdict", "FREE_LIMIT", "-Model", "google/gem-one", "-RetryMin", "30"))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T1")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "nvidia/nvidia-one") "qget rotates to NVIDIA API free after Gemini limit"
  [void](Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "mark-limit", "-Verdict", "FREE_LIMIT", "-Model", "nvidia/nvidia-one", "-RetryMin", "30"))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T1")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -ne 0 -and $qj.blocked -eq $true -and $qj.reason -match "free daily exhausted") "free daily stops after OpenCode/Google/NVIDIA free tiers are exhausted"
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Paid task","folder":"Y","request":"x","agent":"opencode","modelPolicy":"paid"}'))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T2")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "opencode-go/go-one") "paid task uses OpenCode Go when explicitly requested"
  foreach ($sf in @("google_exhausted.json", "nvidia_exhausted.json", "quota.state", "cooldown")) { $p = Join-Path $stDir $sf; if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force } }
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Explicit paid under free daily","folder":"Z","request":"x","agent":"opencode","model":"opencode-go/go-one"}'))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T3")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "opencode/free-one") "free_daily ignores explicit paid model and keeps free rotation"
  [void](Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "mark-limit", "-Verdict", "FREE_LIMIT", "-Model", "opencode/free-one", "-RetryMin", "30"))
  [void](Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "mark-limit", "-Verdict", "FREE_LIMIT", "-Model", "google/gem-one", "-RetryMin", "30"))
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"Explicit exhausted free","folder":"W","request":"x","agent":"opencode","model":"google/gem-one"}'))
  $q = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "qget", "-TaskId", "T4")
  $qj = $q.StdOut | ConvertFrom-Json
  Test-Ok ($q.ExitCode -eq 0 -and $qj.model -eq "nvidia/nvidia-one") "free_daily rotates away from explicit exhausted free model"
  $el = (Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "eligible")).StdOut | ConvertFrom-Json
  Test-Ok (@($el.tasks).Count -ge 1) "eligible lists runnable task"
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "gate", "-GateAction", "acquire", "-Lane", "build", "-Id", "T1", "-ProcessId", [string]$PID)
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "ACQUIRED build T1") "gate acquires build lane"
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "gate", "-GateAction", "acquire", "-Lane", "pipe", "-Id", "T2", "-ProcessId", [string]$PID)
  Test-Ok ($res.ExitCode -eq 3 -and $res.StdOut -match "BLOCKED") "gate keeps build/pipe mutually exclusive"
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "gate", "-GateAction", "release", "-Lane", "build", "-Id", "T1")
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "RELEASED") "gate releases build lane"
  $bf = Join-Path $r "brief.txt"; Write-TestText $bf "same brief text 123"
  $res = Invoke-TestScript $hermesScript @("-Root", $r, "-Command", "brief-similarity", "-Brief", $bf, "-PreviousBrief", $bf)
  Test-Ok ($res.ExitCode -eq 1 -and ($res.StdOut | ConvertFrom-Json).similarity -ge 0.99) "brief similarity blocks repeated brief"
  $u = New-TempRoot
  [void](Invoke-TestScript (Join-Path $u "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $u, "-Command", "add", "-Json", '{"title":"Keep sync task","folder":"X","request":"x"}'))
  Write-TestText (Join-Path $u "README.md") "# stale local readme`n"
  Write-TestText (Join-Path $u "Work/keep.txt") "keep"
  $res = Invoke-TestScript (Join-Path $Root "System/scripts/Sync-TaskPilot.ps1") @("-SourceDir", $Root, "-TargetDir", $u)
  $uh = Get-Content -Raw -LiteralPath (Join-Path $u "System/index.html")
  Test-Ok ($res.ExitCode -eq 0 -and -not (Get-Content -Raw -LiteralPath (Join-Path $u "README.md")).Contains("stale local") -and (Test-Path -LiteralPath (Join-Path $u "Work/keep.txt")) -and $uh.Contains("Keep sync task") -and (Test-Path -LiteralPath (Join-Path $u "System/scripts/Sync-TaskPilot.ps1"))) "sync updates source while preserving target tasks and Work files"
}

Test-Run "MCP caller permissions (native)" {
  $r = New-TempRoot
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Copilot task","folder":"X","request":"x"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"OpenCode task","folder":"X","request":"x","agent":"opencode"}'))
  $proc = Start-TestProcess $mcp @("-Root", $r, "-Mcp", "-AgentId", "opencode") $r
  $lines = @(
    '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05"}}',
    '{"jsonrpc":"2.0","method":"notifications/initialized"}',
    '{"jsonrpc":"2.0","id":2,"method":"tools/list"}',
    '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"taskpilot_list","arguments":{}}}',
    '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"taskpilot_update","arguments":{"id":"T1","lastProgress":"hack"}}}',
    '{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"taskpilot_update","arguments":{"id":"T2","lastProgress":"ok"}}}',
    '{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"taskpilot_dispatch","arguments":{"id":"T2","agent":"opencode"}}}'
  )
  foreach ($l in $lines) { $proc.StandardInput.WriteLine($l) }
  $proc.StandardInput.Close()
  $outTask = $proc.StandardOutput.ReadToEndAsync()
  if (-not $proc.WaitForExit(45000)) { Stop-TestProcess $proc }
  $out = ""
  try { if ($outTask.Wait(15000)) { $out = [string]$outTask.Result } } catch { }
  $replies = @($out -split "`r?`n" | Where-Object { $_.Trim() } | ForEach-Object { $_ | ConvertFrom-Json })
  $names = @($replies[1].result.tools | ForEach-Object { $_.name })
  Test-Ok ($replies.Count -eq 6 -and $names.Count -eq 6 -and $names -notcontains "taskpilot_dispatch" -and $names -notcontains "taskpilot_add") "caller permissions filter tools/list"
  Test-Ok ($replies[2].result.isError -ne $true) "allowed board read succeeds under caller permissions"
  Test-Ok ($replies[3].result.isError -eq $true -and ([string]$replies[3].result.content[0].text) -match "permission denied") "ownTasksOnly blocks updating another agent task"
  Test-Ok ($replies[4].result.isError -ne $true) "ownTasksOnly allows updating own agent task"
  Test-Ok ($replies[5].result.isError -eq $true -and ([string]$replies[5].result.content[0].text) -match "permission denied") "caller cannot use dispatch without permission"
}

Test-Run "Folder browser, backup/restore and history health (native)" {
  $r = New-TempRoot
  [void](New-Item -ItemType Directory -Force -Path (Join-Path $r "Work/Test"))
  Write-TestText (Join-Path $r "Work/Test/hello.txt") "hello"
  [void](Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "add", "-Json", '{"title":"History task","folder":"Test","request":"x"}'))
  $probe = Join-Path $r "probe-native.ps1"
  Write-TestText $probe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
$r = $PSScriptRoot
$f = Get-TaskPilotFolderListing $r "work" ""
$ff = Resolve-TaskPilotFolderFile $r "work" "Test/hello.txt"
$idx = Join-Path $r "System/index.html"; $orig = [System.IO.File]::ReadAllText($idx)
$b = New-TaskPilotBackup $r
$bk = Join-Path $r ("System/Archive/backups/" + $b.name + "/manifest.json")
[System.IO.File]::WriteAllText($idx, "tampered")
$rest = Restore-TaskPilotBackup $r $b.name
$h = Get-TaskPilotHistory $r
Write-Output ("folder=" + (@($f.entries | Where-Object { $_.type -eq "dir" -and $_.name -eq "Test" }).Count))
Write-Output ("nested=" + (@((Get-TaskPilotFolderListing $r "work" "Test").entries | Where-Object { $_.name -eq "hello.txt" }).Count))
Write-Output ("file=" + $ff.Name)
Write-Output ("backup=" + (Test-Path -LiteralPath $bk))
Write-Output ("restored=" + ([System.IO.File]::ReadAllText($idx) -eq $orig))
Write-Output ("safety=" + ([bool]($rest.safetyBackup -like "pre-restore-*")))
Write-Output ("history=" + ([bool]($null -ne $h.health -and @($h.localBackups).Count -ge 1 -and @($h.snapshots).Count -ge 1)))
Write-Output ("metrics=" + ([bool]($null -ne $h.metrics -and $h.metrics.ok -and $null -ne $h.metrics.agents)))
'@
  $res = Invoke-TestScript $probe @()
  Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "folder=1" -and $res.StdOut -match "nested=1" -and $res.StdOut -match "file=hello.txt") "folder browser lists folders and files"
  Test-Ok ($res.StdOut -match "backup=True" -and $res.StdOut -match "restored=True" -and $res.StdOut -match "safety=True") "backup and restore recover the board with safety backup"
  Test-Ok ($res.StdOut -match "history=True") "history exposes health, snapshots and local backups"
  Test-Ok ($res.StdOut -match "metrics=True") "history exposes agent metrics"
}

Test-Run "Board integrity, atomic writes and recovery (native)" {
  $r = New-TempRoot
  $mcp = Join-Path $r "System/scripts/TaskPilot-Mcp.ps1"
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Keep A","folder":"Test","request":"x"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Keep B","folder":"Test","request":"x"}'))
  [void](Invoke-TestScript $mcp @("-Root", $r, "-Command", "update", "-Id", "T1", "-Json", '{"lastProgress":"second save"}'))
  $archPath = Join-Path $r "System/Archive/T1.json"
  $archObj = if (Test-Path -LiteralPath $archPath) { [System.IO.File]::ReadAllText($archPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json } else { $null }
  $t1Now = @(Get-TaskPilotTasks (Read-TaskPilotBoard $r).Data) | Where-Object { $_.id -eq 'T1' } | Select-Object -First 1
  Test-Ok ($null -ne $archObj -and [bool]$t1Now.archivedAt -and $archObj.archivedAt -eq $t1Now.archivedAt -and $archObj.task.lastProgress -eq 'second save') "board write auto-archives task snapshot and sets archivedAt"
  $t1Now.lastProgress = 'third save'
  $at2 = Save-TaskPilotTaskArchive $r $t1Now '2099-01-01 00:00'
  $archObj2 = [System.IO.File]::ReadAllText($archPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  Test-Ok ($at2 -eq '2099-01-01 00:00' -and $t1Now.archivedAt -eq $at2 -and $archObj2.task.lastProgress -eq 'third save') "changed task refreshes archive snapshot"
  $idx = Join-Path $r "System/index.html"
  $before = [System.IO.File]::ReadAllText($idx, [System.Text.Encoding]::UTF8)
  $res = Invoke-TestScript (Join-Path $r "System/scripts/TaskPilot-Mcp.ps1") @("-Root", $r, "-Command", "list")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).count -eq 2) "board accepts valid task JSON"
  [System.IO.File]::WriteAllText($idx, "<!DOCTYPE html><html><body>corrupt", (New-Object System.Text.UTF8Encoding($false)))
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "list")
  Test-Ok ($res.ExitCode -ne 0) "corrupt or truncated board is rejected on read"
  $probe = Join-Path $r "probe-recovery.ps1"
  Write-TestText $probe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
$r = $PSScriptRoot
$dup = '{"nextId":3,"tasks":[{"id":"T1","state":"NEW"},{"id":"T1","state":"NEW"}]}' | ConvertFrom-Json
try { Test-TaskPilotBoardIntegrity $dup | Out-Null; Write-Output "dup=bad" } catch { Write-Output "dup=ok" }
$next = '{"nextId":1,"tasks":[{"id":"T1","state":"NEW"}]}' | ConvertFrom-Json
try { Test-TaskPilotBoardIntegrity $next | Out-Null; Write-Output "next=bad" } catch { Write-Output "next=ok" }
$state = '{"nextId":2,"tasks":[{"id":"T1","state":"BOGUS"}]}' | ConvertFrom-Json
try { Test-TaskPilotBoardIntegrity $state | Out-Null; Write-Output "state=bad" } catch { Write-Output "state=ok" }
$ap = Join-Path $r "atomic-check.txt"
Write-TaskPilotFileAtomic $ap "atomic-content"
$left = @(Get-ChildItem -LiteralPath $r -Filter ".atomic-check*" -Force -ErrorAction SilentlyContinue).Count
Write-Output ("atomic=" + ([bool](([System.IO.File]::ReadAllText($ap) -eq "atomic-content") -and $left -eq 0)))
$rec = Repair-TaskPilotBoardFromSnapshot $r
$b = Read-TaskPilotBoard $r
Write-Output ("recovered=" + ([bool]($rec.ok -and @(Get-TaskPilotTasks $b.Data).Count -eq 2)))
'@
  $pr = Invoke-TestScript $probe @()
  Test-Ok ($pr.ExitCode -eq 0 -and $pr.StdOut -match "dup=ok" -and $pr.StdOut -match "next=ok" -and $pr.StdOut -match "state=ok") "board integrity rejects duplicates, bad nextId and invalid states"
  Test-Ok ($pr.StdOut -match "atomic=True") "atomic file write leaves no temp residue"
  Test-Ok ($pr.StdOut -match "recovered=True") "board can be recovered from latest valid snapshot after corruption"
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "list")
  Test-Ok ($res.ExitCode -eq 0 -and ($res.StdOut | ConvertFrom-Json).count -eq 2) "recovered board is readable by MCP"
  $lockDir = Join-Path $r "System/state"; [void](New-Item -ItemType Directory -Force -Path $lockDir)
  $future = [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) + 300
  Write-TestText (Join-Path $lockDir "board-lock.json") ('{"schema":"taskpilot.board-lock.v1","host":"another-host","expiresAt":' + $future + '}')
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"Blocked by lease","request":"x"}')
  Test-Ok ($res.ExitCode -ne 0 -and ($res.StdErr + $res.StdOut) -match "locked by another writer") "multi-machine lease blocks another writer host"
  Write-TestText (Join-Path $lockDir "board-lock.json") ('{"schema":"taskpilot.board-lock.v1","host":"another-host","expiresAt":' + [int64]([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - 10) + '}')
  $res = Invoke-TestScript $mcp @("-Root", $r, "-Command", "add", "-Json", '{"title":"After expiry","request":"x"}')
  Test-Ok ($res.ExitCode -eq 0) "expired writer lease can be taken over"
}

Test-Run "Portable paths with spaces/apostrophe and tools policy" {
  $spaceRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("TaskPilot Native " + [guid]::NewGuid().ToString("N").Substring(0, 6) + " 'USB ç")
  [void](New-Item -ItemType Directory -Path $spaceRoot -Force)
  foreach ($item in @(Get-ChildItem -LiteralPath $Root -Force)) { if ($item.Name -ne ".git") { Copy-Item -LiteralPath $item.FullName -Destination $spaceRoot -Recurse -Force } }
  [void]$script:Temps.Add($spaceRoot)
  $mcp = Join-Path $spaceRoot "System/scripts/TaskPilot-Mcp.ps1"
  $res = Invoke-TestScript $mcp @("-Root", $spaceRoot, "-Command", "add", "-Json", '{"title":"Spaces","request":"x","folder":"../../escape"}')
  $t = ($res.StdOut | ConvertFrom-Json).task
  Test-Ok ($res.ExitCode -eq 0 -and $t.id -eq "T1" -and $t.folder -eq "escape") "CLI works from path with spaces/apostrophe/accent and sanitizes folder"
  $tools = Join-Path $spaceRoot "System/scripts/Get-TaskPilotTools.ps1"
  $res = Invoke-TestScript $tools @("-Root", $spaceRoot)
  Test-Ok ($res.ExitCode -eq 2 -and ($res.StdErr + $res.StdOut) -match "specify -Tool") "tool helper refuses implicit install (first-use -Tool required)"
  Test-Ok (-not (Test-Path -LiteralPath (Join-Path $spaceRoot "System/Software/mcp.json"))) "tool helper writes no mcp.json without -Tool"
}

Test-Run "DeepSeek tasks pause during peak pricing hours" {
  $r = New-TempRoot
  $probe = Join-Path $r "System/peak-probe.ps1"
  Write-TestText $probe @'
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Core.ps1")
. (Join-Path $PSScriptRoot "System/scripts/TaskPilot-Models.ps1")
$root = $PSScriptRoot
$u = { param($s) [datetime]::SpecifyKind([datetime]::ParseExact($s, "yyyy-MM-dd HH:mm", [System.Globalization.CultureInfo]::InvariantCulture), [System.DateTimeKind]::Utc) }
Write-Output ("winter02=" + (Test-TaskPilotPeakNow $root (& $u "2027-01-04 02:00")))
Write-Output ("winter05=" + (Test-TaskPilotPeakNow $root (& $u "2027-01-04 05:00")))
Write-Output ("winter07=" + (Test-TaskPilotPeakNow $root (& $u "2027-01-04 07:00")))
Write-Output ("winter11=" + (Test-TaskPilotPeakNow $root (& $u "2027-01-04 11:00")))
Write-Output ("summer0230=" + (Test-TaskPilotPeakNow $root (& $u "2027-07-05 02:30")))
Write-Output ("summer11=" + (Test-TaskPilotPeakNow $root (& $u "2027-07-05 11:00")))
Write-Output ("sat02=" + (Test-TaskPilotPeakNow $root (& $u "2027-01-02 02:00")))
$stDir = Join-Path $root "System/state/hermes"; [void](New-Item -ItemType Directory -Force -Path $stDir)
[System.IO.File]::WriteAllText((Join-Path $stDir "opencode_llms.md"), "# t`n## Free`n| Sel | # | Model | ID | Source |`n|---|---|---|---|---|`n| 1 | 1 | DeepSeek Free | deepseek-v4.1-flash-free | zen |`n| 2 | 2 | Gemini | gemini-3.8-flash | google |`n## Go`n| Sel | # | Model | ID | Incluidos | Entrada | Saida |`n|---|---|---|---|---|---|---|`n| 1 | 3 | DeepSeek Flash | deepseek-v4.1-flash | 100 | 0.15 | 0.6 |`n| 2 | 4 | Hy4 | hy4-flash | 100 | 0.07 | 0.28 |`n", (New-Object System.Text.UTF8Encoding($false)))
$mon = & $u "2027-01-04 02:00"
$tPaidDeep = [pscustomobject]@{ id = "T1"; model = "opencode-go/deepseek-v4.1-flash"; modelPolicy = "paid" }
$tPaidOther = [pscustomobject]@{ id = "T2"; model = "opencode-go/hy4-flash"; modelPolicy = "paid" }
$tFreeDefault = [pscustomobject]@{ id = "T3"; model = ""; modelPolicy = "free_daily" }
$tFreeGemini = [pscustomobject]@{ id = "T4"; model = "google/gemini-3.8-flash"; modelPolicy = "free_daily" }
Write-Output ("holdPaidDeep=" + [bool](Get-TaskPilotDeepSeekPeakHold $root $tPaidDeep $mon))
Write-Output ("holdPaidOther=" + [bool](Get-TaskPilotDeepSeekPeakHold $root $tPaidOther $mon))
Write-Output ("holdFreeDefault=" + [bool](Get-TaskPilotDeepSeekPeakHold $root $tFreeDefault $mon))
Write-Output ("holdFreeGemini=" + [bool](Get-TaskPilotDeepSeekPeakHold $root $tFreeGemini $mon))
Write-Output ("offpeak=" + [bool](Get-TaskPilotDeepSeekPeakHold $root $tPaidDeep (& $u "2027-01-04 05:00")))
'@
  $pr = Invoke-TestScript $probe @()
  Test-Ok ($pr.ExitCode -eq 0 -and $pr.StdOut -match "winter02=True" -and $pr.StdOut -match "winter05=False" -and $pr.StdOut -match "winter07=True" -and $pr.StdOut -match "winter11=False" -and $pr.StdOut -match "summer0230=True" -and $pr.StdOut -match "summer11=False" -and $pr.StdOut -match "sat02=False") "DeepSeek peak window matches winter/summer UTC offsets and weekends"
  Test-Ok ($pr.StdOut -match "holdPaidDeep=True" -and $pr.StdOut -match "holdPaidOther=False" -and $pr.StdOut -match "holdFreeDefault=True" -and $pr.StdOut -match "holdFreeGemini=False" -and $pr.StdOut -match "offpeak=False") "DeepSeek tasks pause in peak; other models and off-peak run"
}

Test-Run "Deterministic weekly maintenance writes audit without LLM" {
  $r = New-TempRoot
  $maint = Join-Path $r "System/scripts/Maintain-TaskPilot.ps1"
  $dry = Invoke-TestScript $maint @("-Root", $r, "-DryRun")
  $auditDir = Join-Path $r "System/audits"
  $dryAudits = @(Get-ChildItem -LiteralPath $auditDir -Filter "audit-*.md" -ErrorAction SilentlyContinue)
  Test-Ok ($dry.ExitCode -eq 0 -and $dryAudits.Count -eq 0 -and $dry.StdOut -match "would write System/audits/audit-") "maintenance dry-run plans audit without writing"
  $res = Invoke-TestScript $maint @("-Root", $r)
  $audits = @(Get-ChildItem -LiteralPath $auditDir -Filter "audit-*.md" -ErrorAction SilentlyContinue)
  $auditTxt = if ($audits.Count -gt 0) { [System.IO.File]::ReadAllText($audits[0].FullName, [System.Text.Encoding]::UTF8) } else { "" }
  Test-Ok ($res.ExitCode -eq 0 -and $audits.Count -eq 1 -and $res.StdOut -match "wrote System/audits/audit-") "maintenance writes deterministic audit report"
  Test-Ok ($auditTxt -match "Generated by: System/scripts/Maintain-TaskPilot.ps1 \(deterministic, no LLM\)" -and $auditTxt -match "## Size & organisation" -and $auditTxt -match "## Safe housekeeping actions") "audit report contains metrics and housekeeping sections"
  $st = [System.IO.File]::ReadAllText((Join-Path $r "System/state/maintenance-state.json"), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $idxTxt = if (Test-Path -LiteralPath (Join-Path $auditDir "INDEX.md")) { [System.IO.File]::ReadAllText((Join-Path $auditDir "INDEX.md"), [System.Text.Encoding]::UTF8) } else { "" }
  $execTxt = if (Test-Path -LiteralPath (Join-Path $r "System/logs/execution.md")) { [System.IO.File]::ReadAllText((Join-Path $r "System/logs/execution.md"), [System.Text.Encoding]::UTF8) } else { "" }
  Test-Ok ($st.lastAuditDate -match '^\d{4}-\d{2}-\d{2}$' -and $st.lastAuditWeek -match '^\d{4}-W\d{2}$' -and $st.lastAuditReport -eq ("System/audits/" + $audits[0].Name) -and $idxTxt.Contains($audits[0].Name)) "maintenance updates audit index and state"
  Test-Ok ($execTxt -match "auto audit \d{4}-W\d{2}") "maintenance appends deterministic audit line to execution.md"
}

Test-Run "Log verdict tolerates ANSI colour codes" {
  $probe = Join-Path $Root "System/Temp/verdict-probe.ps1"
  [void](New-Item -ItemType Directory -Force -Path (Split-Path -Parent $probe))
  $esc = [char]27
  Write-TestText $probe @"
. (Join-Path (Split-Path -Parent (Split-Path -Parent `$PSScriptRoot)) 'System/scripts/TaskPilot-Models.ps1')
`$d = Join-Path `$PSScriptRoot 'logs'; [void](New-Item -ItemType Directory -Force -Path `$d)
`$f1 = Join-Path `$d 'ansi.log'
[System.IO.File]::WriteAllText(`$f1, "${esc}[91m${esc}[1mError: ${esc}[0mOpenCode Go is active. Switch to an OpenCode Go model to keep going.`n")
`$v1 = Get-TaskPilotLogVerdict `$f1 'opencode'
`$f2 = Join-Path `$d 'plain.log'
[System.IO.File]::WriteAllText(`$f2, "Error: something broke badly`n")
`$v2 = Get-TaskPilotLogVerdict `$f2 'opencode'
`$f3 = Join-Path `$d 'json-error.log'
[System.IO.File]::WriteAllText(`$f3, '{"type":"error","timestamp":1,"error":{"type":"provider.go-active","message":"Free usage limit reached. Switch to an OpenCode Go model to keep going.","status":429}}' + "`n")
`$v3 = Get-TaskPilotLogVerdict `$f3 'opencode'
Write-Output ('ansi=' + `$v1.Verdict)
Write-Output ('plain=' + `$v2.Verdict)
Write-Output ('json=' + `$v3.Verdict)
"@
  try {
    $res = Invoke-TestScript $probe @()
    Test-Ok ($res.ExitCode -eq 0 -and $res.StdOut -match "ansi=FREE_LIMIT" -and $res.StdOut -match "plain=OK" -and $res.StdOut -match "json=FREE_LIMIT") "free limit verdict detected for ANSI and JSON CLI error lines"
  } finally { [System.IO.File]::Delete($probe) }
}

# ---------- Cleanup and summary ----------
if (-not $KeepTemp) {
  foreach ($d in $script:Temps) { try { if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } } catch { } }
}
Write-Host ""
Write-Host ("NATIVE TESTS: " + $script:Passed + " passed, " + $script:Failed + " failed")
if ($script:Failed -gt 0) {
  foreach ($f in $script:Failures) { Write-Host (" - " + $f) }
  exit 1
}
exit 0
