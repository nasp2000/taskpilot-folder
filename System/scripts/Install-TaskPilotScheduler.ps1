<#
.SYNOPSIS
  Install / update / remove the TaskPilot Windows Task Scheduler tasks (no admin rights).

.DESCRIPTION
  Two per-user tasks are managed here:
    - "TaskPilot-Watch" (default): logon trigger + repetition every <everyMinutes> minutes
      (default: settings.everyMinutes from System/index.html), StartWhenAvailable (catches up after
      sleep/off), runs hidden: powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden
      -File System/scripts/TaskPilot-Watch.ps1 -Once
    - "TaskPilot-Awake" (-Awake): logon trigger, runs hidden forever TaskPilot-Awake.ps1
      (tiny 1px invisible mouse nudge while idle -> PC does not go to sleep / display off).

  No admin rights and no stored password: tasks run only in the user's interactive session
  (needed so the watcher can open/pre-fill Microsoft 365 Copilot and so the mouse nudge works).

  If Task Scheduler refuses to create a task (company policy), it falls back to a hidden
  Startup-folder shortcut (watch runs in loop mode; awake runs the same script).
  System/index.html (through System/scripts/TaskPilot.cmd -> TaskPilot-Bridge.ps1) calls this script
  automatically when you save settings.

.PARAMETER EveryMinutes
  Watcher repetition interval in minutes (15-1440). 0 = read settings.everyMinutes from System/index.html.

.PARAMETER TaskName
  Task Scheduler task name (default TaskPilot-Watch, or TaskPilot-Awake with -Awake).

.PARAMETER Root
  TaskPilot folder (default: two levels above this script).

.PARAMETER Awake
  Manage the keep-awake task (invisible mouse nudge) instead of the watcher task.

.PARAMETER Remove
  Delete the task and its Startup shortcut.

.PARAMETER Status
  Print whether the tasks/shortcuts are installed and exit.

.PARAMETER Startup
  Install the Startup-folder shortcut instead of a Task Scheduler task.

.PARAMETER DryRun
  Print the plan/XML without creating or changing anything (works on Linux/macOS too).

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Install-TaskPilotScheduler.ps1 -DryRun
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Install-TaskPilotScheduler.ps1 -EveryMinutes 20
.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Install-TaskPilotScheduler.ps1 -Awake
#>
[CmdletBinding()]
param(
  [int]$EveryMinutes = 0,
  [string]$TaskName = "",
  [string]$Root = "",
  [switch]$Awake,
  [switch]$Remove,
  [switch]$Status,
  [switch]$Startup,
  [switch]$DryRun,
  [switch]$Web,
  [switch]$NoWeb,
  [switch]$WebOnly,
  [switch]$Runner,
  [switch]$NoRunner,
  [switch]$RunnerOnly,
  [switch]$NoSelfUpdate,
  [int]$WebPort = 8098,
  [string]$WebUser = $env:TASKPILOT_WEB_USER,
  [string]$WebPass = $env:TASKPILOT_WEB_PASS,
  [string]$WebPassHash = $env:TASKPILOT_WEB_PASS_HASH
)

$ErrorActionPreference = "Stop"
if ([string]::IsNullOrWhiteSpace($Root)) {
  $Root = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
}
$Root = (Resolve-Path -LiteralPath $Root).Path
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
$watchScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/TaskPilot-Watch.ps1"))
$awakeScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/TaskPilot-Awake.ps1"))
$runnerVbs = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/Run-Hidden.vbs"))
$webScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/TaskPilot-Web.ps1"))
$updateToolsScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/Update-TaskPilotTools.ps1"))
$updateSelfScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/Update-TaskPilot.ps1"))
$runnerScript = [System.IO.Path]::GetFullPath((Join-Path $Root "System/scripts/TaskPilot-Runner.ps1"))
if ([string]::IsNullOrWhiteSpace($TaskName)) {
  if ($Awake) { $TaskName = "TaskPilot-Awake" } else { $TaskName = "TaskPilot-Watch" }
}
$watchTaskName = "TaskPilot-Watch"
$awakeTaskName = "TaskPilot-Awake"
$startupDir = ""
try { $startupDir = [Environment]::GetFolderPath('Startup') } catch { }
if ([string]::IsNullOrWhiteSpace($startupDir) -and $env:APPDATA) {
  $startupDir = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs\Startup"
}
$startupLnkName = "TaskPilot-Watch.lnk"
if ($Awake) { $startupLnkName = "TaskPilot-Awake.lnk" }
$startupLnk = ""
if ($startupDir) { $startupLnk = Join-Path $startupDir $startupLnkName }
$watchLnk = ""
$awakeLnk = ""
if ($startupDir) {
  $watchLnk = Join-Path $startupDir "TaskPilot-Watch.lnk"
  $awakeLnk = Join-Path $startupDir "TaskPilot-Awake.lnk"
}

function Get-EveryFromIndex {
  $default = 20
  $idx = Join-Path $Root "System/index.html"
  if (-not (Test-Path -LiteralPath $idx)) { return $default }
  try {
    $html = [System.IO.File]::ReadAllText($idx, [System.Text.Encoding]::UTF8)
    $m = [regex]::Match($html, '(?s)<script id="taskpilot-tasks" type="application/json">\s*(.*?)\s*</script>')
    if (-not $m.Success) { return $default }
    $data = $m.Groups[1].Value | ConvertFrom-Json
    if ($data -and $data.settings -and $data.settings.everyMinutes) {
      $v = 0
      if ([int]::TryParse([string]$data.settings.everyMinutes, [ref]$v) -and $v -ge 15 -and $v -le 1440) { return $v }
    }
  } catch { }
  return $default
}

function Quote-ShArg([string]$Value) {
  return "'" + $Value.Replace("'", "'\''") + "'"
}

function Get-LinuxPwshPath {
  if ($env:TASKPILOT_PWSH -and (Test-Path -LiteralPath $env:TASKPILOT_PWSH -PathType Leaf)) { return $env:TASKPILOT_PWSH }
  $local = Join-Path $Root "System/Software/pwsh/pwsh"
  if (Test-Path -LiteralPath $local -PathType Leaf) { return $local }
  $cmd = Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($null -ne $cmd -and $cmd.Source) { return $cmd.Source }
  try {
    $proc = (Get-Process -Id $PID).Path
    if ($proc -and (Test-Path -LiteralPath $proc -PathType Leaf)) { return $proc }
  } catch { }
  throw "pwsh not found: install PowerShell 7 or put a portable pwsh at System/Software/pwsh/pwsh"
}

