# TaskPilot tool downloader: fetches latest FreePlots / SolidCraft portable builds from official GitHub releases
# for the current OS/architecture into System/Software (no admin). Works on Windows PowerShell 5.1 and PowerShell 7 (Linux/RPi).
param(
  [string[]]$Tool = @(),
  [switch]$Force,
  [switch]$DryRun,
  [switch]$List,
  [string]$Root = ""
)
$ErrorActionPreference = 'Stop'
if (-not $Tool -or $Tool.Count -eq 0) {
  [Console]::Error.WriteLine('ERROR: specify -Tool <FreePlots|SolidCraft|Blender>[,<...>] (tools are installed only on first use, inside System/Software).')
  exit 2
}
if ([string]::IsNullOrWhiteSpace($Root)) { $Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot "../..")) }
$Root = [System.IO.Path]::GetFullPath($Root)
$softDir = Join-Path $Root 'System/Software'
if (-not (Test-Path -LiteralPath $softDir)) { [void](New-Item -ItemType Directory -Force -Path $softDir) }
$onWindows = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
$rawArch = if ($onWindows) { [string]$env:PROCESSOR_ARCHITECTURE } else { [string](& uname -m) }
$arch = 'x64'
if ($rawArch -match '(?i)arm64|aarch64') { $arch = 'arm64' }
elseif ($rawArch -match '(?i)amd64|x86_64|x64') { $arch = 'x64' }
else { $arch = $rawArch.ToLowerInvariant() }
$repos = @{ FreePlots = 'nasp2000/FreePlots'; SolidCraft = 'tangency-labs/solidcraft' }
$githubHeaders = @{ 'User-Agent' = 'TaskPilot-tools' }
if ($env:GITHUB_TOKEN) { $githubHeaders['Authorization'] = 'Bearer ' + $env:GITHUB_TOKEN }
try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }

function Get-LatestRelease([string]$Repo) {
  $uri = 'https://api.github.com/repos/' + $Repo + '/releases/latest'
  return Invoke-RestMethod -Uri $uri -Headers $githubHeaders -UseBasicParsing -TimeoutSec 60
}
function Get-AssetUrl($Asset) { return [string]$Asset.browser_download_url }
function Select-Asset([string]$Name, $Release) {
  $assets = @($Release.assets)
  $patterns = New-Object 'System.Collections.Generic.List[string]'
  if ($Name -eq 'FreePlots') {
    if ($onWindows) { [void]$patterns.Add('(?i)^FreePlots-windows-x86_64\.zip$') }
    elseif ($arch -eq 'arm64') { [void]$patterns.Add('(?i)^FreePlots-(rpi4|linux)-aarch64\.(zip|tar\.gz)$') }
    else { [void]$patterns.Add('(?i)^FreePlots-linux-x86_64\.(zip|tar\.gz)$') }
  } else {
    if ($onWindows) {
      if ($arch -eq 'arm64') { [void]$patterns.Add('(?i)^solidcraft-cli-.*windows-arm64\.zip$') }
      [void]$patterns.Add('(?i)^solidcraft-cli-.*windows-x64\.zip$')
      [void]$patterns.Add('(?i)^solidcraft-.*windows-x64-portable\.zip$')
    } elseif ($arch -eq 'arm64') {
      [void]$patterns.Add('(?i)^solidcraft-cli-.*linux-aarch64\.tar\.gz$')
    } else {
      [void]$patterns.Add('(?i)^solidcraft-cli-.*linux-x86_64\.tar\.gz$')
    }
  }
  foreach ($p in $patterns) {
    $hit = @($assets | Where-Object { ([string]$_.name) -match $p } | Select-Object -First 1)
    if ($hit.Count -gt 0) { return $hit[0] }
  }
  return $null
}
function Select-ChecksumAsset($Release) {
  return @(@($Release.assets) | Where-Object { ([string]$_.name) -match '(?i)^SHA256SUMS(\.txt)?$' } | Select-Object -First 1)[0]
}
function Get-BlenderPlan {
  $index = Invoke-WebRequest -Uri 'https://download.blender.org/release/' -UseBasicParsing -Headers @{ 'User-Agent' = 'TaskPilot-tools' } -TimeoutSec 60
  $dirs = @([regex]::Matches([string]$index.Content, 'href="Blender(\d+)\.(\d+)/"') | ForEach-Object { [pscustomobject]@{ Text = ('Blender' + $_.Groups[1].Value + '.' + $_.Groups[2].Value); Major = [int]$_.Groups[1].Value; Minor = [int]$_.Groups[2].Value } } | Sort-Object Major, Minor -Descending | Select-Object -Unique Text -First 8)
  $platPattern = if ($onWindows) {
    if ($arch -eq 'arm64') { '^blender-(\d+\.\d+\.\d+)-windows-arm64\.zip$' } else { '^blender-(\d+\.\d+\.\d+)-windows-x64\.zip$' }
  } else {
    if ($arch -eq 'arm64') { '^blender-(\d+\.\d+\.\d+)-linux-arm64\.tar\.xz$' } else { '^blender-(\d+\.\d+\.\d+)-linux-x64\.tar\.xz$' }
  }
  foreach ($d in $dirs) {
    $base = 'https://download.blender.org/release/' + $d.Text + '/'
    $listing = Invoke-WebRequest -Uri $base -UseBasicParsing -Headers @{ 'User-Agent' = 'TaskPilot-tools' } -TimeoutSec 60
    $names = @([regex]::Matches([string]$listing.Content, 'href="(blender-[^"]+)"') | ForEach-Object { $_.Groups[1].Value })
    $match = $null; $full = $null
    foreach ($n in $names) {
      $m = [regex]::Match($n, $platPattern)
      if ($m.Success) {
        $cand = [version]$m.Groups[1].Value
        if ($null -eq $match -or $cand -gt $match) { $match = $cand; $full = $m.Groups[1].Value; $assetName = $n }
      }
    }
    if ($null -ne $full) {
      $csName = 'blender-' + $full + '.sha256'
      if ($names -notcontains $csName) { throw ('Blender ' + $full + ': checksum file ' + $csName + ' not found, refusing unverified download') }
      return [pscustomobject]@{
        Version = $full
        Asset = [pscustomobject]@{ name = $assetName; browser_download_url = ($base + $assetName) }
        Checksum = [pscustomobject]@{ name = $csName; browser_download_url = ($base + $csName) }
        ReleasePage = $base
      }
    }
  }
  throw ('Blender: no official portable archive for ' + $(if ($onWindows) { 'Windows' } else { 'Linux' }) + '/' + $arch + ' on download.blender.org (use a system-installed Blender if present)')
}
function Get-ChecksumFromText([string]$Text, [string]$AssetName) {
  $leaf = [System.IO.Path]::GetFileName($AssetName)
  foreach ($line in ($Text -split "`r?`n")) {
    $m = [regex]::Match($line.Trim(), '^([0-9a-fA-F]{64})\s+\*?(.+)$')
    if ($m.Success -and [System.IO.Path]::GetFileName($m.Groups[2].Value.Trim()) -eq $leaf) { return $m.Groups[1].Value.ToLowerInvariant() }
    $m2 = [regex]::Match($line.Trim(), '^SHA256\s*\((.+)\)\s*=\s*([0-9a-fA-F]{64})$')
    if ($m2.Success -and [System.IO.Path]::GetFileName($m2.Groups[1].Value.Trim()) -eq $leaf) { return $m2.Groups[2].Value.ToLowerInvariant() }
  }
  return $null
}
function Get-FileSha256([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant() }
function Download-File([string]$Url, [string]$Dest) {
  Invoke-WebRequest -Uri $Url -OutFile $Dest -UseBasicParsing -Headers @{ 'User-Agent' = 'TaskPilot-tools' } -TimeoutSec 1800
}
function Expand-ToolArchive([string]$Archive, [string]$Dest) {
  [void](New-Item -ItemType Directory -Force -Path $Dest)
  if ($Archive -match '(?i)\.zip$') {
    Expand-Archive -LiteralPath $Archive -DestinationPath $Dest -Force
  } elseif ($Archive -match '(?i)\.(tar\.gz|tgz)$') {
    $tarCmd = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($null -eq $tarCmd) { $tarCmd = Get-Command tar -ErrorAction SilentlyContinue }
    if ($null -eq $tarCmd) { throw 'tar not found (needed to extract .tar.gz)' }
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $out = & $tarCmd.Source -xzf $Archive -C $Dest 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    if ($code -ne 0) { throw ('tar extraction failed: ' + $out.Trim()) }
  } elseif ($Archive -match '(?i)\.tar\.xz$') {
    $tarCmd = Get-Command tar.exe -ErrorAction SilentlyContinue
    if ($null -eq $tarCmd) { $tarCmd = Get-Command tar -ErrorAction SilentlyContinue }
    if ($null -eq $tarCmd) { throw 'tar not found (needed to extract .tar.xz)' }
    $old = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
    $out = & $tarCmd.Source -xJf $Archive -C $Dest 2>&1 | Out-String
    $code = $LASTEXITCODE
    $ErrorActionPreference = $old
    if ($code -ne 0) { throw ('tar extraction failed: ' + $out.Trim()) }
  } else { throw ('unsupported archive type: ' + $Archive) }
}
function Find-ToolExe([string]$Dir, [string]$Name) {
  $files = @(Get-ChildItem -LiteralPath $Dir -Recurse -File -ErrorAction SilentlyContinue)
  if ($Name -eq 'FreePlots') {
    $cands = if ($onWindows) { @('FreePlots.exe', 'freeplots.exe') } else { @('FreePlots', 'freeplots') }
    foreach ($c in $cands) { $f = @($files | Where-Object { $_.Name -ieq $c } | Select-Object -First 1); if ($f.Count -gt 0) { return $f[0].FullName } }
  } elseif ($Name -eq 'SolidCraft') {
    $cands = if ($onWindows) { @('solidcraft-cli.exe', 'solidcraft.exe') } else { @('solidcraft-cli', 'solidcraft') }
    foreach ($c in $cands) { $f = @($files | Where-Object { $_.Name -ieq $c } | Select-Object -First 1); if ($f.Count -gt 0) { return $f[0].FullName } }
  } else {
    $cands = if ($onWindows) { @('blender.exe') } else { @('blender') }
    foreach ($c in $cands) { $f = @($files | Where-Object { $_.Name -ieq $c } | Select-Object -First 1); if ($f.Count -gt 0) { return $f[0].FullName } }
  }
  return $null
}
function Set-Executable([string]$Path) {
  if (-not $onWindows) { try { & chmod +x $Path 2>$null } catch { } }
}
function Get-RelPath([string]$Path) {
  $full = [System.IO.Path]::GetFullPath($Path)
  $rootFull = $Root.TrimEnd('\', '/')
  if ($full.StartsWith($rootFull + [IO.Path]::DirectorySeparatorChar)) { return $full.Substring($rootFull.Length + 1).Replace('\', '/') }
  return $full
}

function Find-SystemTool([string]$Name) {
  $names = if ($Name -eq 'FreePlots') { @('FreePlots', 'FreePlots.exe', 'freeplots', 'freeplots.exe') } elseif ($Name -eq 'SolidCraft') { @('solidcraft-cli', 'solidcraft-cli.exe', 'solidcraft', 'solidcraft.exe') } else { @('blender', 'blender.exe', 'Blender') }
  foreach ($n in $names) {
    $c = Get-Command $n -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $c -and $c.Source -and (Test-Path -LiteralPath $c.Source -PathType Leaf)) {
      if ($onWindows -or $c.Source -notmatch '(?i)\.exe$') { return $c.Source }
    }
  }
  $cands = New-Object 'System.Collections.Generic.List[string]'
  if ($onWindows) {
    foreach ($base in @($env:LOCALAPPDATA, $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
      if (-not $base) { continue }
      if ($Name -eq 'FreePlots') {
        [void]$cands.Add((Join-Path $base 'FreePlots\FreePlots.exe'))
        [void]$cands.Add((Join-Path $base 'FreePlots\freeplots.exe'))
      } elseif ($Name -eq 'SolidCraft') {
        foreach ($nm in @('solidcraft-cli.exe', 'solidcraft.exe')) {
          [void]$cands.Add((Join-Path $base ('SolidCraft\' + $nm)))
          [void]$cands.Add((Join-Path $base ('solidcraft\' + $nm)))
        }
      } else {
        foreach ($bf in @('Program Files\Blender Foundation', 'Program Files (x86)\Blender Foundation')) {
          $rootB = Join-Path $base $bf
          if (Test-Path -LiteralPath $rootB) {
            foreach ($d in @(Get-ChildItem -LiteralPath $rootB -Directory -ErrorAction SilentlyContinue)) {
              [void]$cands.Add((Join-Path $d.FullName 'blender.exe'))
            }
          }
        }
      }
    }
  } else {
    $bins = @('/usr/local/bin', '/usr/bin', '/bin', '/opt/solidcraft/bin', '/opt/FreePlots', '/opt/blender', (Join-Path $HOME '.local/bin'), (Join-Path $HOME '.local/solidcraft/bin'))
    $files = if ($Name -eq 'FreePlots') { @('FreePlots', 'freeplots') } elseif ($Name -eq 'SolidCraft') { @('solidcraft-cli', 'solidcraft') } else { @('blender', 'Blender') }
    foreach ($d in $bins) { foreach ($f in $files) { [void]$cands.Add((Join-Path $d $f)) } }
  }
  foreach ($c in $cands) {
    if (Test-Path -LiteralPath $c -PathType Leaf) {
      $item = Get-Item -LiteralPath $c -ErrorAction SilentlyContinue
      if ($null -ne $item -and $item.LinkType) {
        try { $t = $item.Target; if ($t) { return [string](@($t)[0]) } } catch { }
      }
      return $c
    }
  }
  return $null
}
function Install-Tool([string]$Name) {
  $repo = $repos[$Name]
  $manifestPath = Join-Path $softDir ($Name.ToLowerInvariant() + '.json')
  $existingExe = $null
  if (Test-Path -LiteralPath $manifestPath) {
    try { $mf = Get-Content -Raw -LiteralPath $manifestPath -Encoding UTF8 | ConvertFrom-Json; if ($mf.executable) { $cand = Join-Path $Root ([string]$mf.executable); if (Test-Path -LiteralPath $cand -PathType Leaf) { $existingExe = $cand } } } catch { }
  }
  if ($Name -eq 'FreePlots') {
    $single = if ($onWindows) { Join-Path $softDir 'FreePlots.exe' } else { Join-Path $softDir 'FreePlots' }
    if (Test-Path -LiteralPath $single -PathType Leaf) { $existingExe = $single }
  } elseif ($Name -eq 'Blender') {
    $projDir = Join-Path $softDir 'blender'
    if (-not $existingExe -and (Test-Path -LiteralPath $projDir -PathType Container)) { $existingExe = Find-ToolExe $projDir 'Blender' }
  }
  $sysExe = $null
  if ($Name -eq 'SolidCraft') {
    $projDir = Join-Path $softDir 'solidcraft'
    if (-not $existingExe -and (Test-Path -LiteralPath $projDir -PathType Container)) { $existingExe = Find-ToolExe $projDir 'SolidCraft' }
  }
  if (-not $existingExe) { $sysExe = Find-SystemTool $Name }
  if ($sysExe -and -not $existingExe -and -not $List) {
    Write-Output ($Name + ': already installed on this system at ' + $sysExe + ' (nothing downloaded)')
    return
  }
  if ($existingExe -and -not $Force -and -not $List) {
    Write-Output ($Name + ': already installed in the project at ' + (Get-RelPath $existingExe) + ' (nothing downloaded; use -Force to update the local copy)')
    return
  }
  if ($Name -eq 'Blender') {
    $plan = Get-BlenderPlan
    $tag = [string]$plan.Version
    if ($List) {
      Write-Output ('Blender latest portable ' + $tag + ' from download.blender.org (' + $plan.ReleasePage + ')')
      Write-Output ('  asset=' + $plan.Asset.name + ' checksums=' + $plan.Checksum.name)
      return
    }
    $asset = $plan.Asset
    $csAsset = $plan.Checksum
  } else {
    $release = Get-LatestRelease $repo
    $tag = [string]$release.tag_name
    if ($List) {
      Write-Output ($Name + ' latest ' + $tag + ' (' + $repo + '):')
      foreach ($a in @($release.assets)) { Write-Output ('  ' + $a.name) }
      return
    }
    $asset = Select-Asset $Name $release
    if ($null -ne $asset -and ([string]$asset.name) -notmatch '(?i)\.(zip|tgz|tar\.gz|tar\.xz)$') {
      throw ($Name + ': selected asset is not a portable archive (' + $asset.name + '); refusing installers/non-portable packages')
    }
    if ($null -eq $asset) {
      $names = (@($release.assets) | ForEach-Object { $_.name }) -join ', '
      throw ($Name + ': no matching GitHub release asset for ' + $(if ($onWindows) { 'Windows' } else { 'Linux' }) + '/' + $arch + ' in ' + $tag + '. Assets: ' + $names)
    }
    $csAsset = Select-ChecksumAsset $release
    if ($null -eq $csAsset) { throw ($Name + ': release ' + $tag + ' has no SHA256SUMS checksum asset; refusing unverified download') }
  }
  if ($DryRun) {
    Write-Output ($Name + ': would install latest ' + $tag + ' on ' + $(if ($onWindows) { 'Windows' } else { 'Linux' }) + '/' + $arch)
    Write-Output ('  asset=' + $asset.name + ' sha256=' + $asset.digest + ' url=' + (Get-AssetUrl $asset))
    Write-Output ('  checksums=' + $csAsset.name + ' (' + (Get-AssetUrl $csAsset) + ')')
    if ($existingExe) { Write-Output ('  current=' + (Get-RelPath $existingExe)) }
    return
  }
  $tmpRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('taskpilot-tool-' + [Guid]::NewGuid().ToString('N'))
  [void](New-Item -ItemType Directory -Force -Path $tmpRoot)
  try {
    $archive = Join-Path $tmpRoot ([string]$asset.name)
    $csFile = Join-Path $tmpRoot ([string]$csAsset.name)
    Write-Output ($Name + ': downloading ' + $asset.name + ' (' + $tag + ')')
    Download-File (Get-AssetUrl $asset) $archive
    Download-File (Get-AssetUrl $csAsset) $csFile
    $expected = Get-ChecksumFromText ([System.IO.File]::ReadAllText($csFile, [System.Text.Encoding]::UTF8)) ([string]$asset.name)
    if (-not $expected) { throw ($Name + ': checksum entry for ' + $asset.name + ' not found in ' + $csAsset.name) }
    $actual = Get-FileSha256 $archive
    if ($actual -ne $expected) { throw ($Name + ': SHA-256 mismatch for ' + $asset.name + ' (expected ' + $expected + ', got ' + $actual + ')') }
    $extract = Join-Path $tmpRoot 'extract'
    Expand-ToolArchive $archive $extract
    $exeSrc = Find-ToolExe $extract $Name
    if (-not $exeSrc) { throw ($Name + ': executable not found inside ' + $asset.name) }
    $targetExe = $null
    if ($Name -eq 'FreePlots') {
      $targetExe = if ($onWindows) { Join-Path $softDir 'FreePlots.exe' } else { Join-Path $softDir 'FreePlots' }
      Copy-Item -LiteralPath $exeSrc -Destination $targetExe -Force
      Set-Executable $targetExe
    } else {
      $subName = if ($Name -eq 'Blender') { 'blender' } else { 'solidcraft' }
      $targetDir = Join-Path $softDir $subName
      if (Test-Path -LiteralPath $targetDir) { Remove-Item -LiteralPath $targetDir -Recurse -Force }
      [void](New-Item -ItemType Directory -Force -Path $targetDir)
      Copy-Item -Path (Join-Path $extract '*') -Destination $targetDir -Recurse -Force
      $exeSrcRel = $exeSrc.Substring($extract.Length).TrimStart('\', '/')
      $targetExe = Join-Path $targetDir $exeSrcRel
      if (-not (Test-Path -LiteralPath $targetExe -PathType Leaf)) { throw ($Name + ': installed executable missing at ' + $targetExe) }
      Set-Executable $targetExe
      if ($Name -eq 'SolidCraft') {
        foreach ($f in @(Get-ChildItem -LiteralPath $targetDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Name -in @('solidcraft-cli', 'solidcraft') })) { Set-Executable $f.FullName }
      }
    }
    $relExe = Get-RelPath $targetExe
    $manifest = [ordered]@{ tool = $Name; version = $tag; source = ('https://github.com/' + $repo); asset = $asset.name; sha256 = $actual; executable = $relExe; installedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss') }
    [System.IO.File]::WriteAllText($manifestPath, (ConvertTo-Json -InputObject $manifest -Depth 4), (New-Object System.Text.UTF8Encoding($false)))
    Write-Output ($Name + ' ' + $tag + ' -> ' + $relExe + ' (sha256 ok)')
  } finally {
    try { Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue } catch { }
  }
}

function Get-ToolExecutableForMcp([string]$Name) {
  $mp = Join-Path $softDir ($Name.ToLowerInvariant() + '.json')
  if (Test-Path -LiteralPath $mp) {
    try { $m = Get-Content -Raw -LiteralPath $mp -Encoding UTF8 | ConvertFrom-Json; if ($m.executable) { $p = Join-Path $Root ([string]$m.executable); if (Test-Path -LiteralPath $p -PathType Leaf) { return (Get-RelPath $p) } } } catch { }
  }
  if ($Name -eq 'FreePlots') {
    $p = if ($onWindows) { Join-Path $softDir 'FreePlots.exe' } else { Join-Path $softDir 'FreePlots' }
    if (Test-Path -LiteralPath $p -PathType Leaf) { return (Get-RelPath $p) }
  } elseif ($Name -eq 'Blender') {
    $d = Join-Path $softDir 'blender'
    if (Test-Path -LiteralPath $d -PathType Container) { $e = Find-ToolExe $d 'Blender'; if ($e) { return (Get-RelPath $e) } }
  }
  $sys = Find-SystemTool $Name
  if ($sys) { return (Get-RelPath $sys) }
  return $null
}
function Update-McpConfig {
  $mcp = [ordered]@{}
  function Get-Abs([string]$rel) { if (-not $rel) { return $null }; if ([System.IO.Path]::IsPathRooted($rel)) { return [System.IO.Path]::GetFullPath($rel) }; return [System.IO.Path]::GetFullPath((Join-Path $Root $rel)) }
  # TaskPilot's own board MCP server (always available with the project; no download).
  $tpScript = Join-Path (Join-Path (Join-Path $Root 'System') 'scripts') 'TaskPilot-Mcp.ps1'
  if (Test-Path -LiteralPath $tpScript -PathType Leaf) {
    $runner = $null
    if ($onWindows) {
      $psCmd = Get-Command powershell.exe -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($psCmd -and $psCmd.Source) { $runner = $psCmd.Source } else { $runner = 'powershell.exe' }
      $tpCmd = @($runner, '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $tpScript, '-Root', [System.IO.Path]::GetFullPath($Root), '-Mcp')
    } else {
      if ($env:TASKPILOT_PWSH -and (Test-Path -LiteralPath $env:TASKPILOT_PWSH -PathType Leaf)) { $runner = $env:TASKPILOT_PWSH }
      if (-not $runner) { $candPwsh = Join-Path $HOME '.local/share/taskpilot-pwsh/pwsh'; if (Test-Path -LiteralPath $candPwsh -PathType Leaf) { $runner = $candPwsh } }
      if (-not $runner) { $pwCmd = Get-Command pwsh -ErrorAction SilentlyContinue | Select-Object -First 1; if ($pwCmd -and $pwCmd.Source) { $runner = $pwCmd.Source } }
      if (-not $runner) { try { $runner = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName } catch { $runner = 'pwsh' } }
      if ([string]::IsNullOrWhiteSpace($runner)) { $runner = 'pwsh' }
      $tpCmd = @($runner, '-NoProfile', '-File', $tpScript, '-Root', [System.IO.Path]::GetFullPath($Root), '-Mcp')
    }
    $mcp['taskpilot'] = [ordered]@{ type = 'local'; command = $tpCmd; enabled = $true }
  }
  $fp = Get-Abs (Get-ToolExecutableForMcp 'FreePlots')
  if ($fp) { $mcp['freeplots'] = [ordered]@{ type = 'local'; command = @($fp, '--mcp'); enabled = $true } }
  $sc = Get-Abs (Get-ToolExecutableForMcp 'SolidCraft')
  if ($sc) { $mcp['solidcraft'] = [ordered]@{ type = 'local'; command = @($sc, 'mcp', '--allow-path', [System.IO.Path]::GetFullPath($Root)); enabled = $true } }
  $bmPath = $null
  $bm = Get-Command blender-mcp -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($bm -and $bm.Source) { $bmPath = $bm.Source }
  if (-not $bmPath) {
    $bmCands = if ($onWindows) { @((Join-Path $env:LOCALAPPDATA 'Programs\blender-mcp\blender-mcp.exe')) } else { @((Join-Path $HOME '.local/bin/blender-mcp'), (Join-Path $HOME '.local/share/uv/tools/blender-mcp/bin/blender-mcp')) }
    foreach ($c in $bmCands) { if (Test-Path -LiteralPath $c -PathType Leaf) { $bmPath = $c; break } }
  }
  if ($bmPath) { $mcp['blender'] = [ordered]@{ type = 'local'; command = @([System.IO.Path]::GetFullPath($bmPath)); enabled = $true } }
  $bl = Get-Abs (Get-ToolExecutableForMcp 'Blender')
  $out = [ordered]@{ generatedBy = 'Get-TaskPilotTools.ps1'; generatedAt = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'); mcp = $mcp }
  if ($bl) { $out['blenderCli'] = $bl }
  $cfgPath = Join-Path $softDir 'mcp.json'
  if (-not $DryRun) { [System.IO.File]::WriteAllText($cfgPath, (ConvertTo-Json -InputObject $out -Depth 8), (New-Object System.Text.UTF8Encoding($false))) }
  Write-Output ('MCP config' + $(if ($DryRun) { ' (dry-run preview)' } else { ' -> ' + (Get-RelPath $cfgPath) }) + ': ' + (($mcp.Keys) -join ', '))
  if ($bl) { Write-Output ('Blender CLI ready for headless renders: ' + $bl) }
}

try {
  $toolList = New-Object 'System.Collections.Generic.List[string]'
  foreach ($raw in $Tool) {
    foreach ($part in ([string]$raw -split ',')) {
      $name = $part.Trim()
      if (-not $name) { continue }
      $match = @('FreePlots', 'SolidCraft', 'Blender') | Where-Object { $_ -ieq $name } | Select-Object -First 1
      if (-not $match) { throw ("unknown tool '" + $name + "' (use FreePlots, SolidCraft, Blender)") }
      if (-not $toolList.Contains([string]$match)) { [void]$toolList.Add([string]$match) }
    }
  }
  if ($toolList.Count -eq 0) { $toolList.Add('FreePlots'); $toolList.Add('SolidCraft'); $toolList.Add('Blender') }
  foreach ($t in $toolList) { Install-Tool $t }
  Update-McpConfig
  exit 0
} catch {
  [Console]::Error.WriteLine('ERROR: ' + $_.Exception.Message)
  exit 2
}
