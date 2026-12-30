# Embed System/task_templates.json into index.html (block id="taskpilot-templates").
# Single source: System/task_templates.json. Native Windows PowerShell 5.1, no dependencies.
# Usage: powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\sync_templates.ps1
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$src = Join-Path $root 'System/task_templates.json'
$htmlPath = Join-Path $root 'index.html'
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
  if (-not $am.Success) { [Console]::Error.WriteLine('tasks JSON block not found in index.html'); exit 1 }
  $block = "`n`n<script id=`"taskpilot-templates`" type=`"application/json`">`n" + $body + "`n</script>"
  $text = $text.Substring(0, $am.Index + $am.Length) + $block + $text.Substring($am.Index + $am.Length)
}
$utf8 = New-Object System.Text.UTF8Encoding($false)
[System.IO.File]::WriteAllText($htmlPath, $text, $utf8)
Write-Host ("embedded {0} templates into index.html" -f @($tpl).Count)