function Get-CrontabLines {
  $cmd = Get-Command crontab -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($null -eq $cmd) { return $null }
  $out = @()
  $old = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { $out = @(& $cmd.Source -l 2>$null) } finally { $ErrorActionPreference = $old }
  if ($LASTEXITCODE -ne 0) { return @() }
  return @($out | Where-Object { $null -ne $_ } | ForEach-Object { [string]$_ })
}

function Set-CrontabLines([string[]]$Lines) {
  $cmd = Get-Command crontab -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($null -eq $cmd) { throw "crontab command not found (install cron on Linux/Raspberry Pi)" }
  $tmp = [System.IO.Path]::GetTempFileName()
  try {
    $text = ''
    if ($Lines -and $Lines.Count -gt 0) { $text = (($Lines | Where-Object { $_ -ne $null }) -join "`n") + "`n" }
    [System.IO.File]::WriteAllText($tmp, $text, (New-Object System.Text.UTF8Encoding($false)))
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try { $out = & $cmd.Source $tmp 2>&1 | Out-String } finally { $ErrorActionPreference = $old }
    if ($LASTEXITCODE -ne 0) { throw ("crontab failed: " + $out.Trim()) }
  } finally {
    try { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } catch { }
  }
}

function Test-CronInstalled([string]$Name) {
  if ($null -eq (Get-Command crontab -ErrorAction SilentlyContinue)) { return $false }
  $lines = @(Get-CrontabLines)
  if ($null -eq $lines) { return $false }
  $tag = '# taskpilot:' + $Name
  foreach ($l in $lines) { if ($l.Contains($tag)) { return $true } }
  return $false
}

function Remove-CronTask([string]$Name) {
  $lines = @(Get-CrontabLines)
  if ($null -eq $lines) { return $false }
  $tag = '# taskpilot:' + $Name
  $kept = @($lines | Where-Object { -not $_.Contains($tag) })
  if ($kept.Count -eq $lines.Count) { return $false }
  Set-CrontabLines $kept
  return $true
}

function Get-LinuxCronSchedule([int]$Minutes) {
  if ($Minutes -ge 1 -and $Minutes -lt 60 -and (60 % $Minutes) -eq 0) { return ("*/" + $Minutes + " * * * *") }
  if ($Minutes -ge 60 -and ($Minutes % 60) -eq 0) {
    $h = [int]($Minutes / 60)
    if ($h -eq 24) { return "0 0 * * *" }
    if ($h -ge 1 -and $h -lt 24 -and (24 % $h) -eq 0) { return ("0 */" + $h + " * * *") }
  }
  return $null
}

function Install-CronTask([int]$Minutes, [string]$Name) {
  if ($null -eq (Get-Command crontab -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Error = 'crontab command not found (install cron on Linux/Raspberry Pi)' } }
  $pwshPath = Get-LinuxPwshPath
  $existing = @(Get-CrontabLines)
  if ($null -eq $existing) { $existing = @() }
  $tag = '# taskpilot:' + $Name
  $kept = @($existing | Where-Object { $_.Trim().Length -gt 0 -and -not $_.Contains($tag) })
  $bootCmd = (Quote-ShArg $pwshPath) + ' -NoProfile -File ' + (Quote-ShArg $watchScript) + ' -Root ' + (Quote-ShArg $Root) + ' -Once -NoOpen >/dev/null 2>&1 ' + $tag
  $sched = Get-LinuxCronSchedule $Minutes
  $newLines = New-Object System.Collections.Generic.List[string]
  foreach ($l in $kept) { [void]$newLines.Add($l) }
  [void]$newLines.Add('@reboot ' + $bootCmd)
  if ($sched) {
    $periodic = $sched + ' ' + $bootCmd
    $scheduleText = $sched
  } else {
    $helper = Join-Path $Root 'System/scripts/TaskPilot-Watch-Linux.sh'
    if (-not (Test-Path -LiteralPath $helper -PathType Leaf)) { return @{ Ok = $false; Error = 'TaskPilot-Watch-Linux.sh missing' } }
    $periodic = '* * * * * ' + (Quote-ShArg $helper) + ' ' + (Quote-ShArg $Root) + ' ' + $Minutes + ' ' + (Quote-ShArg $Name) + ' >/dev/null 2>&1 ' + $tag
    $scheduleText = ('throttled every ' + $Minutes + ' min via TaskPilot-Watch-Linux.sh')
  }
  [void]$newLines.Add($periodic)
  Set-CrontabLines @($newLines.ToArray())
  return @{ Ok = $true; Schedule = $scheduleText; Command = $periodic; Boot = $bootCmd }
}

function Test-TaskInstalled([string]$Name) {
  if ($onWindows) {
    try {
      $null = & schtasks.exe /Query /TN $Name 2>&1
      return ($LASTEXITCODE -eq 0)
    } catch { return $false }
  }
  if ($Name -eq 'TaskPilot-Awake') { return $false }
  return (Test-CronInstalled $Name)
}

