# Embed System/task_templates.json into System/index.html (block id="taskpilot-templates").
# Single source: System/task_templates.json. Native Windows PowerShell 5.1, no dependencies.
# Usage: powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$src = Join-Path $root 'System/task_templates.json'
$htmlPath = Join-Path $root 'System/index.html'
function Get-PropValue { param($Obj, [string]$Name) $p = $Obj.PSObject.Properties[$Name]; if ($null -ne $p) { return $p.Value } return $null }
$tpl = [System.IO.File]::ReadAllText($src, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
if ($null -eq $tpl -or @($tpl).Count -eq 0) { [Console]::Error.WriteLine('task_templates.json must be a non-empty JSON array'); exit 1 }
foreach ($t in @($tpl)) {
  foreach ($k in @('id', 'name', 'type', 'fields', 'sites', 'instructions', 'criteria')) {
    if ($null -eq $t.PSObject.Properties[$k]) {
      [Console]::Error.WriteLine(("template '{0}' missing key '{1}'" -f (Get-PropValue $t 'id'), $k))
      exit 1
    }
  }
}
$text = [System.IO.File]::ReadAllText($htmlPath, [System.Text.Encoding]::UTF8)
$body = (ConvertTo-Json -InputObject @($tpl) -Depth 12).Replace('</', '<\/')
$pattern = '(?s)(<script id="taskpilot-templates" type="application/json">)[\s\S]*?(</script>)'
$m = [regex]::Match($text, $pattern)
if ($m.Success) {
  $newBlock = $m.Groups[1].Value + "`n" + $body + "`n" + $m.Groups[2].Value
  $text = $text.Substring(0, $m.Index) + $newBlock + $text.Substring($m.Index + $m.Length)
} else {
  $am = [regex]::Match($text, '(?s)(<script id="taskpilot-tasks" type="application/json">[\s\S]*?</script>)')
  if (-not $am.Success) { [Console]::Error.WriteLine('tasks JSON block not found in System/index.html'); exit 1 }
  $block = "`n`n<script id=`"taskpilot-templates`" type=`"application/json`">`n" + $body + "`n</script>"
  $text = $text.Substring(0, $am.Index + $am.Length) + $block + $text.Substring($am.Index + $am.Length)
}
# Embed System/agents.json too (block id="taskpilot-agents"): extensible agent registry.
$agentsPath = Join-Path $root 'System/agents.json'
$agents = @()
if (Test-Path -LiteralPath $agentsPath -PathType Leaf) {
  $agentsObj = [System.IO.File]::ReadAllText($agentsPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
  $agents = @($agentsObj.agents)
  if ($agents.Count -eq 0) { [Console]::Error.WriteLine('agents.json must define at least one agent'); exit 1 }
  foreach ($a in $agents) {
    foreach ($k in @('id', 'name', 'kind', 'platforms')) {
      if ($null -eq $a.PSObject.Properties[$k]) { [Console]::Error.WriteLine(("agent missing key '{0}'" -f $k)); exit 1 }
    }
  }
  $abody = (ConvertTo-Json -InputObject $agentsObj -Depth 12).Replace('</', '<\/')
  $apattern = '(?s)(<script id="taskpilot-agents" type="application/json">)[\s\S]*?(</script>)'
  $am2 = [regex]::Match($text, $apattern)
  if ($am2.Success) {
    $anew = $am2.Groups[1].Value + "`n" + $abody + "`n" + $am2.Groups[2].Value
    $text = $text.Substring(0, $am2.Index) + $anew + $text.Substring($am2.Index + $am2.Length)
  } else {
    $tm = [regex]::Match($text, '(?s)(<script id="taskpilot-templates" type="application/json">[\s\S]*?</script>)')
    if (-not $tm.Success) { [Console]::Error.WriteLine('templates JSON block not found in System/index.html'); exit 1 }
    $ablock = "`n`n<script id=`"taskpilot-agents`" type=`"application/json`">`n" + $abody + "`n</script>"
    $text = $text.Substring(0, $tm.Index + $tm.Length) + $ablock + $text.Substring($tm.Index + $tm.Length)
  }
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($htmlPath, $text, $utf8)
Write-Host ("embedded {0} templates and {1} agents into System/index.html" -f @($tpl).Count, @($agents).Count)