function Get-CurrentUser {
  $name = ""
  try { $name = [System.Security.Principal.WindowsIdentity]::GetCurrent().Name } catch { }
  if ([string]::IsNullOrWhiteSpace($name)) {
    if ($env:USERDOMAIN) { $name = $env:USERDOMAIN + "\" + $env:USERNAME } else { $name = [string]$env:USER }
  }
  return $name
}

function Get-TaskXml([int]$Minutes) {
  $user = [System.Security.SecurityElement]::Escape((Get-CurrentUser))
  $rootX = [System.Security.SecurityElement]::Escape($Root)
  $limit = "PT10M"
  $triggerExtra = ""
  $argsText = ""
  if ($Awake) {
    $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $awakeScript + '"'
    $limit = "PT0S"
  } else {
    $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $watchScript + '" -Once'
    $interval = "PT" + $Minutes + "M"
    $triggerExtra = "`n      <Repetition>`n        <Interval>$interval</Interval>`n        <StopAtDurationEnd>false</StopAtDurationEnd>`n      </Repetition>"
  }
  $argsX = [System.Security.SecurityElement]::Escape($argsText)
  $desc = "TaskPilot watcher: checks the local TaskPilot folder and wakes Microsoft 365 Copilot when tasks/files are ready (no admin)."
  if ($Awake) { $desc = "TaskPilot keep-awake: tiny invisible mouse nudge while idle so the PC does not sleep or turn the display off (no admin)." }
  if ($Awake) {
    $triggerXml = "    <LogonTrigger>`n      <Enabled>true</Enabled>`n      <UserId>$user</UserId>`n    </LogonTrigger>"
  } else {
    # TimeTrigger with StartBoundary = now + interval: Task Scheduler populates NextRunTime and starts the
    # repetition without needing a new logon (LogonTrigger + repetition stayed dormant when registered mid-session).
    $startBoundary = (Get-Date).AddMinutes($Minutes).ToString("yyyy-MM-ddTHH:mm:ss")
    $intervalText = "PT" + $Minutes + "M"
    $triggerXml = "    <TimeTrigger>`n      <Enabled>true</Enabled>`n      <StartBoundary>$startBoundary</StartBoundary>`n      <Repetition>`n        <Interval>$intervalText</Interval>`n        <StopAtDurationEnd>false</StopAtDurationEnd>`n      </Repetition>`n    </TimeTrigger>"
  }
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>$desc</Description>
  </RegistrationInfo>
  <Triggers>
$triggerXml
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>$limit</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$argsX</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}

function Install-StartupShortcut([bool]$WhatIf) {
  if (-not $startupLnk) { Write-Output "Startup=unavailable (no Startup folder)"; return $false }
  if ($Awake) {
    $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $awakeScript + '"'
    $desc = "TaskPilot keep-awake (no admin)"
  } else {
    $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $watchScript + '"'
    $desc = "TaskPilot watcher (no admin)"
  }
  if ($WhatIf -or -not $onWindows) {
    Write-Output ("StartupShortcut=" + $startupLnk)
    Write-Output ("StartupArgs=" + $argsText)
    return $true
  }
  try {
    $ws = New-Object -ComObject WScript.Shell
    $sc = $ws.CreateShortcut($startupLnk)
    $sc.TargetPath = "wscript.exe"
    $sc.Arguments = $argsText
    $sc.WindowStyle = 7
    $sc.Description = $desc
    $sc.Save()
    Write-Output ("StartupShortcut=" + $startupLnk)
    return $true
  } catch {
    Write-Output ("StartupShortcutError=" + $_.Exception.Message)
    return $false
  }
}

function Remove-StartupShortcut([bool]$WhatIf) {
  if (-not $startupLnk -or -not (Test-Path -LiteralPath $startupLnk)) { return }
  if ($WhatIf -or -not $onWindows) { Write-Output ("WouldRemoveStartup=" + $startupLnk); return }
  try { Remove-Item -LiteralPath $startupLnk -Force; Write-Output ("RemovedStartup=" + $startupLnk) } catch { Write-Output ("RemoveStartupError=" + $_.Exception.Message) }
}

# ---------- Status ----------
function Get-WebUnitPath {
  $base = $env:XDG_CONFIG_HOME
  if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $env:HOME ".config" }
  return (Join-Path $base "systemd/user/taskpilot-web.service")
}
function Quote-SystemdArg([string]$Value) {
  $e = $Value.Replace('\', '\\').Replace('"', '\"').Replace('%', '%%')
  if ($Value -match '[\s"]') { return '"' + $e + '"' }
  return $e
}
function Format-SystemdPath([string]$Value) {
  # WorkingDirectory= and EnvironmentFile= take the raw rest of the line (quotes are not stripped).
  return $Value.Replace('%', '%%')
}
function Test-WebInstalled {
  if ($onWindows) {
    try { $null = & schtasks.exe /Query /TN "TaskPilot-Web" 2>&1; return ($LASTEXITCODE -eq 0) } catch { return $false }
  }
  return (Test-Path -LiteralPath (Get-WebUnitPath) -PathType Leaf)
}
function Get-WebTaskXml([string]$AuthUser, [string]$AuthHash) {
  $user = [System.Security.SecurityElement]::Escape((Get-CurrentUser))
  $rootX = [System.Security.SecurityElement]::Escape($Root)
  $desc = "TaskPilot web page: serves System/index.html on the local network with Basic authentication when configured (port $WebPort, no admin)."
  $authArgs = ''
  if (-not [string]::IsNullOrWhiteSpace($AuthHash)) { $authArgs = ' -WebUser "' + $AuthUser + '" -WebPassHash "' + $AuthHash + '"' }
  $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $webScript + '" -Root "' + $Root + '" -Port ' + $WebPort + $authArgs
  $argsX = [System.Security.SecurityElement]::Escape($argsText)
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>$desc</Description></RegistrationInfo>
  <Triggers>
    <BootTrigger><Enabled>true</Enabled><Delay>PT15S</Delay></BootTrigger>
    <LogonTrigger><Enabled>true</Enabled><UserId>$user</UserId></LogonTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$argsX</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}
function Get-WebAuthHash {
  $u = [string]$WebUser
  $p = [string]$WebPass
  $h = [string]$WebPassHash
  if ($u -match '[\r\n"\\]') { throw 'web user must not contain newlines, quotes or backslashes' }
  if ($p -match '[\r\n]') { throw 'web password must not contain newlines' }
  if ([string]::IsNullOrWhiteSpace($h)) {
    if ([string]::IsNullOrWhiteSpace($u) -and [string]::IsNullOrWhiteSpace($p)) { return $null }
    if ([string]::IsNullOrWhiteSpace($u) -or [string]::IsNullOrWhiteSpace($p)) { throw 'web user and password must be set together, or leave both empty for open access' }
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try { $h = ([BitConverter]::ToString($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($u + ':' + $p))).Replace('-', '').ToLowerInvariant()) } finally { $sha.Dispose() }
  } elseif ([string]::IsNullOrWhiteSpace($u)) {
    throw 'web user is required when a password hash is set'
  }
  if ($h -notmatch '^[0-9a-fA-F]{64}$') { throw 'invalid web password hash (expected SHA-256 hex)' }
  return @{ User = $u; Hash = $h.ToLowerInvariant() }
}
function Quote-EnvFileValue([string]$Value) {
  if ($Value -match '[\r\n]') { throw 'env file value must not contain newlines' }
  return '"' + $Value.Replace('\', '\\').Replace('"', '\"') + '"'
}
function Get-WebEnvPath {
  $base = $env:XDG_CONFIG_HOME
  if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $env:HOME '.config' }
  return (Join-Path $base 'taskpilot-web.env')
}
function Install-WebBoot {
  $auth = Get-WebAuthHash
  $authUser = ""; $authHash = ""
  if ($null -ne $auth) { $authUser = [string]$auth.User; $authHash = [string]$auth.Hash }
  if ($onWindows) {
    if (-not (Test-Path -LiteralPath $webScript -PathType Leaf)) { throw "TaskPilot-Web.ps1 missing: $webScript" }
    $xml = Get-WebTaskXml $authUser $authHash
    $tmp = Join-Path $env:TEMP ("taskpilot-web-" + [Guid]::NewGuid().ToString("N") + ".xml")
    [System.IO.File]::WriteAllText($tmp, $xml, [System.Text.Encoding]::Unicode)
    try {
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $null = & schtasks.exe /End /TN "TaskPilot-Web" 2>&1
      $out = & schtasks.exe /Create /TN "TaskPilot-Web" /XML $tmp /F 2>&1 | Out-String
      $code = $LASTEXITCODE
      $ErrorActionPreference = $oldPref
      if ($code -ne 0) { throw ("schtasks /Create TaskPilot-Web failed: " + $out.Trim()) }
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $null = & schtasks.exe /Run /TN "TaskPilot-Web" 2>&1
      $ErrorActionPreference = $oldPref
      return @{ Ok = $true; Mode = 'TaskScheduler'; Detail = ('TaskPilot-Web task (boot + logon, hidden, port ' + $WebPort + ')') }
    } finally {
      Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
  }
  $sc = Get-Command systemctl -ErrorAction SilentlyContinue
  if ($null -eq $sc) { throw "systemctl not found: cannot install the boot web service" }
  if (-not (Test-Path -LiteralPath $webScript -PathType Leaf)) { throw "TaskPilot-Web.ps1 missing: $webScript" }
  $pwshPath = Get-LinuxPwshPath
  $unitPath = Get-WebUnitPath
  $unitDir = [System.IO.Path]::GetDirectoryName($unitPath)
  if (-not (Test-Path -LiteralPath $unitDir)) { [void](New-Item -ItemType Directory -Force -Path $unitDir) }
  $exec = (Quote-SystemdArg $pwshPath) + ' -NoProfile -File ' + (Quote-SystemdArg $webScript) + ' -Root ' + (Quote-SystemdArg $Root) + ' -Port ' + $WebPort
  $envPath = Get-WebEnvPath
  $envText = "# TaskPilot web: open access until user and password are set`n"
  if ($null -ne $auth) { $envText = 'TASKPILOT_WEB_USER=' + (Quote-EnvFileValue $auth.User) + "`n" + 'TASKPILOT_WEB_PASS_HASH=' + (Quote-EnvFileValue $auth.Hash) + "`n" }
  [System.IO.File]::WriteAllText($envPath, $envText, (New-Object System.Text.UTF8Encoding($false)))
  try { & chmod 600 $envPath 2>$null } catch { }
  $unit = @"
[Unit]
Description=TaskPilot web page (System/index.html on the local network; Basic auth when configured)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$(Format-SystemdPath $Root)
EnvironmentFile=$(Format-SystemdPath $envPath)
ExecStart=$exec
Restart=always
RestartSec=3

[Install]
WantedBy=default.target
"@
  [System.IO.File]::WriteAllText($unitPath, ($unit + "`n"), (New-Object System.Text.UTF8Encoding($false)))
  $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  $out1 = & $sc.Source --user daemon-reload 2>&1 | Out-String
  $out2 = & $sc.Source --user enable taskpilot-web.service 2>&1 | Out-String
  $out3 = & $sc.Source --user restart taskpilot-web.service 2>&1 | Out-String
  $code = $LASTEXITCODE
  $ErrorActionPreference = $oldPref
  if ($code -ne 0) { throw ("systemctl --user failed: " + (($out1 + ' ' + $out2 + ' ' + $out3).Trim() -replace '\s+', ' ')) }
  $linger = ""
  $lc = Get-Command loginctl -ErrorAction SilentlyContinue
  if ($null -ne $lc) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $lt = & $lc.Source show-user $env:USER -p Linger --value 2>$null
    if ($null -ne $lt) { $linger = ([string]$lt).Trim() }
    if ($linger -ne 'yes') {
      $null = & $lc.Source enable-linger $env:USER 2>&1
      $lt2 = & $lc.Source show-user $env:USER -p Linger --value 2>$null
      if ($null -ne $lt2) { $linger = ([string]$lt2).Trim() }
    }
    $ErrorActionPreference = $oldPref
  }
  if ($null -eq $linger) { $linger = '' }
  $linger = ([string]$linger).Trim()
  return @{ Ok = $true; Mode = 'systemd'; Unit = $unitPath; Linger = $linger; Detail = ('taskpilot-web.service (enabled, restart on failure, port ' + $WebPort + ', linger=' + $linger + ')') }
}
function Remove-WebBoot {
  if ($onWindows) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & schtasks.exe /End /TN "TaskPilot-Web" 2>&1
    $null = & schtasks.exe /Delete /TN "TaskPilot-Web" /F 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    return ($code -eq 0)
  }
  $unitPath = Get-WebUnitPath
  $existed = Test-Path -LiteralPath $unitPath -PathType Leaf
  $sc = Get-Command systemctl -ErrorAction SilentlyContinue
  if ($null -ne $sc) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & $sc.Source --user disable --now taskpilot-web.service 2>&1
    $ErrorActionPreference = $oldPref
  }
  if ($existed) { Remove-Item -LiteralPath $unitPath -Force -ErrorAction SilentlyContinue }
  $envPathR = Get-WebEnvPath
  if (Test-Path -LiteralPath $envPathR -PathType Leaf) { Remove-Item -LiteralPath $envPathR -Force -ErrorAction SilentlyContinue }
  if ($null -ne $sc) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & $sc.Source --user daemon-reload 2>&1
    $ErrorActionPreference = $oldPref
  }
  return $existed
}

function Get-RunnerUnitPath {
  $base = $env:XDG_CONFIG_HOME
  if ([string]::IsNullOrWhiteSpace($base)) { $base = Join-Path $env:HOME ".config" }
  return (Join-Path $base "systemd/user/taskpilot-runner.service")
}
function Test-RunnerServiceInstalled {
  if ($onWindows) {
    try { $null = & schtasks.exe /Query /TN "TaskPilot-Runner" 2>&1; return ($LASTEXITCODE -eq 0) } catch { return $false }
  }
  return (Test-Path -LiteralPath (Get-RunnerUnitPath) -PathType Leaf)
}
function Get-RunnerTaskXml {
  $user = [System.Security.SecurityElement]::Escape((Get-CurrentUser))
  $desc = "TaskPilot CLI agent runner (OpenCode etc): hidden loop every 60s while logged on."
  $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $runnerScript + '" -Root "' + $Root + '" -Loop -IntervalSeconds 60'
  $argsX = [System.Security.SecurityElement]::Escape($argsText)
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>$desc</Description></RegistrationInfo>
  <Triggers>
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$user</UserId>
    </LogonTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT0S</ExecutionTimeLimit>
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>3</Count>
    </RestartOnFailure>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$argsX</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}
function Install-RunnerService {
  if ($onWindows) {
    if (-not (Test-Path -LiteralPath $runnerScript -PathType Leaf)) { throw "TaskPilot-Runner.ps1 missing: $runnerScript" }
    $xml = Get-RunnerTaskXml
    $tmp = Join-Path $env:TEMP ("taskpilot-runner-" + [Guid]::NewGuid().ToString("N") + ".xml")
    [System.IO.File]::WriteAllText($tmp, $xml, [System.Text.Encoding]::Unicode)
    try {
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $null = & schtasks.exe /End /TN "TaskPilot-Runner" 2>&1
      $out = & schtasks.exe /Create /TN "TaskPilot-Runner" /XML $tmp /F 2>&1 | Out-String
      $code = $LASTEXITCODE
      $ErrorActionPreference = $oldPref
      if ($code -ne 0) { throw ("schtasks /Create TaskPilot-Runner failed: " + $out.Trim()) }
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $null = & schtasks.exe /Run /TN "TaskPilot-Runner" 2>&1
      $ErrorActionPreference = $oldPref
      return @{ Ok = $true; Mode = 'TaskScheduler'; Detail = 'TaskPilot-Runner (hidden loop 60s at logon)' }
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
  }
  $sc = Get-Command systemctl -ErrorAction SilentlyContinue
  if ($null -eq $sc) { throw "systemctl not found: cannot install the runner service" }
  if (-not (Test-Path -LiteralPath $runnerScript -PathType Leaf)) { throw "TaskPilot-Runner.ps1 missing: $runnerScript" }
  $pwshPath = Get-LinuxPwshPath
  $unitPath = Get-RunnerUnitPath
  $unitDir = [System.IO.Path]::GetDirectoryName($unitPath)
  if (-not (Test-Path -LiteralPath $unitDir)) { [void](New-Item -ItemType Directory -Force -Path $unitDir) }
  $exec = (Quote-SystemdArg $pwshPath) + ' -NoProfile -File ' + (Quote-SystemdArg $runnerScript) + ' -Root ' + (Quote-SystemdArg $Root) + ' -Loop -IntervalSeconds 60'
  $unit = @"
[Unit]
Description=TaskPilot CLI agent runner (OpenCode etc, hidden loop 60s)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=$(Format-SystemdPath $Root)
ExecStart=$exec
Restart=always
RestartSec=5

[Install]
WantedBy=default.target
"@
  [System.IO.File]::WriteAllText($unitPath, ($unit + "`n"), (New-Object System.Text.UTF8Encoding($false)))
  $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  $out1 = & $sc.Source --user daemon-reload 2>&1 | Out-String
  $out2 = & $sc.Source --user enable taskpilot-runner.service 2>&1 | Out-String
  $out3 = & $sc.Source --user restart taskpilot-runner.service 2>&1 | Out-String
  $code = $LASTEXITCODE
  $ErrorActionPreference = $oldPref
  if ($code -ne 0) { throw ("systemctl --user failed: " + (($out1 + ' ' + $out2 + ' ' + $out3).Trim() -replace '\s+', ' ')) }
  return @{ Ok = $true; Mode = 'systemd'; Unit = $unitPath; Detail = 'taskpilot-runner.service (enabled, restart on failure, loop 60s)' }
}
function Remove-RunnerService {
  if ($onWindows) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & schtasks.exe /End /TN "TaskPilot-Runner" 2>&1
    $null = & schtasks.exe /Delete /TN "TaskPilot-Runner" /F 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    return ($code -eq 0)
  }
  $unitPath = Get-RunnerUnitPath
  $existed = Test-Path -LiteralPath $unitPath -PathType Leaf
  $sc = Get-Command systemctl -ErrorAction SilentlyContinue
  if ($null -ne $sc) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & $sc.Source --user disable --now taskpilot-runner.service 2>&1
    $ErrorActionPreference = $oldPref
  }
  if ($existed) { Remove-Item -LiteralPath $unitPath -Force -ErrorAction SilentlyContinue }
  if ($null -ne $sc) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & $sc.Source --user daemon-reload 2>&1
    $ErrorActionPreference = $oldPref
  }
  return $existed
}

function Get-NextSunday4am([datetime]$Now) {
  $d = $Now.Date
  $add = (0 - [int]$d.DayOfWeek + 7) % 7
  $cand = $d.AddDays($add).AddHours(4)
  if ($cand -le $Now) { $cand = $cand.AddDays(7) }
  return $cand
}
function Get-ToolsUpdateTaskXml {
  $user = [System.Security.SecurityElement]::Escape((Get-CurrentUser))
  $rootX = [System.Security.SecurityElement]::Escape($Root)
  $desc = "TaskPilot weekly tools update (FreePlots/SolidCraft already in System/Software)."
  $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $updateToolsScript + '" -Root "' + $Root + '"'
  $argsX = [System.Security.SecurityElement]::Escape($argsText)
  $sb = (Get-NextSunday4am (Get-Date)).ToString("yyyy-MM-ddTHH:mm:ss")
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>$desc</Description></RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$sb</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByWeek>
        <WeeksInterval>1</WeeksInterval>
        <DaysOfWeek><Sunday/></DaysOfWeek>
      </ScheduleByWeek>
    </CalendarTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>true</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT30M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$argsX</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}
function Test-ToolsUpdateInstalled {
  if ($onWindows) {
    try { $null = & schtasks.exe /Query /TN "TaskPilot-Tools-Update" 2>&1; return ($LASTEXITCODE -eq 0) } catch { return $false }
  }
  $lines = @(Get-CrontabLines)
  if ($null -eq $lines) { return $false }
  foreach ($l in $lines) { if ($l.Contains('# taskpilot:TaskPilot-Tools-Update')) { return $true } }
  return $false
}
function Install-ToolsUpdateSchedule {
  if ($onWindows) {
    if (-not (Test-Path -LiteralPath $updateToolsScript -PathType Leaf)) { throw "Update-TaskPilotTools.ps1 missing: $updateToolsScript" }
    $xml = Get-ToolsUpdateTaskXml
    $tmp = Join-Path $env:TEMP ("taskpilot-tools-update-" + [Guid]::NewGuid().ToString("N") + ".xml")
    [System.IO.File]::WriteAllText($tmp, $xml, [System.Text.Encoding]::Unicode)
    try {
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $out = & schtasks.exe /Create /TN "TaskPilot-Tools-Update" /XML $tmp /F 2>&1 | Out-String
      $code = $LASTEXITCODE
      $ErrorActionPreference = $oldPref
      if ($code -ne 0) { throw ("schtasks /Create TaskPilot-Tools-Update failed: " + $out.Trim()) }
      return @{ Ok = $true; Mode = 'TaskScheduler' }
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
  }
  if ($null -eq (Get-Command crontab -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Error = 'crontab command not found' } }
  $pwshPath = Get-LinuxPwshPath
  $existing = @(Get-CrontabLines)
  if ($null -eq $existing) { $existing = @() }
  $tag = '# taskpilot:TaskPilot-Tools-Update'
  $kept = @($existing | Where-Object { $_.Trim().Length -gt 0 -and -not $_.Contains($tag) })
  $cmd = '0 4 * * 0 ' + (Quote-ShArg $pwshPath) + ' -NoProfile -File ' + (Quote-ShArg $updateToolsScript) + ' -Root ' + (Quote-ShArg $Root) + ' >/dev/null 2>&1 ' + $tag
  $newLines = New-Object 'System.Collections.Generic.List[string]'
  foreach ($l in $kept) { [void]$newLines.Add($l) }
  [void]$newLines.Add($cmd)
  Set-CrontabLines @($newLines.ToArray())
  return @{ Ok = $true; Mode = 'Cron'; Command = $cmd }
}
function Remove-ToolsUpdateSchedule {
  if ($onWindows) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & schtasks.exe /Delete /TN "TaskPilot-Tools-Update" /F 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    return ($code -eq 0)
  }
  $lines = @(Get-CrontabLines | Where-Object { $null -ne $_ })
  if ($lines.Count -eq 0) { return $false }
  $hits = @($lines | Where-Object { $_.Contains('# taskpilot:TaskPilot-Tools-Update') })
  if ($hits.Count -eq 0) { return $false }
  $kept = @($lines | Where-Object { -not $_.Contains('# taskpilot:TaskPilot-Tools-Update') })
  Set-CrontabLines $kept
  return $true
}

function Get-NextDaily430([datetime]$Now) {
  $cand = $Now.Date.AddHours(4).AddMinutes(30)
  if ($cand -le $Now) { $cand = $cand.AddDays(1) }
  return $cand
}
function Get-SelfUpdateTaskXml {
  $user = [System.Security.SecurityElement]::Escape((Get-CurrentUser))
  $desc = "TaskPilot daily self-update from GitHub (preserves tasks/Work/Done and backups replaced files)."
  $argsText = '//Nologo "' + $runnerVbs + '" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $updateSelfScript + '" -Root "' + $Root + '"'
  $argsX = [System.Security.SecurityElement]::Escape($argsText)
  $sb = (Get-NextDaily430 (Get-Date)).ToString("yyyy-MM-ddTHH:mm:ss")
  return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo><Description>$desc</Description></RegistrationInfo>
  <Triggers>
    <CalendarTrigger>
      <StartBoundary>$sb</StartBoundary>
      <Enabled>true</Enabled>
      <ScheduleByDay>
        <DaysInterval>1</DaysInterval>
      </ScheduleByDay>
    </CalendarTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$user</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>true</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT30M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>wscript.exe</Command>
      <Arguments>$argsX</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}
function Test-SelfUpdateInstalled {
  if ($onWindows) {
    try { $null = & schtasks.exe /Query /TN "TaskPilot-Update" 2>&1; return ($LASTEXITCODE -eq 0) } catch { return $false }
  }
  $lines = @(Get-CrontabLines)
  if ($null -eq $lines) { return $false }
  foreach ($l in $lines) { if ($l.Contains('# taskpilot:TaskPilot-Update')) { return $true } }
  return $false
}
function Install-SelfUpdateSchedule {
  if ($onWindows) {
    if (-not (Test-Path -LiteralPath $updateSelfScript -PathType Leaf)) { throw "Update-TaskPilot.ps1 missing: $updateSelfScript" }
    $xml = Get-SelfUpdateTaskXml
    $tmp = Join-Path $env:TEMP ("taskpilot-self-update-" + [Guid]::NewGuid().ToString("N") + ".xml")
    [System.IO.File]::WriteAllText($tmp, $xml, [System.Text.Encoding]::Unicode)
    try {
      $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
      $out = & schtasks.exe /Create /TN "TaskPilot-Update" /XML $tmp /F 2>&1 | Out-String
      $code = $LASTEXITCODE
      $ErrorActionPreference = $oldPref
      if ($code -ne 0) { throw ("schtasks /Create TaskPilot-Update failed: " + $out.Trim()) }
      return @{ Ok = $true; Mode = 'TaskScheduler' }
    } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
  }
  if ($null -eq (Get-Command crontab -ErrorAction SilentlyContinue)) { return @{ Ok = $false; Error = 'crontab command not found' } }
  $pwshPath = Get-LinuxPwshPath
  $existing = @(Get-CrontabLines)
  if ($null -eq $existing) { $existing = @() }
  $tag = '# taskpilot:TaskPilot-Update'
  $kept = @($existing | Where-Object { $_.Trim().Length -gt 0 -and -not $_.Contains($tag) })
  $cmd = '30 4 * * * ' + (Quote-ShArg $pwshPath) + ' -NoProfile -File ' + (Quote-ShArg $updateSelfScript) + ' -Root ' + (Quote-ShArg $Root) + ' >/dev/null 2>&1 ' + $tag
  $newLines = New-Object 'System.Collections.Generic.List[string]'
  foreach ($l in $kept) { [void]$newLines.Add($l) }
  [void]$newLines.Add($cmd)
  Set-CrontabLines @($newLines.ToArray())
  return @{ Ok = $true; Mode = 'Cron'; Command = $cmd }
}
function Remove-SelfUpdateSchedule {
  if ($onWindows) {
    $oldPref = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $null = & schtasks.exe /Delete /TN "TaskPilot-Update" /F 2>&1
    $code = $LASTEXITCODE
    $ErrorActionPreference = $oldPref
    return ($code -eq 0)
  }
  $lines = @(Get-CrontabLines | Where-Object { $null -ne $_ })
  if ($lines.Count -eq 0) { return $false }
  $hits = @($lines | Where-Object { $_.Contains('# taskpilot:TaskPilot-Update') })
  if ($hits.Count -eq 0) { return $false }
  $kept = @($lines | Where-Object { -not $_.Contains('# taskpilot:TaskPilot-Update') })
  Set-CrontabLines $kept
  return $true
}

if ($Status) {
  Write-Output ("TaskName=" + $TaskName)
  Write-Output ("Installed=" + $(if (Test-TaskInstalled $TaskName) { "true" } else { "false" }))
  Write-Output ("StartupShortcut=" + $(if ($startupLnk -and (Test-Path -LiteralPath $startupLnk)) { "true" } else { "false" }))
  Write-Output ("WatchInstalled=" + $(if (Test-TaskInstalled $watchTaskName) { "true" } else { "false" }))
  Write-Output ("AwakeInstalled=" + $(if (Test-TaskInstalled $awakeTaskName) { "true" } else { "false" }))
  Write-Output ("WatchStartup=" + $(if ($watchLnk -and (Test-Path -LiteralPath $watchLnk)) { "true" } else { "false" }))
  Write-Output ("AwakeStartup=" + $(if ($awakeLnk -and (Test-Path -LiteralPath $awakeLnk)) { "true" } else { "false" }))
  Write-Output ("Windows=" + $(if ($onWindows) { "true" } else { "false" }))
  Write-Output ("Scheduler=" + $(if ($onWindows) { "TaskScheduler" } else { "Cron" }))
  Write-Output ("EveryMinutes=" + (Get-EveryFromIndex))
  Write-Output ("WebInstalled=" + $(if (Test-WebInstalled) { "true" } else { "false" }))
  Write-Output ("WebPort=" + $WebPort)
  Write-Output ("ToolsUpdateInstalled=" + $(if (Test-ToolsUpdateInstalled) { "true" } else { "false" }))
  Write-Output ("SelfUpdateInstalled=" + $(if (Test-SelfUpdateInstalled) { "true" } else { "false" }))
  Write-Output ("RunnerInstalled=" + $(if (Test-RunnerServiceInstalled) { "true" } else { "false" }))
  return
}

# ---------- Remove ----------
if ($NoRunner) {
  if ($DryRun) { Write-Output "WouldRemoveRunner=true"; return }
  try {
    $rr = Remove-RunnerService
    Write-Output ("RunnerRemoved=" + $(if ($rr) { "true" } else { "false" }))
    if (-not $rr) { Write-Output "TaskNotInstalled=TaskPilot-Runner" }
  } catch { Write-Output ("RunnerError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
  return
}
if ($RunnerOnly) {
  if ($DryRun) { Write-Output "WouldInstallRunner=true"; return }
  if (-not $Runner) { Write-Output "RunnerOnly requires -Runner"; $global:LASTEXITCODE = 1; return }
  try {
    $rr = Install-RunnerService
    Write-Output ("RunnerInstalled=true"); Write-Output ("RunnerMode=" + $rr.Mode); Write-Output ("RunnerDetail=" + $rr.Detail)
  } catch { Write-Output ("RunnerError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
  return
}
if ($NoWeb) {
  if ($DryRun) { Write-Output ("WouldRemoveWeb=true"); Write-Output ("WebPort=" + $WebPort); return }
  try {
    $rm = Remove-WebBoot
    Write-Output ("WebRemoved=" + $(if ($rm) { "true" } else { "false" }))
    if (-not $rm) { Write-Output ("TaskNotInstalled=TaskPilot-Web") }
  } catch { Write-Output ("WebError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
  return
}
if ($WebOnly) {
  if ($DryRun) { Write-Output ("WebPort=" + $WebPort); Write-Output "WouldInstallWeb=true"; return }
  if (-not $Web) { Write-Output "WebOnly requires -Web"; $global:LASTEXITCODE = 1; return }
  try {
    $wr = Install-WebBoot
    Write-Output ("WebInstalled=true"); Write-Output ("WebMode=" + $wr.Mode); Write-Output ("WebPort=" + $WebPort); Write-Output ("WebDetail=" + $wr.Detail)
  } catch { Write-Output ("WebError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
  return
}

if ($Remove) {
  if ($onWindows) {
    if (Test-TaskInstalled $TaskName) {
      if ($DryRun) {
        Write-Output ("WouldRemoveTask=" + $TaskName)
      } else {
        try {
          $out = & schtasks.exe /Delete /TN $TaskName /F 2>&1 | Out-String
          if ($LASTEXITCODE -eq 0) { Write-Output ("RemovedTask=" + $TaskName) } else { Write-Output ("RemoveTaskError=" + $out.Trim()) }
        } catch { Write-Output ("RemoveTaskError=" + $_.Exception.Message) }
        try { if (Remove-ToolsUpdateSchedule) { Write-Output "ToolsUpdateRemoved=true" } } catch { }
        try { if (Remove-SelfUpdateSchedule) { Write-Output "SelfUpdateRemoved=true" } } catch { }
      }
    } else {
      Write-Output ("TaskNotInstalled=" + $TaskName)
    }
  } elseif ($DryRun) {
    Write-Output ("WouldRemoveTask=" + $TaskName)
  } elseif ($Awake) {
    Write-Output ("TaskNotInstalled=" + $TaskName)
    Write-Output "Keep-awake is Windows-only; nothing to remove on Linux/Raspberry Pi."
  } else {
    try {
      if (Remove-CronTask $TaskName) {
        Write-Output ("RemovedTask=" + $TaskName)
        Write-Output "Mode=Cron"
      } else {
        Write-Output ("TaskNotInstalled=" + $TaskName)
      }
      try { if (Remove-ToolsUpdateSchedule) { Write-Output "ToolsUpdateRemoved=true" } } catch { }
      try { if (Remove-SelfUpdateSchedule) { Write-Output "SelfUpdateRemoved=true" } } catch { }
    } catch { Write-Output ("RemoveTaskError=" + $_.Exception.Message) }
  }
  if (-not $DryRun) {
    try { if (Remove-RunnerService) { Write-Output "RunnerRemoved=true" } } catch { }
  }
  Remove-StartupShortcut $DryRun.IsPresent
  return
}

# ---------- Resolve interval ----------
if (-not $Awake) {
  if ($EveryMinutes -le 0) { $EveryMinutes = Get-EveryFromIndex }
  if ($EveryMinutes -lt 15 -or $EveryMinutes -gt 1440) {
    Write-Output "EveryMinutes must be between 15 and 1440."
    $global:LASTEXITCODE = 2
    return
  }
}
Write-Output ("TaskName=" + $TaskName)
if (-not $Awake) { Write-Output ("EveryMinutes=" + $EveryMinutes) }
if ($Awake) { Write-Output ("Script=" + $awakeScript) } else { Write-Output ("WatchScript=" + $watchScript) }

# ---------- Startup shortcut mode (Windows only) ----------
if ($Startup) {
  if (-not $onWindows -and -not $DryRun) {
    Write-Output "Startup shortcut is Windows-only; run without -Startup to install the user cron entry on Linux/Raspberry Pi."
    return
  }
  [void](Install-StartupShortcut $DryRun.IsPresent)
  if (-not $DryRun) { Write-Output "TaskPilot shortcut installed in Startup folder (hidden)." }
  return
}

$xml = Get-TaskXml $EveryMinutes

if ($DryRun) {
  Write-Output ("Kind=" + $(if ($Awake) { "awake" } else { "watch" }))
  if (-not $Awake) { Write-Output ("Interval=PT" + $EveryMinutes + "M") }
  Write-Output ("StartupFallback=" + $startupLnk)
  if ($Web) { Write-Output ("WebPort=" + $WebPort); Write-Output "WouldInstallWeb=true" }
  if (-not $Awake) { Write-Output "WouldInstallToolsUpdate=true"; if ($NoSelfUpdate) { Write-Output "WouldRemoveSelfUpdate=true" } else { Write-Output "WouldInstallSelfUpdate=true" } }
  if ($Runner -and -not $Awake) { Write-Output "WouldInstallRunner=true" }
  Write-Output "Would register the task below (no changes made):"
  Write-Output $xml
  return
}

# ---------- Linux / Raspberry Pi: per-user cron (no admin, no Windows Task Scheduler) ----------
if (-not $onWindows) {
  if ($Awake) {
    Write-Output ("Kind=awake")
    Write-Output ("Installed=false")
    Write-Output ("AwakeInstalled=false")
    Write-Output "Keep-awake is Windows-only (SetThreadExecutionState); skipped on Linux/Raspberry Pi. Tip: disable desktop blanking in the OS if needed."
    return
  }
  try {
    $res = Install-CronTask $EveryMinutes $TaskName
    if ($res.Ok) {
      Write-Output ("Kind=watch")
      Write-Output ("Installed=true")
      Write-Output ("Mode=Cron")
      Write-Output ("CronSchedule=" + $res.Schedule)
      Write-Output ("CronCommand=" + $res.Command)
      Write-Output ("CronBootCommand=" + $res.Boot)
      Write-Output ("CronInstalled=true")
      Write-Output ("Watcher command: " + $res.Command)
      try {
        $ur = Install-ToolsUpdateSchedule
        if ($ur.Ok) { Write-Output "ToolsUpdateInstalled=true" } else { Write-Output ("ToolsUpdateError=" + $ur.Error); $global:LASTEXITCODE = 1 }
      } catch { Write-Output ("ToolsUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
      if ($NoSelfUpdate) {
        try {
          $rm = Remove-SelfUpdateSchedule
          Write-Output ("SelfUpdateRemoved=" + $(if ($rm) { "true" } else { "false" }))
        } catch { Write-Output ("SelfUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
      } else {
        try {
          $sr = Install-SelfUpdateSchedule
          if ($sr.Ok) { Write-Output "SelfUpdateInstalled=true" } else { Write-Output ("SelfUpdateError=" + $sr.Error); $global:LASTEXITCODE = 1 }
        } catch { Write-Output ("SelfUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
      }
      if ($Runner) {
        try {
          $rr = Install-RunnerService
          Write-Output ("RunnerInstalled=true"); Write-Output ("RunnerMode=" + $rr.Mode); Write-Output ("RunnerDetail=" + $rr.Detail)
        } catch { Write-Output ("RunnerError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
      }
      if ($Web) {
        try {
          $wr = Install-WebBoot
          Write-Output ("WebInstalled=true"); Write-Output ("WebMode=" + $wr.Mode); Write-Output ("WebPort=" + $WebPort); Write-Output ("WebDetail=" + $wr.Detail)
        } catch { Write-Output ("WebError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
      }
      return
    }
    Write-Output ("Kind=watch")
    Write-Output ("Installed=false")
    Write-Output ("CronError=" + $res.Error)
    Write-Output $res.Error
    $global:LASTEXITCODE = 1
    return
  } catch {
    Write-Output ("Kind=watch")
    Write-Output ("Installed=false")
    Write-Output ("CronError=" + $_.Exception.Message)
    $global:LASTEXITCODE = 1
    return
  }
}

# ---------- Install / update Task Scheduler task (Windows) ----------
$tmpDir = [System.IO.Path]::GetTempPath()
$xmlPath = Join-Path $tmpDir ("taskpilot-task-" + [guid]::NewGuid().ToString("N") + ".xml")
$ok = $false
$errText = ""
try {
  [System.IO.File]::WriteAllText($xmlPath, $xml, [System.Text.Encoding]::Unicode)
  $out = & schtasks.exe /Create /TN $TaskName /XML $xmlPath /F 2>&1 | Out-String
  $ok = ($LASTEXITCODE -eq 0)
  if (-not $ok) { $errText = $out.Trim() }
} catch {
  $errText = $_.Exception.Message
} finally {
  try { if (Test-Path -LiteralPath $xmlPath) { Remove-Item -LiteralPath $xmlPath -Force } } catch { }
}

if ($ok) {
  Write-Output ("Installed=true")
  Write-Output ("Mode=TaskScheduler")
  if ($Awake) { Write-Output "Task Scheduler task '$TaskName' installed (keep-awake at logon, hidden; no admin)." }
  else { Write-Output "Task Scheduler task '$TaskName' installed (first run $EveryMinutes min after install, then every $EveryMinutes min; hidden; no admin)." }
  if (-not $Awake) {
    try {
      $ur = Install-ToolsUpdateSchedule
      if ($ur.Ok) { Write-Output "ToolsUpdateInstalled=true" } else { Write-Output ("ToolsUpdateError=" + $ur.Error); $global:LASTEXITCODE = 1 }
    } catch { Write-Output ("ToolsUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
    if ($NoSelfUpdate) {
      try {
        $rm = Remove-SelfUpdateSchedule
        Write-Output ("SelfUpdateRemoved=" + $(if ($rm) { "true" } else { "false" }))
      } catch { Write-Output ("SelfUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
    } else {
      try {
        $sr = Install-SelfUpdateSchedule
        if ($sr.Ok) { Write-Output "SelfUpdateInstalled=true" } else { Write-Output ("SelfUpdateError=" + $sr.Error); $global:LASTEXITCODE = 1 }
      } catch { Write-Output ("SelfUpdateError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
    }
    if ($Runner) {
      try {
        $rr = Install-RunnerService
        Write-Output ("RunnerInstalled=true"); Write-Output ("RunnerMode=" + $rr.Mode); Write-Output ("RunnerDetail=" + $rr.Detail)
      } catch { Write-Output ("RunnerError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
    }
  }
  if ($Web -and -not $Awake) {
    try {
      $wr = Install-WebBoot
      Write-Output ("WebInstalled=true"); Write-Output ("WebMode=" + $wr.Mode); Write-Output ("WebPort=" + $WebPort); Write-Output ("WebDetail=" + $wr.Detail)
    } catch { Write-Output ("WebError=" + $_.Exception.Message); $global:LASTEXITCODE = 1 }
  }
  return
}

Write-Output ("TaskSchedulerError=" + $errText)
Write-Output "Could not create the Task Scheduler task; falling back to the Startup folder shortcut (hidden)."
$scOk = Install-StartupShortcut $false
if ($scOk) {
  Write-Output ("Installed=true")
  Write-Output "Mode=StartupShortcut"
} else {
  Write-Output ("Installed=false")
  Write-Output "Run the script manually or create a Startup shortcut by hand (see System/automations/WINDOWS_WATCHER.md)."
  $global:LASTEXITCODE = 1
}
