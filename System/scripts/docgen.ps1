# TaskPilot deterministic Office/text template generator + render verifier (native Windows PowerShell 5.1).
# No Python, no external packages: .NET Framework (System.IO.Compression + inline C# helper in docgen_core.cs),
# Windows PowerShell, and the installed Microsoft Office apps (COM via Render-Office.ps1) for rendering.
#
# Actions:
#   learn     read Work/<folder>/Example/<template> and write docgen-spec.json
#   generate  clone the template and replace photos/tokens -> --output
#   verify    structural checks + render example/output + masked pixel diff
#   run       generate in System/Temp/verify/<name>, verify, only then move to --out
#
# Usage (PowerShell-style or --style flags are both accepted):
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\docgen.ps1 learn --example-dir Work\X\Example --spec-out System\instructions\X\docgen-spec.json
#   powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\docgen.ps1 run --spec System\instructions\X\docgen-spec.json --work-dir Work\X --out Done\X\result.pptx
$ErrorActionPreference = 'Stop'
Set-StrictMode -Off

$script:DefaultRoot = (Resolve-Path (Join-Path $PSScriptRoot "../..")).Path
$script:OfficeExts = @('.pptx', '.docx', '.xlsx')
$script:TextExts = @('.txt', '.md', '.csv', '.rtf')
$script:TemplateExts = $script:OfficeExts + $script:TextExts
$script:ImageMime = @{ '.png' = 'image/png'; '.jpg' = 'image/jpeg'; '.jpeg' = 'image/jpeg'; '.gif' = 'image/gif'; '.bmp' = 'image/bmp' }
$script:NS = @{
  p = 'http://schemas.openxmlformats.org/presentationml/2006/main'
  a = 'http://schemas.openxmlformats.org/drawingml/2006/main'
  r = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships'
  w = 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'
  wp = 'http://schemas.openxmlformats.org/drawingml/2006/wordprocessingDrawing'
  pic = 'http://schemas.openxmlformats.org/drawingml/2006/picture'
  x = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main'
}
$script:TokenPattern = '\{\{\s*([A-Za-z0-9_.\- ]+?)\s*\}\}'
$script:TokenRx = New-Object System.Text.RegularExpressions.Regex($script:TokenPattern)
$script:RelImage = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships/image'
$script:XlsxPlainTags = @('oddHeader', 'oddFooter', 'evenHeader', 'evenFooter', 'firstHeader', 'firstFooter')

# ---------- native helper assembly (loaded on first use; pure .NET, no dependencies) ----------
$script:CoreLoaded = $false
function Initialize-Core {
  if ($script:CoreLoaded) { return }
  try { Add-Type -AssemblyName System.IO.Compression -ErrorAction Stop } catch { }
  try { Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop } catch { }
  if (-not ('DocgenZip' -as [type])) {
    $coreText = [System.IO.File]::ReadAllText((Join-Path $PSScriptRoot 'docgen_core.cs'), [System.Text.Encoding]::UTF8)
    if ($PSVersionTable.PSVersion.Major -le 5) {
      $refs = @()
      foreach ($a in [AppDomain]::CurrentDomain.GetAssemblies()) {
        $n = $a.GetName().Name
        if (@('System', 'System.Core', 'System.IO.Compression', 'System.IO.Compression.FileSystem') -contains $n) {
          if ($a.Location) { $refs += $a.Location }
        }
      }
      Add-Type -TypeDefinition $coreText -Language CSharp -ReferencedAssemblies $refs
    } else {
      Add-Type -TypeDefinition $coreText -Language CSharp
    }
  }
  $script:CoreLoaded = $true
}

# ---------- small helpers ----------
function Get-Opt {
  param($Opts, [string]$Key, $Default = $null)
  if ($Opts.ContainsKey($Key)) { return $Opts[$Key] }
  return $Default
}

function Get-Prop {
  param($Obj, [string]$Name, $Default = $null)
  if ($null -eq $Obj) { return $Default }
  if ($Obj -is [System.Collections.IDictionary]) {
    if ($Obj.Contains($Name)) {
      $v = $Obj[$Name]
      if ($null -ne $v) { return $v }
    }
    return $Default
  }
  $p = $Obj.PSObject.Properties[$Name]
  if ($null -eq $p -or $null -eq $p.Value) { return $Default }
  return $p.Value
}

function Test-Prop {
  param($Obj, [string]$Name)
  if ($null -eq $Obj) { return $false }
  if ($Obj -is [System.Collections.IDictionary]) { return $Obj.Contains($Name) }
  return ($null -ne $Obj.PSObject.Properties[$Name])
}

function Write-Utf8NoBom {
  param([string]$Path, [string]$Text)
  $full = [System.IO.Path]::GetFullPath($Path)
  $dir = [System.IO.Path]::GetDirectoryName($full)
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  [System.IO.File]::WriteAllText($full, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

function Write-BytesAtomic {
  param([string]$Path, [byte[]]$Bytes)
  $full = [System.IO.Path]::GetFullPath($Path)
  $dir = [System.IO.Path]::GetDirectoryName($full)
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Force -Path $dir) }
  $tmp = $full + '.tmp'
  [System.IO.File]::WriteAllBytes($tmp, $Bytes)
  if (Test-Path -LiteralPath $full) { [System.IO.File]::Delete($full) }
  [System.IO.File]::Move($tmp, $full)
}

function Read-JsonFile {
  param([string]$Path)
  $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
  try { return ($raw | ConvertFrom-Json) } catch { throw ("invalid JSON {0}: {1}" -f $Path, $_.Exception.Message) }
}

function Get-JsonText {
  param($Object)
  return (ConvertTo-Json -InputObject $Object -Depth 12)
}

function Get-NaturalKey {
  param([string]$Text)
  $low = $Text.ToLowerInvariant()
  return [regex]::Replace($low, '\d+', { param($m) $m.Value.PadLeft(12, '0') })
}

function Sort-Natural {
  param([string[]]$Items)
  if ($null -eq $Items -or $Items.Count -eq 0) { return @() }
  return @($Items | Sort-Object { Get-NaturalKey $_ })
}

function Get-Sha256 {
  param([string]$Path)
  $sha = [System.Security.Cryptography.SHA256]::Create()
  try {
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    return ([BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '').ToLowerInvariant())
  } finally { $sha.Dispose() }
}

function Get-SpecPath {
  param([string]$Path, [string]$Root)
  $full = [System.IO.Path]::GetFullPath($Path)
  $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
  if ($full.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $full.Substring($rootFull.Length + 1).Replace('\', '/')
  }
  return $full
}

function Resolve-RootPath {
  param([string]$Value, [string]$Root)
  if ([System.IO.Path]::IsPathRooted($Value)) { return $Value }
  return (Join-Path $Root $Value)
}


# ---------- text encoding ----------
function Read-TextFile {
  param([string]$Path)
  $b = [System.IO.File]::ReadAllBytes($Path)
  if ($b.Length -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) {
    return @{ Text = [System.Text.Encoding]::UTF8.GetString($b, 3, $b.Length - 3); Encoding = 'utf8bom' }
  }
  if ($b.Length -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) {
    return @{ Text = [System.Text.Encoding]::Unicode.GetString($b, 2, $b.Length - 2); Encoding = 'utf16le' }
  }
  if ($b.Length -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) {
    return @{ Text = [System.Text.Encoding]::BigEndianUnicode.GetString($b, 2, $b.Length - 2); Encoding = 'utf16be' }
  }
  try {
    $strict = New-Object System.Text.UTF8Encoding($false, $true)
    return @{ Text = $strict.GetString($b); Encoding = 'utf8' }
  } catch {
    return @{ Text = [System.Text.Encoding]::GetEncoding(28591).GetString($b); Encoding = 'latin1' }
  }
}

function Convert-TextToBytes {
  param([string]$Text, [string]$Encoding)
  switch ($Encoding) {
    'utf8bom' { $pre = [byte[]](0xEF, 0xBB, 0xBF); $body = [System.Text.Encoding]::UTF8.GetBytes($Text); $all = New-Object byte[] ($pre.Length + $body.Length); [Array]::Copy($pre, 0, $all, 0, $pre.Length); [Array]::Copy($body, 0, $all, $pre.Length, $body.Length); return $all }
    'utf16le' { $pre = [byte[]](0xFF, 0xFE); $body = [System.Text.Encoding]::Unicode.GetBytes($Text); $all = New-Object byte[] ($pre.Length + $body.Length); [Array]::Copy($pre, 0, $all, 0, $pre.Length); [Array]::Copy($body, 0, $all, $pre.Length, $body.Length); return $all }
    'utf16be' { $pre = [byte[]](0xFE, 0xFF); $body = [System.Text.Encoding]::BigEndianUnicode.GetBytes($Text); $all = New-Object byte[] ($pre.Length + $body.Length); [Array]::Copy($pre, 0, $all, 0, $pre.Length); [Array]::Copy($body, 0, $all, $pre.Length, $body.Length); return $all }
    'latin1' { return [System.Text.Encoding]::GetEncoding(28591).GetBytes($Text) }
    default { return [System.Text.Encoding]::UTF8.GetBytes($Text) }
  }
}

# ---------- tokens / xml text ----------
function ConvertTo-XmlEscaped {
  param([string]$Value)
  return $Value.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;')
}

function ConvertTo-InvariantText {
  param($Value)
  if ($Value -is [string]) { return $Value }
  return [Convert]::ToString($Value, [System.Globalization.CultureInfo]::InvariantCulture)
}

function Format-DataValue {
  param($Value, [string]$Key)
  if ($null -eq $Value) { throw ("data.json value for '{0}' is null; give a string/number/bool" -f $Key) }
  if ($Value -is [bool]) { if ($Value) { return 'true' } else { return 'false' } }
  if ($Value -is [string]) { return $Value }
  if ($Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal] -or $Value -is [single]) {
    return [Convert]::ToString($Value, [System.Globalization.CultureInfo]::InvariantCulture)
  }
  throw ("data.json value for '{0}' must be a string/number/bool, not {1}" -f $Key, $Value.GetType().Name)
}

function Test-DataKey {
  param($Data, [string]$Key)
  if ($null -eq $Data) { return $false }
  if ($Data -is [System.Collections.IDictionary]) { return $Data.Contains($Key) }
  return ($null -ne $Data.PSObject.Properties[$Key])
}

function Get-DataValue {
  param($Data, [string]$Key)
  if ($Data -is [System.Collections.IDictionary]) { return $Data[$Key] }
  return $Data.PSObject.Properties[$Key].Value
}

function Replace-Tokens {
  param([string]$Text, $Data, [string]$Source, [bool]$EscapeValues)
  $matches = $script:TokenRx.Matches($Text)
  if ($matches.Count -eq 0) { return @{ Text = $Text; Used = @() } }
  $sb = New-Object System.Text.StringBuilder
  $last = 0
  $used = New-Object 'System.Collections.Generic.List[string]'
  $missing = New-Object 'System.Collections.Generic.List[string]'
  foreach ($m in $matches) {
    [void]$sb.Append($Text.Substring($last, $m.Index - $last))
    $key = $m.Groups[1].Value.Trim()
    if (-not (Test-DataKey $Data $key)) {
      [void]$missing.Add($key)
      [void]$sb.Append($m.Value)
    } else {
      $sv = Format-DataValue (Get-DataValue $Data $key) $key
      if ($EscapeValues) { $sv = ConvertTo-XmlEscaped $sv }
      [void]$sb.Append($sv)
      [void]$used.Add($key)
    }
    $last = $m.Index + $m.Length
  }
  [void]$sb.Append($Text.Substring($last))
  if ($missing.Count -gt 0) {
    $u = (@($missing | Sort-Object -Unique) -join ', ')
    throw ("{0}: missing data.json key(s): {1}" -f $Source, $u)
  }
  return @{ Text = $sb.ToString(); Used = @($used.ToArray()) }
}

function Qual {
  param([string]$Prefix, [string]$Local)
  if ($Prefix) { return ($Prefix + ':' + $Local) }
  return $Local
}

function Get-Prefix {
  param([string]$Xml, [string]$Uri, [bool]$Required = $true)
  $m = [regex]::Match($Xml, 'xmlns:([A-Za-z_][\w.-]*)="' + [regex]::Escape($Uri) + '"')
  if ($m.Success) { return $m.Groups[1].Value }
  if ($Required) { throw ("unexpected Office XML: missing namespace {0}" -f $Uri) }
  return ''
}

function New-XmlDom {
  param([string]$Text)
  $doc = New-Object System.Xml.XmlDocument
  $doc.XmlResolver = $null
  $doc.LoadXml($Text)
  return $doc
}

function New-Ns {
  param($Doc)
  $ns = New-Object System.Xml.XmlNamespaceManager($Doc.NameTable)
  foreach ($k in $script:NS.Keys) { $ns.AddNamespace($k, $script:NS[$k]) }
  return ,$ns
}

function Join-NodeText {
  param($Nodes)
  if ($null -eq $Nodes) { return '' }
  $sb = New-Object System.Text.StringBuilder
  foreach ($n in $Nodes) { [void]$sb.Append($n.InnerText) }
  return $sb.ToString()
}

function Process-GroupedXml {
  param([string]$Xml, [string]$ContainerTag, [string]$TextTag, $Data, [string]$Source)
  $used = New-Object 'System.Collections.Generic.List[string]'
  $cPat = '(?s)<' + [regex]::Escape($ContainerTag) + '(?:\s[^>]*)?>.*?</' + [regex]::Escape($ContainerTag) + '>'
  $tPat = '(<' + [regex]::Escape($TextTag) + '(?:\s[^>]*)?>)(.*?)(</' + [regex]::Escape($TextTag) + '>)'
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  $tRx = New-Object System.Text.RegularExpressions.Regex($tPat, $opt)
  $cRx = New-Object System.Text.RegularExpressions.Regex($cPat, $opt)
  $sb = New-Object System.Text.StringBuilder
  $last = 0
  foreach ($cm in $cRx.Matches($Xml)) {
    [void]$sb.Append($Xml.Substring($last, $cm.Index - $last))
    $block = $cm.Value
    $nodes = $tRx.Matches($block)
    if ($nodes.Count -eq 0) {
      [void]$sb.Append($block)
      $last = $cm.Index + $cm.Length
      continue
    }
    $contents = New-Object 'System.Collections.Generic.List[string]'
    foreach ($n in $nodes) {
      $c = $n.Groups[2].Value
      if ($c.Contains('{{')) {
        $r = Replace-Tokens $c $Data $Source $true
        $c = $r.Text
        foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
      }
      [void]$contents.Add($c)
    }
    $merged = -join $contents
    if ($script:TokenRx.IsMatch($merged) -or $merged.Contains('{{')) {
      $r = Replace-Tokens $merged $Data $Source $true
      foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
      $m2 = $r.Text
      if ($script:TokenRx.IsMatch($m2) -or $m2.Contains('{{')) {
        $snip = $merged.Substring(0, [Math]::Min(80, $merged.Length)).Replace("`n", ' ')
        throw ("{0}: unresolved or malformed placeholder in text: '{1}'" -f $Source, $snip)
      }
      $contents[0] = $m2
      for ($k = 1; $k -lt $contents.Count; $k++) { $contents[$k] = '' }
    }
    $bsb = New-Object System.Text.StringBuilder
    $bpos = 0
    for ($k = 0; $k -lt $nodes.Count; $k++) {
      $n = $nodes[$k]
      $g2 = $n.Groups[2]
      [void]$bsb.Append($block.Substring($bpos, $g2.Index - $bpos))
      [void]$bsb.Append($contents[$k])
      $bpos = $g2.Index + $g2.Length
    }
    [void]$bsb.Append($block.Substring($bpos))
    [void]$sb.Append($bsb.ToString())
    $last = $cm.Index + $cm.Length
  }
  [void]$sb.Append($Xml.Substring($last))
  return @{ Xml = $sb.ToString(); Used = @($used.ToArray()) }
}

function Scan-GroupedTokens {
  param([string]$Xml, [string]$ContainerTag, [string]$TextTag)
  $tokens = New-Object 'System.Collections.Generic.HashSet[string]'
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  $cRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($ContainerTag) + '(?:\s[^>]*)?>.*?</' + [regex]::Escape($ContainerTag) + '>'), $opt)
  $tRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($TextTag) + '(?:\s[^>]*)?>(.*?)</' + [regex]::Escape($TextTag) + '>'), $opt)
  foreach ($cm in $cRx.Matches($Xml)) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($tm in $tRx.Matches($cm.Value)) { [void]$sb.Append($tm.Groups[1].Value) }
    foreach ($m in $script:TokenRx.Matches($sb.ToString())) { [void]$tokens.Add($m.Groups[1].Value.Trim()) }
  }
  return @($tokens)
}

function Process-PlainElements {
  param([string]$Xml, [string[]]$Tags, $Data, [string]$Source)
  $used = New-Object 'System.Collections.Generic.List[string]'
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  foreach ($local in $Tags) {
    $pat = '(<(?:[A-Za-z_][\w.-]*:)?' + [regex]::Escape($local) + '(?:\s[^>]*)?>)(.*?)(</(?:[A-Za-z_][\w.-]*:)?' + [regex]::Escape($local) + '>)'
    $rx = New-Object System.Text.RegularExpressions.Regex($pat, $opt)
    $sb = New-Object System.Text.StringBuilder
    $last = 0
    foreach ($m in $rx.Matches($Xml)) {
      $content = $m.Groups[2].Value
      $repl = $content
      if ($content.Contains('{{')) {
        $r = Replace-Tokens $content $Data $Source $true
        $repl = $r.Text
        foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
        if ($script:TokenRx.IsMatch($repl) -or $repl.Contains('{{')) {
          throw ("{0}: unresolved or malformed placeholder in <{1}>" -f $Source, $local)
        }
      }
      [void]$sb.Append($Xml.Substring($last, $m.Index - $last))
      [void]$sb.Append($m.Groups[1].Value)
      [void]$sb.Append($repl)
      [void]$sb.Append($m.Groups[3].Value)
      $last = $m.Index + $m.Length
    }
    [void]$sb.Append($Xml.Substring($last))
    $Xml = $sb.ToString()
  }
  return @{ Xml = $Xml; Used = @($used.ToArray()) }
}

function Test-TemplateMatch {
  param([string]$Template, [string]$Actual)
  if (-not $script:TokenRx.IsMatch($Template)) { return ($Template -ceq $Actual) }
  $sb = New-Object System.Text.StringBuilder
  $last = 0
  foreach ($m in $script:TokenRx.Matches($Template)) {
    [void]$sb.Append([regex]::Escape($Template.Substring($last, $m.Index - $last)))
    [void]$sb.Append('.*')
    $last = $m.Index + $m.Length
  }
  [void]$sb.Append([regex]::Escape($Template.Substring($last)))
  $pat = '\A(?:' + $sb.ToString() + ')\z'
  return [regex]::IsMatch($Actual, $pat, [System.Text.RegularExpressions.RegexOptions]::Singleline)
}

# ---------- images / crops / relationships ----------
function Get-ImageInfo {
  param([string]$Path)
  Initialize-Core
  $ext = [System.IO.Path]::GetExtension($Path).ToLowerInvariant()
  if (-not $script:ImageMime.ContainsKey($ext)) {
    throw ("unsupported image type {0} (use png/jpg/jpeg/gif/bmp): {1}" -f $ext, $Path)
  }
  $sz = [DocgenImage]::Size($Path)
  if ($sz[0] -le 0 -or $sz[1] -le 0) { throw ("could not read image dimensions: {0}" -f $Path) }
  return @{ name = ''; path = $Path; width = [int]$sz[0]; height = [int]$sz[1]; ext = $ext; mime = $script:ImageMime[$ext] }
}

function Get-Crop {
  param([int]$ImgW, [int]$ImgH, [int]$FrameW, [int]$FrameH)
  if ($FrameW -le 0 -or $FrameH -le 0) { return @(0, 0, 0, 0) }
  $ia = $ImgW / [double]$ImgH
  $fa = $FrameW / [double]$FrameH
  if ([Math]::Abs($ia - $fa) -lt 1e-6) { return @(0, 0, 0, 0) }
  if ($ia -gt $fa) {
    $c = [int][Math]::Round((1.0 - $fa / $ia) / 2.0 * 100000.0)
    return @($c, 0, $c, 0)
  }
  $c = [int][Math]::Round((1.0 - $ia / $fa) / 2.0 * 100000.0)
  return @(0, $c, 0, $c)
}

function Get-SrcRectXml {
  param([string]$APrefix, [int[]]$Crop)
  $attrs = ''
  $names = @('l', 't', 'r', 'b')
  for ($i = 0; $i -lt 4; $i++) {
    if ($Crop[$i] -ne 0) { $attrs += (' {0}="{1}"' -f $names[$i], $Crop[$i]) }
  }
  if (-not $attrs) { return '' }
  return ('<{0}:srcRect{1}/>' -f $APrefix, $attrs)
}

function Get-NextRid {
  param([string]$RelsText)
  $max = 0
  foreach ($m in [regex]::Matches($RelsText, '\bId="rId(\d+)"')) {
    $n = [int]$m.Groups[1].Value
    if ($n -gt $max) { $max = $n }
  }
  $n = $max + 1
  while ($RelsText.Contains('Id="rId' + $n + '"')) { $n++ }
  return ('rId{0}' -f $n)
}

function Add-ImageRelationship {
  param([string]$RelsText, [string]$Rid, [string]$Target)
  if (-not $RelsText.Contains('</Relationships>')) { throw 'rels file has no closing Relationships tag' }
  $rel = '<Relationship Id="{0}" Type="{1}" Target="{2}"/>' -f $Rid, $script:RelImage, $Target
  return $RelsText.Replace('</Relationships>', $rel + '</Relationships>')
}

function Ensure-ContentType {
  param([string]$Ct, [string]$Ext, [string]$Mime)
  $extNoDot = $Ext.TrimStart('.').ToLowerInvariant()
  if ([regex]::IsMatch($Ct, '<Default\b[^>]*\bExtension="' + [regex]::Escape($extNoDot) + '"', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) { return $Ct }
  if (-not $Ct.Contains('</Types>')) { throw '[Content_Types].xml has no closing Types tag' }
  $d = '<Default Extension="{0}" ContentType="{1}"/></Types>' -f $extNoDot, $Mime
  return $Ct.Replace('</Types>', $d)
}

function Get-UniqueMediaName {
  param($Entries, [string]$Prefix, [string]$Ext)
  $n = 1
  while ($true) {
    $base = '{0}_{1}' -f $Prefix, $n
    $cand = $base + $Ext
    $conflict = $Entries.ContainsKey($cand)
    if (-not $conflict) {
      foreach ($k in $Entries.Keys) {
        $dot = $k.LastIndexOf('.')
        $slash = $k.LastIndexOf('/')
        if ($dot -gt $slash) { $stem = $k.Substring(0, $dot) } else { $stem = $k }
        if ($stem -eq $base) { $conflict = $true; break }
      }
    }
    if (-not $conflict) { return $cand }
    $n++
  }
}

function Collect-Photos {
  param([string]$WorkDir)
  $workFull = (Resolve-Path -LiteralPath $WorkDir).Path
  $found = New-Object 'System.Collections.Generic.List[object]'
  $files = @(Get-ChildItem -LiteralPath $workFull -Recurse -File -Force -ErrorAction SilentlyContinue)
  foreach ($f in $files) {
    $rel = $f.FullName.Substring($workFull.Length + 1).Replace('\', '/')
    $parts = $rel.Split('/')
    $bad = $false
    for ($i = 0; $i -lt $parts.Length; $i++) {
      if ($parts[$i].StartsWith('.')) { $bad = $true; break }
      if ($i -lt $parts.Length - 1 -and $parts[$i] -ieq 'Example') { $bad = $true; break }
    }
    if ($bad) { continue }
    if ($f.Name.StartsWith('~$')) { continue }
    $ext = $f.Extension.ToLowerInvariant()
    if ($script:ImageMime.ContainsKey($ext)) { [void]$found.Add([ordered]@{ Rel = $rel; Full = $f.FullName }) }
  }
  return @($found | Sort-Object { Get-NaturalKey $_.Rel })
}

# ---------- PPTX ----------
function Get-SlideParts {
  param($Entries)
  $list = New-Object 'System.Collections.Generic.List[object]'
  foreach ($name in $Entries.Keys) {
    if ($name -match '^ppt/slides/slide(\d+)\.xml$') {
      [void]$list.Add([ordered]@{ Num = [int]$Matches[1]; Name = $name })
    }
  }
  return @($list | Sort-Object { $_.Num })
}

function Get-SlideSize {
  param($Entries)
  if (-not $Entries.ContainsKey('ppt/presentation.xml')) { throw 'ppt/presentation.xml missing' }
  $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries['ppt/presentation.xml']))
  $ns = New-Ns $doc
  $sz = $doc.SelectSingleNode('//p:sldSz', $ns)
  if ($null -eq $sz) { throw 'ppt/presentation.xml has no p:sldSz' }
  return @([int]$sz.GetAttribute('cx'), [int]$sz.GetAttribute('cy'))
}

function Get-PptxPics {
  param([byte[]]$Bytes)
  $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Bytes))
  $ns = New-Ns $doc
  $pics = New-Object 'System.Collections.Generic.List[object]'
  foreach ($pic in $doc.SelectNodes('//p:pic', $ns)) {
    $nv = $pic.SelectSingleNode('./p:nvPicPr/p:cNvPr', $ns)
    $xfrm = $pic.SelectSingleNode('./p:spPr/a:xfrm', $ns)
    $off = $null; $ext = $null
    if ($null -ne $xfrm) {
      $off = $xfrm.SelectSingleNode('./a:off', $ns)
      $ext = $xfrm.SelectSingleNode('./a:ext', $ns)
    }
    $blip = $pic.SelectSingleNode('./p:blipFill/a:blip', $ns)
    $rid = ''
    if ($null -ne $blip) { $rid = $blip.GetAttribute('embed', $script:NS.r) }
    $name = ''; $sid = ''
    if ($null -ne $nv) { $name = $nv.GetAttribute('name'); $sid = $nv.GetAttribute('id') }
    $l = 0; $t = 0; $w = 0; $h = 0
    if ($null -ne $off) { $l = [int]$off.GetAttribute('x'); $t = [int]$off.GetAttribute('y') }
    if ($null -ne $ext) { $w = [int]$ext.GetAttribute('cx'); $h = [int]$ext.GetAttribute('cy') }
    [void]$pics.Add(@{ name = $name; shapeId = $sid; left = $l; top = $t; width = $w; height = $h; rId = $rid })
  }
  return @($pics.ToArray())
}

function Get-PptxShapeBox {
  param($El, $Ns)
  $tag = $El.LocalName
  if ($tag -eq 'graphicFrame') { $xfrm = $El.SelectSingleNode('./p:xfrm', $Ns) }
  elseif ($tag -eq 'grpSp') { $xfrm = $El.SelectSingleNode('./p:grpSpPr/a:xfrm', $Ns) }
  else { $xfrm = $El.SelectSingleNode('./p:spPr/a:xfrm', $Ns) }
  if ($null -eq $xfrm) { return $null }
  $off = $xfrm.SelectSingleNode('./a:off', $Ns)
  $ext = $xfrm.SelectSingleNode('./a:ext', $Ns)
  if ($null -eq $off -or $null -eq $ext) { return $null }
  return @{ left = [int]$off.GetAttribute('x'); top = [int]$off.GetAttribute('y'); width = [int]$ext.GetAttribute('cx'); height = [int]$ext.GetAttribute('cy') }
}

function Get-PptxScanTokens {
  param($Entries)
  $tokens = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($sp in @(Get-SlideParts $Entries)) {
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$sp.Name])
    $aPfx = Get-Prefix $xml $script:NS.a $false
    foreach ($t in @(Scan-GroupedTokens $xml (Qual $aPfx 'p') (Qual $aPfx 't'))) { [void]$tokens.Add([string]$t) }
    foreach ($m in $script:TokenRx.Matches($xml)) { [void]$tokens.Add($m.Groups[1].Value.Trim()) }
  }
  return @($tokens)
}

function Get-PptxTokenBoxes {
  param($Entries)
  $boxes = New-Object 'System.Collections.Generic.List[object]'
  foreach ($sp in @(Get-SlideParts $Entries)) {
    $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries[$sp.Name]))
    $ns = New-Ns $doc
    $tree = $doc.SelectSingleNode('//p:cSld/p:spTree', $ns)
    if ($null -eq $tree) { continue }
    foreach ($child in $tree.ChildNodes) {
      if ($child.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
      $tag = $child.LocalName
      if (@('sp', 'graphicFrame', 'pic', 'grpSp') -notcontains $tag) { continue }
      $merged = Join-NodeText ($child.SelectNodes('.//a:t', $ns))
      if (-not $script:TokenRx.IsMatch($merged)) { continue }
      $box = Get-PptxShapeBox $child $ns
      if ($null -eq $box) { continue }
      [void]$boxes.Add([ordered]@{ slide = $sp.Num; left = $box.left; top = $box.top; width = $box.width; height = $box.height })
    }
  }
  return @($boxes.ToArray())
}

function Add-PptxShapes {
  param($El, $Ns, $List)
  $tag = $El.LocalName
  if ($tag -eq 'grpSp') {
    foreach ($c in $El.ChildNodes) {
      if ($c.NodeType -eq [System.Xml.XmlNodeType]::Element) { Add-PptxShapes $c $Ns $List }
    }
    return
  }
  if (@('sp', 'pic', 'graphicFrame', 'cxnSp') -notcontains $tag) { return }
  $nv = $El.SelectSingleNode('.//p:cNvPr', $Ns)
  $name = ''
  if ($null -ne $nv) { $name = $nv.GetAttribute('name') }
  $text = Join-NodeText ($El.SelectNodes('.//a:t', $Ns))
  $box = Get-PptxShapeBox $El $Ns
  $item = [ordered]@{ tag = $tag; name = $name; text = $text; x = $null; y = $null; cx = $null; cy = $null }
  if ($null -ne $box) { $item['x'] = $box.left; $item['y'] = $box.top; $item['cx'] = $box.width; $item['cy'] = $box.height }
  [void]$List.Add($item)
}

function Get-PptxStructure {
  param($Entries)
  $size = Get-SlideSize $Entries
  $slides = New-Object 'System.Collections.Generic.List[object]'
  foreach ($sp in @(Get-SlideParts $Entries)) {
    $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries[$sp.Name]))
    $ns = New-Ns $doc
    $shapes = New-Object 'System.Collections.Generic.List[object]'
    $tree = $doc.SelectSingleNode('//p:cSld/p:spTree', $ns)
    if ($null -ne $tree) {
      foreach ($child in $tree.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) { Add-PptxShapes $child $ns $shapes }
      }
    }
    [void]$slides.Add([ordered]@{ slide = $sp.Num; shapes = @($shapes.ToArray()) })
  }
  return [ordered]@{ slideWidth = $size[0]; slideHeight = $size[1]; slides = @($slides.ToArray()) }
}

function Compare-Pptx {
  param($A, $B)
  $diffs = New-Object 'System.Collections.Generic.List[string]'
  if ($A['slideWidth'] -ne $B['slideWidth'] -or $A['slideHeight'] -ne $B['slideHeight']) {
    [void]$diffs.Add(('slide size {0}x{1} != {2}x{3}' -f $A['slideWidth'], $A['slideHeight'], $B['slideWidth'], $B['slideHeight']))
  }
  $as = @($A['slides']); $bs = @($B['slides'])
  if ($as.Count -ne $bs.Count) { [void]$diffs.Add(('slide count {0} != {1}' -f $as.Count, $bs.Count)) }
  $n = [Math]::Min($as.Count, $bs.Count)
  for ($i = 0; $i -lt $n; $i++) {
    $sa = $as[$i]; $sb = $bs[$i]
    $sha = @($sa['shapes']); $shb = @($sb['shapes'])
    if ($sha.Count -ne $shb.Count) {
      [void]$diffs.Add(('slide {0} shape count {1} != {2}' -f $sa['slide'], $sha.Count, $shb.Count))
      continue
    }
    for ($j = 0; $j -lt $sha.Count; $j++) {
      $xa = $sha[$j]; $xb = $shb[$j]
      $ga = @($xa['tag'], $xa['name'], $xa['x'], $xa['y'], $xa['cx'], $xa['cy'])
      $gb = @($xb['tag'], $xb['name'], $xb['x'], $xb['y'], $xb['cx'], $xb['cy'])
      $same = $true
      for ($g = 0; $g -lt 6; $g++) { if ($ga[$g] -ne $gb[$g]) { $same = $false; break } }
      if (-not $same) {
        [void]$diffs.Add(('slide {0} shape {1} geometry differs: {2} != {3}' -f $sa['slide'], ($j + 1), ($ga -join ','), ($gb -join ',')))
      } elseif (-not (Test-TemplateMatch ([string]$xa['text']) ([string]$xb['text']))) {
        $ta = ([string]$xa['text']); $tb = ([string]$xb['text'])
        if ($ta.Length -gt 80) { $ta = $ta.Substring(0, 80) }
        if ($tb.Length -gt 80) { $tb = $tb.Substring(0, 80) }
        [void]$diffs.Add(("slide {0} shape {1} text differs: '{2}' != '{3}'" -f $sa['slide'], ($j + 1), $ta, $tb))
      }
    }
  }
  return @($diffs.ToArray())
}

function Get-PptxLearn {
  param($Entries)
  $tokens = @(Get-PptxScanTokens $Entries | Sort-Object)
  $slots = New-Object 'System.Collections.Generic.List[object]'
  foreach ($sp in @(Get-SlideParts $Entries)) {
    $idx = 0
    foreach ($pic in @(Get-PptxPics $Entries[$sp.Name])) {
      $idx++
      [void]$slots.Add([ordered]@{
        slide = $sp.Num; index = $idx; shape = $pic.name; shapeId = $pic.shapeId; replace = $true; photo = '';
        bboxEmu = [ordered]@{ left = $pic.left; top = $pic.top; width = $pic.width; height = $pic.height }
      })
    }
  }
  $tb = @(Get-PptxTokenBoxes $Entries)
  return @{ tokens = @($tokens); slots = @($slots.ToArray()); tokenBoxes = @($tb) }
}

function Replace-PptxPicBlock {
  param([string]$Xml, [int]$PicIndex, [string]$NewRid, [int[]]$Crop)
  $pPfx = Get-Prefix $Xml $script:NS.p $false; if (-not $pPfx) { $pPfx = 'p' }
  $aPfx = Get-Prefix $Xml $script:NS.a $false; if (-not $aPfx) { $aPfx = 'a' }
  $rPfx = Get-Prefix $Xml $script:NS.r $false; if (-not $rPfx) { $rPfx = 'r' }
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  $picRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($pPfx) + ':pic(?:\s[^>]*)?>.*?</' + [regex]::Escape($pPfx) + ':pic>'), $opt)
  $blocks = $picRx.Matches($Xml)
  if ($PicIndex -lt 1 -or $PicIndex -gt $blocks.Count) {
    throw ("slide picture index {0} out of range ({1} found)" -f $PicIndex, $blocks.Count)
  }
  $m = $blocks[$PicIndex - 1]
  $block = $m.Value
  $srcRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($aPfx) + ':srcRect\b[^>]*?/>|<' + [regex]::Escape($aPfx) + ':srcRect\b[^>]*>\s*</' + [regex]::Escape($aPfx) + ':srcRect>'), $opt)
  $block = $srcRx.Replace($block, '', 1)
  $blipRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($aPfx) + ':blip\b[^>]*?/>|<' + [regex]::Escape($aPfx) + ':blip\b[^>]*>.*?</' + [regex]::Escape($aPfx) + ':blip>'), $opt)
  $bm = $blipRx.Match($block)
  if (-not $bm.Success) { throw ("picture {0} has no blip element" -f $PicIndex) }
  $blip = $bm.Value
  $embedRx = New-Object System.Text.RegularExpressions.Regex(('\b' + [regex]::Escape($rPfx) + ':embed="[^"]*"'))
  if (-not $embedRx.IsMatch($blip)) { throw ("picture {0} has no r:embed attribute" -f $PicIndex) }
  $newBlip = $embedRx.Replace($blip, ($rPfx + ':embed="' + $NewRid + '"'), 1)
  $src = Get-SrcRectXml $aPfx $Crop
  $newBlock = $block.Substring(0, $bm.Index) + $newBlip + $src + $block.Substring($bm.Index + $bm.Length)
  return $Xml.Substring(0, $m.Index) + $newBlock + $Xml.Substring($m.Index + $m.Length)
}

function Invoke-PptxGenerate {
  param($Entries, $Spec, $Photos, $Data)
  $used = New-Object 'System.Collections.Generic.List[string]'
  $replaceSlots = New-Object 'System.Collections.Generic.List[object]'
  foreach ($s in @(Get-Prop $Spec 'slots' @())) { if ((Get-Prop $s 'replace' $true) -ne $false) { [void]$replaceSlots.Add($s) } }
  if ($replaceSlots.Count -ne $Photos.Count) { throw 'internal photo/slot mismatch' }
  $bySlide = @{}
  for ($k = 0; $k -lt $replaceSlots.Count; $k++) {
    $s = $replaceSlots[$k]; $p = $Photos[$k]
    $sn = [int](Get-Prop $s 'slide' 0)
    if ($bySlide.ContainsKey($sn)) { $bySlide[$sn].Add(@{ Slot = $s; Photo = $p }) }
    else { $l = New-Object 'System.Collections.Generic.List[object]'; $l.Add(@{ Slot = $s; Photo = $p }); $bySlide[$sn] = $l }
  }
  $ct = [System.Text.Encoding]::UTF8.GetString($Entries['[Content_Types].xml'])
  $relsCache = @{}
  foreach ($sp in @(Get-SlideParts $Entries)) {
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$sp.Name])
    $aPfx = Get-Prefix $xml $script:NS.a $false
    $r = Process-GroupedXml $xml (Qual $aPfx 'p') (Qual $aPfx 't') $Data $sp.Name
    $xml = $r.Xml
    foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    if ($bySlide.ContainsKey($sp.Num)) {
      foreach ($pair in $bySlide[$sp.Num]) {
        $slot = $pair.Slot; $photo = $pair.Photo
        $rname = 'ppt/slides/_rels/slide' + $sp.Num + '.xml.rels'
        if (-not $Entries.ContainsKey($rname)) { throw ("slide {0} has no relationships file (cannot replace pictures)" -f $sp.Num) }
        if (-not $relsCache.ContainsKey($rname)) { $relsCache[$rname] = [System.Text.Encoding]::UTF8.GetString($Entries[$rname]) }
        $relsText = $relsCache[$rname]
        $newRid = Get-NextRid $relsText
        $mediaName = Get-UniqueMediaName $Entries ('ppt/media/taskpilot_photo_' + [int](Get-Prop $slot 'index' 1)) ([string]$photo.ext)
        $Entries[$mediaName] = [System.IO.File]::ReadAllBytes([string]$photo.path)
        $relsText = Add-ImageRelationship $relsText $newRid ('../media/' + [System.IO.Path]::GetFileName($mediaName))
        $relsCache[$rname] = $relsText
        $box = Get-Prop $slot 'bboxEmu' $null
        $fw = 0; $fh = 0
        if ($null -ne $box) { $fw = [int](Get-Prop $box 'width' 0); $fh = [int](Get-Prop $box 'height' 0) }
        $crop = @(Get-Crop ([int]$photo.width) ([int]$photo.height) $fw $fh)
        $xml = Replace-PptxPicBlock $xml ([int](Get-Prop $slot 'index' 1)) $newRid $crop
        $ct = Ensure-ContentType $ct ([string]$photo.ext) ([string]$photo.mime)
      }
    }
    $Entries[$sp.Name] = [System.Text.Encoding]::UTF8.GetBytes($xml)
  }
  foreach ($k in @($relsCache.Keys)) { $Entries[$k] = [System.Text.Encoding]::UTF8.GetBytes($relsCache[$k]) }
  $Entries['[Content_Types].xml'] = [System.Text.Encoding]::UTF8.GetBytes($ct)
  return @($used.ToArray())
}

# ---------- DOCX ----------
function Get-DocxTextParts {
  param($Entries)
  $parts = New-Object 'System.Collections.Generic.List[string]'
  foreach ($fixed in @('word/document.xml', 'word/footnotes.xml', 'word/endnotes.xml')) {
    if ($Entries.ContainsKey($fixed)) { [void]$parts.Add($fixed) }
  }
  $extras = New-Object 'System.Collections.Generic.List[string]'
  foreach ($name in $Entries.Keys) {
    if ($name -match '^word/(header|footer)\d*\.xml$') { [void]$extras.Add($name) }
  }
  foreach ($e in @(Sort-Natural @($extras.ToArray()))) { [void]$parts.Add($e) }
  return @($parts.ToArray())
}

function Get-DocxScanTokens {
  param($Entries)
  $tokens = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($part in @(Get-DocxTextParts $Entries)) {
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$part])
    $wPfx = Get-Prefix $xml $script:NS.w $false
    foreach ($t in @(Scan-GroupedTokens $xml (Qual $wPfx 'p') (Qual $wPfx 't'))) { [void]$tokens.Add([string]$t) }
    foreach ($m in $script:TokenRx.Matches($xml)) { [void]$tokens.Add($m.Groups[1].Value.Trim()) }
  }
  return @($tokens)
}

function Get-DocxPictureBlocks {
  param([string]$Xml)
  $wp = Get-Prefix $Xml $script:NS.wp $false; if (-not $wp) { $wp = 'wp' }
  $a = Get-Prefix $Xml $script:NS.a $false; if (-not $a) { $a = 'a' }
  $r = Get-Prefix $Xml $script:NS.r $false; if (-not $r) { $r = 'r' }
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  $blockRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($wp) + ':(inline|anchor)\b[^>]*>.*?</' + [regex]::Escape($wp) + ':\1>'), $opt)
  $blipRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($a) + ':blip\b[^>]*?/>|<' + [regex]::Escape($a) + ':blip\b[^>]*>.*?</' + [regex]::Escape($a) + ':blip>'), $opt)
  $embedRx = New-Object System.Text.RegularExpressions.Regex(('\b' + [regex]::Escape($r) + ':embed="([^"]+)"'))
  $extentRx = New-Object System.Text.RegularExpressions.Regex(('<(' + [regex]::Escape($wp) + '):extent\b[^>]*?/>'))
  $nameRx = New-Object System.Text.RegularExpressions.Regex(('<(' + [regex]::Escape($wp) + '):docPr\b[^>]*?\bname="([^"]*)"'))
  $cxRx = New-Object System.Text.RegularExpressions.Regex('\bcx="(\d+)"')
  $cyRx = New-Object System.Text.RegularExpressions.Regex('\bcy="(\d+)"')
  $list = New-Object 'System.Collections.Generic.List[object]'
  foreach ($m in $blockRx.Matches($Xml)) {
    $block = $m.Value
    $bm = $blipRx.Match($block)
    if (-not $bm.Success) { continue }
    $em = $embedRx.Match($bm.Value)
    if (-not $em.Success) { continue }
    $cx = 0; $cy = 0
    $exm = $extentRx.Match($block)
    if ($exm.Success) {
      $cxm = $cxRx.Match($exm.Value); if ($cxm.Success) { $cx = [int]$cxm.Groups[1].Value }
      $cym = $cyRx.Match($exm.Value); if ($cym.Success) { $cy = [int]$cym.Groups[1].Value }
    }
    $nm = $nameRx.Match($block)
    $name = ''
    if ($nm.Success) { $name = $nm.Groups[2].Value }
    [void]$list.Add([ordered]@{ Start = $m.Index; End = $m.Index + $m.Length; Block = $block; Rid = $em.Groups[1].Value; Cx = $cx; Cy = $cy; Name = $name })
  }
  return @($list.ToArray())
}

function Get-DocxParagraphs {
  param([byte[]]$Bytes)
  $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Bytes))
  $ns = New-Ns $doc
  $paras = New-Object 'System.Collections.Generic.List[string]'
  foreach ($p in $doc.SelectNodes('//w:p', $ns)) {
    [void]$paras.Add((Join-NodeText ($p.SelectNodes('.//w:t', $ns))))
  }
  $tables = $doc.SelectNodes('//w:tbl', $ns).Count
  return @{ Paragraphs = @($paras.ToArray()); Tables = $tables }
}

function Get-DocxPictureCount {
  param([byte[]]$Bytes)
  $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Bytes))
  $ns = New-Ns $doc
  return $doc.SelectNodes('//a:blip[@r:embed]', $ns).Count
}

function Get-DocxStructure {
  param($Entries)
  if (-not $Entries.ContainsKey('word/document.xml')) { throw 'docx has no word/document.xml' }
  $dp = Get-DocxParagraphs $Entries['word/document.xml']
  $hf = [ordered]@{}
  foreach ($name in @(Sort-Natural @($Entries.Keys | Where-Object { $_ -match '^word/(header|footer)\d*\.xml$' }))) {
    $p = Get-DocxParagraphs $Entries[$name]
    $hf[$name] = @($p.Paragraphs)
  }
  return [ordered]@{ paragraphs = @($dp.Paragraphs); tables = $dp.Tables; pictures = (Get-DocxPictureCount $Entries['word/document.xml']); headersFooters = $hf }
}

function Compare-Docx {
  param($A, $B)
  $diffs = New-Object 'System.Collections.Generic.List[string]'
  $ap = @($A['paragraphs']); $bp = @($B['paragraphs'])
  if ($ap.Count -ne $bp.Count) { [void]$diffs.Add(('paragraph count {0} != {1}' -f $ap.Count, $bp.Count)) }
  $n = [Math]::Min($ap.Count, $bp.Count)
  for ($i = 0; $i -lt $n; $i++) {
    if (-not (Test-TemplateMatch ([string]$ap[$i]) ([string]$bp[$i]))) {
      $ta = [string]$ap[$i]; $tb = [string]$bp[$i]
      if ($ta.Length -gt 80) { $ta = $ta.Substring(0, 80) }
      if ($tb.Length -gt 80) { $tb = $tb.Substring(0, 80) }
      [void]$diffs.Add(("paragraph {0} text differs: '{1}' != '{2}'" -f ($i + 1), $ta, $tb))
    }
  }
  if ($A['tables'] -ne $B['tables']) { [void]$diffs.Add(('table count {0} != {1}' -f $A['tables'], $B['tables'])) }
  if ($A['pictures'] -ne $B['pictures']) { [void]$diffs.Add(('picture count {0} != {1}' -f $A['pictures'], $B['pictures'])) }
  $ha = $A['headersFooters']; $hb = $B['headersFooters']
  $ka = @($ha.Keys | Sort-Object); $kb = @($hb.Keys | Sort-Object)
  if (($ka -join '|') -ne ($kb -join '|')) {
    [void]$diffs.Add('header/footer parts differ')
  } else {
    foreach ($part in $ka) {
      $pa = @($ha[$part]); $pb = @($hb[$part])
      if ($pa.Count -ne $pb.Count) { [void]$diffs.Add(('{0} paragraph count {1} != {2}' -f $part, $pa.Count, $pb.Count)); continue }
      for ($i = 0; $i -lt $pa.Count; $i++) {
        if (-not (Test-TemplateMatch ([string]$pa[$i]) ([string]$pb[$i]))) {
          [void]$diffs.Add(('{0} paragraph {1} text differs' -f $part, ($i + 1)))
        }
      }
    }
  }
  return @($diffs.ToArray())
}

function Invoke-DocxGenerate {
  param($Entries, $Spec, $Photos, $Data)
  $used = New-Object 'System.Collections.Generic.List[string]'
  foreach ($part in @(Get-DocxTextParts $Entries)) {
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$part])
    $wPfx = Get-Prefix $xml $script:NS.w $false
    $r = Process-GroupedXml $xml (Qual $wPfx 'p') (Qual $wPfx 't') $Data $part
    foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    $Entries[$part] = [System.Text.Encoding]::UTF8.GetBytes($r.Xml)
  }
  $replaceSlots = New-Object 'System.Collections.Generic.List[object]'
  foreach ($s in @(Get-Prop $Spec 'slots' @())) { if ((Get-Prop $s 'replace' $true) -ne $false) { [void]$replaceSlots.Add($s) } }
  if ($replaceSlots.Count -eq 0) { return @($used.ToArray()) }
  if ($replaceSlots.Count -ne $Photos.Count) { throw 'internal photo/slot mismatch' }
  if (-not $Entries.ContainsKey('word/document.xml')) { throw 'docx has no word/document.xml' }
  if (-not $Entries.ContainsKey('word/_rels/document.xml.rels')) { throw 'docx has no word/_rels/document.xml.rels (cannot replace pictures)' }
  $xml = [System.Text.Encoding]::UTF8.GetString($Entries['word/document.xml'])
  $blocks = @(Get-DocxPictureBlocks $xml)
  $aPfx = Get-Prefix $xml $script:NS.a $false; if (-not $aPfx) { $aPfx = 'a' }
  $rPfx = Get-Prefix $xml $script:NS.r $false; if (-not $rPfx) { $rPfx = 'r' }
  $relsText = [System.Text.Encoding]::UTF8.GetString($Entries['word/_rels/document.xml.rels'])
  $ct = [System.Text.Encoding]::UTF8.GetString($Entries['[Content_Types].xml'])
  $slotPhoto = @{}
  for ($k = 0; $k -lt $replaceSlots.Count; $k++) { $slotPhoto[[int](Get-Prop $replaceSlots[$k] 'index' 0)] = $Photos[$k] }
  $opt = [System.Text.RegularExpressions.RegexOptions]::Singleline
  $blipRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($aPfx) + ':blip\b[^>]*?/>|<' + [regex]::Escape($aPfx) + ':blip\b[^>]*>.*?</' + [regex]::Escape($aPfx) + ':blip>'), $opt)
  $embedRx = New-Object System.Text.RegularExpressions.Regex(('\b' + [regex]::Escape($rPfx) + ':embed="[^"]*"'))
  $srcRx = New-Object System.Text.RegularExpressions.Regex(('(?s)<' + [regex]::Escape($aPfx) + ':srcRect\b[^>]*?/>|<' + [regex]::Escape($aPfx) + ':srcRect\b[^>]*>\s*</' + [regex]::Escape($aPfx) + ':srcRect>'), $opt)
  $outSb = New-Object System.Text.StringBuilder
  $pos = 0
  $done = 0
  for ($idx = 1; $idx -le $blocks.Count; $idx++) {
    if (-not $slotPhoto.ContainsKey($idx)) { continue }
    $b = $blocks[$idx - 1]
    $photo = $slotPhoto[$idx]
    $block = [string]$b.Block
    $newRid = Get-NextRid $relsText
    $mediaName = Get-UniqueMediaName $Entries ('word/media/taskpilot_photo_' + $idx) ([string]$photo.ext)
    $Entries[$mediaName] = [System.IO.File]::ReadAllBytes([string]$photo.path)
    $relsText = Add-ImageRelationship $relsText $newRid ('media/' + [System.IO.Path]::GetFileName($mediaName))
    $ct = Ensure-ContentType $ct ([string]$photo.ext) ([string]$photo.mime)
    $block = $srcRx.Replace($block, '', 1)
    $bm = $blipRx.Match($block)
    if (-not $bm.Success) { throw ("docx picture {0} has no blip element" -f $idx) }
    $newBlip = $embedRx.Replace($bm.Value, ($rPfx + ':embed="' + $newRid + '"'), 1)
    $crop = @(Get-Crop ([int]$photo.width) ([int]$photo.height) ([int]$b.Cx) ([int]$b.Cy))
    $src = Get-SrcRectXml $aPfx $crop
    $newBlock = $block.Substring(0, $bm.Index) + $newBlip + $src + $block.Substring($bm.Index + $bm.Length)
    [void]$outSb.Append($xml.Substring($pos, [int]$b.Start - $pos))
    [void]$outSb.Append($newBlock)
    $pos = [int]$b.End
    $done++
  }
  if ($done -lt $replaceSlots.Count) { throw ("docx picture slot index out of range ({0} picture(s) found)" -f $blocks.Count) }
  [void]$outSb.Append($xml.Substring($pos))
  $Entries['word/document.xml'] = [System.Text.Encoding]::UTF8.GetBytes($outSb.ToString())
  $Entries['word/_rels/document.xml.rels'] = [System.Text.Encoding]::UTF8.GetBytes($relsText)
  $Entries['[Content_Types].xml'] = [System.Text.Encoding]::UTF8.GetBytes($ct)
  return @($used.ToArray())
}

# ---------- XLSX ----------
function Get-XlsxScanTokens {
  param($Entries)
  $tokens = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($name in @($Entries.Keys | Sort-Object)) {
    if (-not ($name.StartsWith('xl/') -and $name.ToLowerInvariant().EndsWith('.xml'))) { continue }
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$name])
    foreach ($m in $script:TokenRx.Matches($xml)) { [void]$tokens.Add($m.Groups[1].Value.Trim()) }
    if ($name -eq 'xl/sharedStrings.xml') {
      $pfx = Get-Prefix $xml $script:NS.x $false
      foreach ($t in @(Scan-GroupedTokens $xml (Qual $pfx 'si') (Qual $pfx 't'))) { [void]$tokens.Add([string]$t) }
    } elseif ($name -match '^xl/worksheets/[^/]+\.xml$') {
      $pfx = Get-Prefix $xml $script:NS.x $false
      foreach ($t in @(Scan-GroupedTokens $xml (Qual $pfx 'is') (Qual $pfx 't'))) { [void]$tokens.Add([string]$t) }
    }
  }
  return @($tokens)
}

function Invoke-XlsxGenerate {
  param($Entries, $Spec, $Data)
  $used = New-Object 'System.Collections.Generic.List[string]'
  if ($Entries.ContainsKey('xl/sharedStrings.xml')) {
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries['xl/sharedStrings.xml'])
    $pfx = Get-Prefix $xml $script:NS.x $false
    $r = Process-GroupedXml $xml (Qual $pfx 'si') (Qual $pfx 't') $Data 'xl/sharedStrings.xml'
    foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    $Entries['xl/sharedStrings.xml'] = [System.Text.Encoding]::UTF8.GetBytes($r.Xml)
  }
  foreach ($name in @($Entries.Keys | Sort-Object)) {
    if ($name -notmatch '^xl/worksheets/[^/]+\.xml$') { continue }
    $xml = [System.Text.Encoding]::UTF8.GetString($Entries[$name])
    $pfx = Get-Prefix $xml $script:NS.x $false
    $r = Process-GroupedXml $xml (Qual $pfx 'is') (Qual $pfx 't') $Data $name
    $xml = $r.Xml; foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    $r = Process-PlainElements $xml $script:XlsxPlainTags $Data $name
    $xml = $r.Xml; foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    $r = Process-PlainElements $xml @('v') $Data $name
    $xml = $r.Xml; foreach ($u in $r.Used) { [void]$used.Add([string]$u) }
    $Entries[$name] = [System.Text.Encoding]::UTF8.GetBytes($xml)
  }
  return @($used.ToArray())
}

function Get-XlsxStructure {
  param($Entries)
  if (-not $Entries.ContainsKey('xl/workbook.xml')) { throw 'xlsx has no xl/workbook.xml' }
  $wb = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries['xl/workbook.xml']))
  $xns = New-Ns $wb
  $sheets = New-Object 'System.Collections.Generic.List[string]'
  foreach ($s in $wb.SelectNodes('//x:sheet', $xns)) { [void]$sheets.Add($s.GetAttribute('name')) }
  $sheetFiles = New-Object 'System.Collections.Generic.List[string]'
  foreach ($n in $Entries.Keys) { if ($n -match '^xl/worksheets/sheet\d+\.xml$') { [void]$sheetFiles.Add($n) } }
  $details = New-Object 'System.Collections.Generic.List[object]'
  foreach ($name in @(Sort-Natural @($sheetFiles.ToArray()))) {
    $doc = New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries[$name]))
    $ns = New-Ns $doc
    $dim = $null
    $dimNode = $doc.SelectSingleNode('//x:dimension', $ns)
    if ($null -ne $dimNode) { $dim = $dimNode.GetAttribute('ref') }
    $cells = $doc.SelectNodes('//x:c', $ns).Count
    $merges = $doc.SelectNodes('//x:mergeCell', $ns).Count
    [void]$details.Add([ordered]@{ part = $name; dimension = $dim; cells = $cells; merges = $merges })
  }
  return [ordered]@{ sheets = @($sheets.ToArray()); details = @($details.ToArray()) }
}

function Compare-Xlsx {
  param($A, $B)
  $diffs = New-Object 'System.Collections.Generic.List[string]'
  $sa = @($A['sheets']); $sb = @($B['sheets'])
  if (($sa -join '|') -ne ($sb -join '|')) { [void]$diffs.Add(('sheet names differ: {0} != {1}' -f ($sa -join ','), ($sb -join ','))) }
  $da = @($A['details']); $db = @($B['details'])
  if ($da.Count -ne $db.Count) { [void]$diffs.Add(('worksheet part count {0} != {1}' -f $da.Count, $db.Count)) }
  $n = [Math]::Min($da.Count, $db.Count)
  for ($i = 0; $i -lt $n; $i++) {
    $xa = $da[$i]; $xb = $db[$i]
    if ($xa['dimension'] -ne $xb['dimension']) { [void]$diffs.Add(('{0} dimension {1} != {2}' -f $xa['part'], $xa['dimension'], $xb['dimension'])) }
    if ($xa['cells'] -ne $xb['cells']) { [void]$diffs.Add(('{0} cell count {1} != {2}' -f $xa['part'], $xa['cells'], $xb['cells'])) }
    if ($xa['merges'] -ne $xb['merges']) { [void]$diffs.Add(('{0} merged-cell count {1} != {2}' -f $xa['part'], $xa['merges'], $xb['merges'])) }
  }
  return @($diffs.ToArray())
}

# ---------- shared structure / placeholder checks ----------
function Compare-PartNames {
  param($ExEntries, $OutEntries)
  $diffs = New-Object 'System.Collections.Generic.List[string]'
  foreach ($n in @($ExEntries.Keys | Sort-Object)) {
    if (-not $OutEntries.ContainsKey($n)) { [void]$diffs.Add('missing part: ' + $n) }
  }
  foreach ($n in @($OutEntries.Keys | Sort-Object)) {
    if ($ExEntries.ContainsKey($n)) { continue }
    $ext = [System.IO.Path]::GetExtension($n).ToLowerInvariant()
    if ($n.Contains('/media/') -and $script:ImageMime.ContainsKey($ext)) { continue }
    [void]$diffs.Add('unexpected part: ' + $n)
  }
  return @($diffs.ToArray())
}

function Test-ValidOoxml {
  param($Entries)
  foreach ($name in $Entries.Keys) {
    $low = $name.ToLowerInvariant()
    if ($low.EndsWith('.xml') -or $low.EndsWith('.rels')) {
      try { [void](New-XmlDom ([System.Text.Encoding]::UTF8.GetString($Entries[$name]))) }
      catch { throw ("generated invalid XML in {0}: {1}" -f $name, $_.Exception.Message) }
    }
  }
}

function Get-UnresolvedTokens {
  param([string]$Ext, $Entries, [string]$Text = '')
  if ($Ext -eq '.pptx') { return @(Get-PptxScanTokens $Entries) }
  if ($Ext -eq '.docx') { return @(Get-DocxScanTokens $Entries) }
  if ($Ext -eq '.xlsx') { return @(Get-XlsxScanTokens $Entries) }
  $set = New-Object 'System.Collections.Generic.HashSet[string]'
  foreach ($m in $script:TokenRx.Matches($Text)) { [void]$set.Add($m.Groups[1].Value.Trim()) }
  return @($set)
}

function Test-LeftoverBraces {
  param([string]$Ext, $Entries, [string]$Text = '')
  if ($Ext -eq '.pptx') {
    foreach ($sp in @(Get-SlideParts $Entries)) { if ([System.Text.Encoding]::UTF8.GetString($Entries[$sp.Name]).Contains('{{')) { return $true } }
    return $false
  }
  if ($Ext -eq '.docx') {
    foreach ($p in @(Get-DocxTextParts $Entries)) { if ([System.Text.Encoding]::UTF8.GetString($Entries[$p]).Contains('{{')) { return $true } }
    return $false
  }
  if ($Ext -eq '.xlsx') {
    foreach ($n in $Entries.Keys) { if ($n.StartsWith('xl/') -and $n.ToLowerInvariant().EndsWith('.xml') -and [System.Text.Encoding]::UTF8.GetString($Entries[$n]).Contains('{{')) { return $true } }
    return $false
  }
  return $Text.Contains('{{')
}

# ---------- files / photos / spec ----------
function Find-DataJson {
  param([string]$WorkDir)
  $p = Join-Path $WorkDir 'data.json'
  if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
  foreach ($c in @(Get-ChildItem -LiteralPath $WorkDir -File -ErrorAction SilentlyContinue | Sort-Object { $_.Name.ToLowerInvariant() })) {
    if ($c.Name -ieq 'data.json') { return $c.FullName }
  }
  return $null
}

function Resolve-Photos {
  param($Spec, [string]$WorkDir, $Data)
  $slots = New-Object 'System.Collections.Generic.List[object]'
  foreach ($s in @(Get-Prop $Spec 'slots' @())) { if ((Get-Prop $s 'replace' $true) -ne $false) { [void]$slots.Add($s) } }
  $photos = New-Object 'System.Collections.Generic.List[object]'
  if ($slots.Count -eq 0) { return @() }
  $explicit = New-Object 'System.Collections.Generic.List[string]'
  foreach ($s in $slots) { [void]$explicit.Add(([string](Get-Prop $s 'photo' '')).Trim()) }
  $hasAny = $false; $hasEmpty = $false
  foreach ($e in $explicit) { if ($e) { $hasAny = $true } else { $hasEmpty = $true } }
  $chosen = New-Object 'System.Collections.Generic.List[object]'
  if ($hasAny) {
    if ($hasEmpty) { throw 'spec mixes explicit "photo" and empty "photo" slots; fill all or none' }
    foreach ($e in $explicit) {
      $p = $e
      if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $WorkDir $p }
      if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw ("spec photo not found: {0}" -f $e) }
      [void]$chosen.Add(@{ Name = $e; Path = (Resolve-Path -LiteralPath $p).Path })
    }
  } elseif ($null -ne $Data -and (Test-Prop $Data 'photos')) {
    $raw = $Data.PSObject.Properties['photos'].Value
    if ($null -eq $raw -or $raw -is [ValueType] -or $raw -is [bool]) { throw 'data.json "photos" must be a list of image filenames' }
    if ($raw -is [string]) { $list = @($raw) } else { $list = @($raw) }
    foreach ($item in $list) {
      if (-not ($item -is [string]) -or -not $item.Trim()) { throw 'data.json "photos" must be a list of image filenames' }
    }
    if ($list.Count -ne $slots.Count) {
      throw ('photo count mismatch: example has {0} photo slot(s), data.json "photos" has {1}' -f $slots.Count, $list.Count)
    }
    foreach ($e in $list) {
      $p = $e
      if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $WorkDir $p }
      if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw ("photo listed in data.json not found: {0}" -f $e) }
      [void]$chosen.Add(@{ Name = $e; Path = (Resolve-Path -LiteralPath $p).Path })
    }
  } else {
    $found = @(Collect-Photos $WorkDir)
    if ($found.Count -ne $slots.Count) {
      $listing = (@($found | ForEach-Object { $_.Rel }) -join ', ')
      if (-not $listing) { $listing = '(none)' }
      throw ("photo count mismatch: example has {0} photo slot(s), {1} has {2} image(s): {3}" -f $slots.Count, $WorkDir, $found.Count, $listing)
    }
    foreach ($f in $found) { [void]$chosen.Add(@{ Name = $f.Rel; Path = $f.Full }) }
  }
  foreach ($c in $chosen) {
    $info = Get-ImageInfo $c.Path
    [void]$photos.Add(@{ name = $c.Name; path = $c.Path; width = $info.width; height = $info.height; ext = $info.ext; mime = $info.mime })
  }
  return @($photos.ToArray())
}

function Find-Template {
  param([string]$ExampleDir, [string]$Explicit)
  if ($Explicit) {
    $p = $Explicit
    if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $ExampleDir $p }
    if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { throw ("example template not found: {0}" -f $p) }
    $ext = [System.IO.Path]::GetExtension($p).ToLowerInvariant()
    if ($script:TemplateExts -notcontains $ext) { throw ("unsupported template type {0} (use {1})" -f $ext, ($script:TemplateExts -join ', ')) }
    return (Resolve-Path -LiteralPath $p).Path
  }
  if (-not (Test-Path -LiteralPath $ExampleDir -PathType Container)) { throw ("Example folder not found: {0}" -f $ExampleDir) }
  $exFull = (Resolve-Path -LiteralPath $ExampleDir).Path
  $files = New-Object 'System.Collections.Generic.List[object]'
  foreach ($f in @(Get-ChildItem -LiteralPath $exFull -Recurse -File -ErrorAction SilentlyContinue)) {
    if ($f.Name.StartsWith('~$') -or $f.Name.StartsWith('.')) { continue }
    $ext = $f.Extension.ToLowerInvariant()
    if ($script:TemplateExts -notcontains $ext) { continue }
    $rel = $f.FullName.Substring($exFull.Length).TrimStart('\', '/').Replace('\', '/')
    [void]$files.Add([ordered]@{ Rel = $rel; Full = $f.FullName; Ext = $ext })
  }
  $sorted = @($files | Sort-Object { Get-NaturalKey $_.Rel })
  $office = @($sorted | Where-Object { $script:OfficeExts -contains $_.Ext })
  if ($office.Count -eq 1) { return $office[0].Full }
  if ($office.Count -gt 1) {
    throw ("multiple Office templates in {0}; pass --example with one of: {1}" -f $ExampleDir, ((@($office | ForEach-Object { $_.Rel })) -join ', '))
  }
  if ($sorted.Count -eq 1) { return $sorted[0].Full }
  if ($sorted.Count -gt 1) {
    throw ("multiple text templates in {0}; pass --example with one of: {1}" -f $ExampleDir, ((@($sorted | ForEach-Object { $_.Rel })) -join ', '))
  }
  throw ("no template file ({0}) in {1}" -f ($script:TemplateExts -join ', '), $ExampleDir)
}

function Read-Spec {
  param([string]$Path)
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { throw ("spec not found: {0}" -f $Path) }
  $spec = Read-JsonFile $Path
  if ((Get-Prop $spec 'schema' '') -ne 'taskpilot.docgen.v1') { throw 'spec schema must be taskpilot.docgen.v1' }
  return $spec
}

function Get-PptxMasks {
  param($Spec, $ExampleEntries)
  if ($null -ne $Spec) {
    $slots = New-Object 'System.Collections.Generic.List[object]'
    foreach ($s in @(Get-Prop $Spec 'slots' @())) { if ((Get-Prop $s 'replace' $true) -ne $false) { [void]$slots.Add($s) } }
    $tb = @(Get-Prop $Spec 'tokenBoxes' @())
  } else {
    $learn = Get-PptxLearn $ExampleEntries
    $slots = New-Object 'System.Collections.Generic.List[object]'
    foreach ($s in @($learn.slots)) { [void]$slots.Add($s) }
    $tb = @($learn.tokenBoxes)
  }
  return @{ Slots = @($slots.ToArray()); TokenBoxes = @($tb) }
}

# ---------- rendering ----------
function Quote-Arg {
  param([string]$Value)
  if ($Value -notmatch '[\s"]') { return $Value }
  $e = $Value -replace '(\\*)"', '$1$1\"'
  $e = $e -replace '(\\+)$', '$1$1'
  return '"' + $e + '"'
}

function Invoke-ChildProcess {
  param([string]$Exe, [string[]]$ArgList, [int]$TimeoutMs)
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Exe
  $psi.Arguments = (($ArgList | ForEach-Object { Quote-Arg ([string]$_) }) -join ' ')
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $outTask = $p.StandardOutput.ReadToEndAsync()
  $errTask = $p.StandardError.ReadToEndAsync()
  $timedOut = $false
  if (-not $p.WaitForExit($TimeoutMs)) {
    $timedOut = $true
    try { $p.Kill() } catch { }
    try { [void]$p.WaitForExit(5000) } catch { }
  }
  $code = -1
  try { $code = $p.ExitCode } catch { }
  $out = ''; $err = ''
  try { $out = [string]$outTask.Result } catch { }
  try { $err = [string]$errTask.Result } catch { }
  try { $p.Dispose() } catch { }
  return @{ Code = $code; Out = $out; Err = $err; TimedOut = $timedOut }
}

function Get-FilesFiltered {
  param([string]$Dir, [string]$Filter)
  if (-not (Test-Path -LiteralPath $Dir)) { return @() }
  $names = New-Object 'System.Collections.Generic.List[string]'
  foreach ($f in @(Get-ChildItem -LiteralPath $Dir -File -Filter $Filter -ErrorAction SilentlyContinue)) { [void]$names.Add($f.FullName) }
  return @($names | Sort-Object { Get-NaturalKey ([System.IO.Path]::GetFileName($_)) })
}

function Render-Document {
  param([string]$Path, [string]$OutDir)
  $full = (Resolve-Path -LiteralPath $Path).Path
  $out = [System.IO.Path]::GetFullPath($OutDir)
  if (-not (Test-Path -LiteralPath $out)) { [void](New-Item -ItemType Directory -Force -Path $out) }
  foreach ($f in @(Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue)) {
    try { [System.IO.File]::Delete($f.FullName) } catch { }
  }
  $ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
  if ($script:OfficeExts -notcontains $ext) { throw ("no renderer for {0} (Office formats only)" -f $ext) }
  $errors = New-Object 'System.Collections.Generic.List[string]'
  $onWin = ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
  if ($onWin) {
    $helper = Join-Path $PSScriptRoot 'Render-Office.ps1'
    $psExe = (Get-Process -Id $PID).Path
    if (-not $psExe) { $psExe = 'powershell.exe' }
    if (Test-Path -LiteralPath $helper -PathType Leaf) {
      $res = Invoke-ChildProcess $psExe @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $helper, '-Path', $full, '-OutDir', $out) 300000
      $imgs = @(Get-FilesFiltered $out '*.png')
      $pdfs = @(Get-FilesFiltered $out '*.pdf')
      if ($res.TimedOut) { [void]$errors.Add('Office COM export timed out') }
      elseif ($res.Code -eq 0 -and ($imgs.Count -gt 0 -or $pdfs.Count -gt 0)) {
        $pdf = $null
        if ($pdfs.Count -gt 0) { $pdf = $pdfs[0] }
        if ($imgs.Count -eq 0 -and $pdf) {
          $pop = Get-Command pdftoppm -ErrorAction SilentlyContinue | Select-Object -First 1
          if ($null -ne $pop) {
            $prefix = Join-Path $out 'slide'
            [void](Invoke-ChildProcess $pop.Source @('-png', '-r', '72', $pdf, $prefix) 180000)
            $imgs = @(Get-FilesFiltered $out 'slide-*.png')
          }
        }
        return @{ Renderer = 'office-com'; Images = @($imgs); Pdf = $pdf }
      } else {
        $msg = ($res.Err + ' ' + $res.Out).Trim()
        if (-not $msg) { $msg = 'exit ' + $res.Code }
        [void]$errors.Add('Office COM export failed: ' + ($msg -replace '\s+', ' '))
      }
    } else {
      [void]$errors.Add('PowerShell or Render-Office.ps1 not found')
    }
  }
  $soffice = $null
  foreach ($cand in @('soffice', 'libreoffice')) {
    $c = Get-Command $cand -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -ne $c) { $soffice = $c.Source; break }
  }
  if (-not $soffice) {
    foreach ($rel in @('System/Software/libreoffice/program/soffice.exe', 'System/Software/libreoffice/program/soffice')) {
      $p = Join-Path $script:DefaultRoot $rel
      if (Test-Path -LiteralPath $p -PathType Leaf) { $soffice = $p; break }
    }
  }
  if ($soffice) {
    $tmp = Join-Path ([System.IO.Path]::GetTempPath()) ('taskpilot-docgen-' + [Guid]::NewGuid().ToString('N'))
    [void](New-Item -ItemType Directory -Force -Path $tmp)
    try {
      $profilePath = Join-Path $tmp 'lo-profile'
      $profileUri = ([System.Uri]$profilePath).AbsoluteUri
      $res = Invoke-ChildProcess $soffice @(('-env:UserInstallation=' + $profileUri), '--headless', '--convert-to', 'pdf', '--outdir', $tmp, $full) 300000
      $pdfSrc = Join-Path $tmp ([System.IO.Path]::GetFileNameWithoutExtension($full) + '.pdf')
      if ($res.TimedOut) { [void]$errors.Add('LibreOffice conversion timed out') }
      elseif ($res.Code -ne 0 -or -not (Test-Path -LiteralPath $pdfSrc -PathType Leaf)) {
        $msg = ($res.Err + ' ' + $res.Out).Trim()
        if (-not $msg) { $msg = 'no PDF produced' }
        [void]$errors.Add('LibreOffice conversion failed: ' + ($msg -replace '\s+', ' '))
      } else {
        $savedPdf = Join-Path $out 'rendered.pdf'
        [System.IO.File]::Copy($pdfSrc, $savedPdf, $true)
        $imgs = @()
        $pop = Get-Command pdftoppm -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($null -ne $pop) {
          $prefix = Join-Path $out 'slide'
          $r2 = Invoke-ChildProcess $pop.Source @('-png', '-r', '72', $savedPdf, $prefix) 180000
          $imgs = @(Get-FilesFiltered $out 'slide-*.png')
        }
        if ($imgs.Count -gt 0) { return @{ Renderer = 'libreoffice'; Images = @($imgs); Pdf = $savedPdf } }
        if ($ext -in @('.docx', '.xlsx')) { return @{ Renderer = 'libreoffice'; Images = @(); Pdf = $savedPdf } }
        [void]$errors.Add('pdftoppm failed to produce PNG pages')
      }
    } finally {
      try { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } catch { }
    }
  }
  if ($errors.Count -gt 0) { throw ($errors -join '; ') }
  throw ("no renderer available for {0} (need Windows Microsoft Office and Render-Office.ps1, or optional LibreOffice soffice + pdftoppm)" -f $ext)
}

function Get-PdfPageCount {
  param([string]$Pdf)
  if (-not (Test-Path -LiteralPath $Pdf -PathType Leaf)) { return 0 }
  $raw = [System.Text.Encoding]::GetEncoding(28591).GetString([System.IO.File]::ReadAllBytes($Pdf))
  $m = [regex]::Matches($raw, '/Type\s*/Page\b')
  if ($m.Count -gt 0) { return $m.Count }
  $max = 0
  foreach ($c in [regex]::Matches($raw, '/Count\s+(\d+)')) {
    $v = [int]$c.Groups[1].Value
    if ($v -gt $max) { $max = $v }
  }
  return $max
}

# ---------- actions ----------
function Invoke-Learn {
  param($Opts)
  $exampleDir = [string](Get-Opt $Opts 'example-dir' '')
  $specOut = [string](Get-Opt $Opts 'spec-out' '')
  if (-not $exampleDir) { throw 'learn needs --example-dir' }
  if (-not $specOut) { throw 'learn needs --spec-out' }
  $explicit = [string](Get-Opt $Opts 'example' '')
  $root = [string](Get-Opt $Opts 'root' $script:DefaultRoot)
  $now = [string](Get-Opt $Opts 'now' '')
  $folder = [string](Get-Opt $Opts 'folder' '')
  $example = Find-Template $exampleDir $explicit
  $ext = [System.IO.Path]::GetExtension($example).ToLowerInvariant()
  $tokens = @(); $slots = @(); $tokenBoxes = @(); $extra = [ordered]@{}
  if ($script:OfficeExts -contains $ext) {
    Initialize-Core
    $entries = [DocgenZip]::ReadAll($example)
    if ($ext -eq '.pptx') {
      $l = Get-PptxLearn $entries
      $tokens = @($l.tokens); $slots = @($l.slots); $tokenBoxes = @($l.tokenBoxes)
      $sz = Get-SlideSize $entries
      $extra['slideWidthEmu'] = [int]$sz[0]; $extra['slideHeightEmu'] = [int]$sz[1]
      $extra['slides'] = (@(Get-SlideParts $entries)).Count
    } elseif ($ext -eq '.docx') {
      $tokens = @(Get-DocxScanTokens $entries | Sort-Object)
      if (-not $entries.ContainsKey('word/document.xml')) { throw 'docx has no word/document.xml' }
      $xml = [System.Text.Encoding]::UTF8.GetString($entries['word/document.xml'])
      $slotList = New-Object 'System.Collections.Generic.List[object]'
      $idx = 0
      foreach ($b in @(Get-DocxPictureBlocks $xml)) {
        $idx++
        $nm = [string]$b.Name; if (-not $nm) { $nm = 'Picture ' + $idx }
        [void]$slotList.Add([ordered]@{ part = 'word/document.xml'; index = $idx; shape = $nm; replace = $true; photo = ''; bboxEmu = [ordered]@{ left = 0; top = 0; width = [int]$b.Cx; height = [int]$b.Cy } })
      }
      $slots = @($slotList.ToArray())
    } else {
      $tokens = @(Get-XlsxScanTokens $entries | Sort-Object)
    }
  } else {
    $t = Read-TextFile $example
    $set = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($m in $script:TokenRx.Matches($t.Text)) { [void]$set.Add($m.Groups[1].Value.Trim()) }
    $tokens = @($set | Sort-Object)
  }
  if (-not $folder) {
    $workRoot = [System.IO.Path]::GetFullPath((Join-Path $root 'Work')).TrimEnd('\', '/')
    $exFull = [System.IO.Path]::GetFullPath($example)
    if ($exFull.StartsWith($workRoot + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
      $rel = $exFull.Substring($workRoot.Length + 1).Split([System.IO.Path]::DirectorySeparatorChar)
      if ($rel.Length -ge 3 -and $rel[1] -ieq 'Example') { $folder = $rel[0] }
    }
  }
  $spec = [ordered]@{
    schema = 'taskpilot.docgen.v1'; folder = $folder; format = $ext.TrimStart('.'); example = (Get-SpecPath $example $root)
    exampleSha256 = (Get-Sha256 $example); exampleFolder = (Get-SpecPath $exampleDir $root)
    tokens = @($tokens); slots = @($slots); tokenBoxes = @($tokenBoxes); learnedAt = $now; tool = 'System/scripts/docgen.ps1'
  }
  foreach ($k in $extra.Keys) { $spec[$k] = $extra[$k] }
  Write-Utf8NoBom $specOut ((Get-JsonText $spec) + "`n")
  Write-Host ("learned {0} template {1} -> {2} | tokens={3} slots={4}" -f $ext.TrimStart('.'), $example, $specOut, $tokens.Count, $slots.Count)
  if ($tokens.Count -gt 0) {
    Write-Host ('tokens: ' + ($tokens -join ', '))
    Write-Host 'Write Work/<folder>/data.json with these keys (values: string/number/bool) before generating.'
  }
  if ($slots.Count -gt 0) {
    Write-Host 'Review the spec: set "replace": false for logos/decorative pictures, or set "photo" to a filename.'
  } elseif ($ext -eq '.xlsx') {
    Write-Host 'Excel templates replace {{tokens}} only (no picture slots).'
  }
  return 0
}

function Invoke-Generate {
  param($Opts)
  $specPath = [string](Get-Opt $Opts 'spec' '')
  $workDir = [string](Get-Opt $Opts 'work-dir' '')
  $output = [string](Get-Opt $Opts 'output' '')
  $root = [string](Get-Opt $Opts 'root' $script:DefaultRoot)
  if (-not $specPath -or -not $workDir -or -not $output) { throw 'generate needs --spec, --work-dir and --output' }
  $spec = Read-Spec $specPath
  $example = Resolve-RootPath ([string](Get-Prop $spec 'example' '')) $root
  if (-not (Test-Path -LiteralPath $example -PathType Leaf)) { throw ("example template not found: {0}" -f $example) }
  $ext = [System.IO.Path]::GetExtension($example).ToLowerInvariant()
  $fmt = [string](Get-Prop $spec 'format' '')
  if ($fmt -and $fmt.ToLowerInvariant() -ne $ext.TrimStart('.')) { throw ("spec format '{0}' does not match example {1}" -f $fmt, $example) }
  $specHash = [string](Get-Prop $spec 'exampleSha256' '')
  if ($specHash -and $specHash -ne (Get-Sha256 $example)) { throw ("spec is stale: example changed ({0}); relearn first (learn)" -f $example) }
  if (-not (Test-Path -LiteralPath $workDir -PathType Container)) { throw ("work folder not found: {0}" -f $workDir) }
  $dataPath = Find-DataJson $workDir
  $data = $null
  if ($dataPath) { $data = Read-JsonFile $dataPath }
  $tokensExpected = @(Get-Prop $spec 'tokens' @())
  if ($null -eq $data) {
    if ($tokensExpected.Count -gt 0) { throw ("data.json not found in {0}; it needs keys: {1}" -f $workDir, ($tokensExpected -join ', ')) }
    $data = @{}
  }
  $missing = New-Object 'System.Collections.Generic.List[string]'
  foreach ($t in $tokensExpected) { if (-not (Test-DataKey $data ([string]$t))) { [void]$missing.Add([string]$t) } }
  if ($missing.Count -gt 0) { throw ('missing data.json key(s): ' + ((@($missing | Sort-Object -Unique)) -join ', ')) }
  $photos = @(Resolve-Photos $spec $workDir $data)
  $outFull = [System.IO.Path]::GetFullPath($output)
  if ($script:OfficeExts -contains $ext) {
    Initialize-Core
    $entries = [DocgenZip]::ReadAll($example)
    if ($ext -eq '.pptx') { $used = @(Invoke-PptxGenerate $entries $spec $photos $data) }
    elseif ($ext -eq '.docx') { $used = @(Invoke-DocxGenerate $entries $spec $photos $data) }
    else { $used = @(Invoke-XlsxGenerate $entries $spec $data) }
    Test-ValidOoxml $entries
    $unresolved = @(Get-UnresolvedTokens $ext $entries)
    if ($unresolved.Count -gt 0) { throw ("placeholder(s) not replaced in {0}: {1}" -f $ext, ($unresolved -join ', ')) }
    if (Test-LeftoverBraces $ext $entries) { throw ("unresolved or malformed placeholder left in {0}" -f $ext) }
    [DocgenZip]::Write($outFull, $entries)
    $uniq = @($used | Sort-Object -Unique)
    Write-Host ("generated: {0} | format={1} | tokens={2} | photos={3}" -f $outFull, $ext.TrimStart('.'), $uniq.Count, $photos.Count)
  } else {
    $tf = Read-TextFile $example
    $r = Replace-Tokens $tf.Text $data $example $false
    $txt = [string]$r.Text
    if ($script:TokenRx.IsMatch($txt) -or $txt.Contains('{{')) { throw 'unresolved or malformed placeholder in text template' }
    try { $bytes = Convert-TextToBytes $txt $tf.Encoding } catch { throw ("value not representable in {0}: {1}" -f $tf.Encoding, $_.Exception.Message) }
    Write-BytesAtomic $outFull $bytes
    $uniq = @($r.Used | Sort-Object -Unique)
    Write-Host ("generated: {0} | format={1} | tokens={2} | photos=0" -f $outFull, $ext.TrimStart('.'), $uniq.Count)
  }
  return 0
}

function Save-VerifyReport {
  param($Report, [string]$ReportPath, [string]$OutputPath, [int]$Code, [string]$Status, [string]$ErrorText = '')
  $Report['status'] = $Status
  $Report['error'] = $ErrorText
  Write-Utf8NoBom $ReportPath ((Get-JsonText $Report) + "`n")
  Write-Host ("verify {0}: {1} (report: {2})" -f $Status, $OutputPath, $ReportPath)
  if ($ErrorText) { Write-Host ('reason: ' + $ErrorText) }
  return $Code
}

function Invoke-VerifyAction {
  param($Opts)
  $example = [string](Get-Opt $Opts 'example' '')
  $output = [string](Get-Opt $Opts 'output' '')
  $reportDir = [string](Get-Opt $Opts 'report-dir' '')
  $specPath = [string](Get-Opt $Opts 'spec' '')
  if (-not $example -or -not $output -or -not $reportDir) { throw 'verify needs --example, --output and --report-dir' }
  $maxMeanDiff = 0.01; $maxChangedFraction = 0.01; $pixelThreshold = 24; $maskPadding = 2
  if (Get-Opt $Opts 'max-mean-diff' '') { $maxMeanDiff = [double]::Parse([string]$Opts['max-mean-diff'], [System.Globalization.CultureInfo]::InvariantCulture) }
  if (Get-Opt $Opts 'max-changed-fraction' '') { $maxChangedFraction = [double]::Parse([string]$Opts['max-changed-fraction'], [System.Globalization.CultureInfo]::InvariantCulture) }
  if (Get-Opt $Opts 'pixel-threshold' '') { $pixelThreshold = [int]$Opts['pixel-threshold'] }
  if (Get-Opt $Opts 'mask-padding-px' '') { $maskPadding = [int]$Opts['mask-padding-px'] }
  if (-not (Test-Path -LiteralPath $reportDir)) { [void](New-Item -ItemType Directory -Force -Path $reportDir) }
  $reportPath = Join-Path $reportDir 'report.json'
  $report = [ordered]@{
    schema = 'taskpilot.docgen-verify.v1'; status = 'error'; format = ''; example = $example; output = $output
    thresholds = [ordered]@{ maxMeanDiff = $maxMeanDiff; maxChangedFraction = $maxChangedFraction; pixelThreshold = $pixelThreshold; maskPaddingPx = $maskPadding }
    structural = $null; visual = $null; pages = @(); error = ''
  }
  if (-not (Test-Path -LiteralPath $example -PathType Leaf) -or -not (Test-Path -LiteralPath $output -PathType Leaf)) {
    return (Save-VerifyReport $report $reportPath $output 2 'error' 'example or output file missing')
  }
  $ext = [System.IO.Path]::GetExtension($example).ToLowerInvariant()
  $report['format'] = $ext.TrimStart('.')
  if ($script:TemplateExts -notcontains $ext) { return (Save-VerifyReport $report $reportPath $output 2 'error' ("unsupported file type: {0}" -f $ext)) }
  if ([System.IO.Path]::GetExtension($output).ToLowerInvariant() -ne $ext) {
    return (Save-VerifyReport $report $reportPath $output 2 'error' ("example/output extension mismatch: {0} vs {1}" -f [System.IO.Path]::GetExtension($example), [System.IO.Path]::GetExtension($output)))
  }
  $spec = $null
  if ($specPath) {
    try { $spec = Read-Spec $specPath } catch { return (Save-VerifyReport $report $reportPath $output 2 'error' $_.Exception.Message) }
    $fmt = [string](Get-Prop $spec 'format' '')
    if ($fmt -and $fmt.ToLowerInvariant() -ne $ext.TrimStart('.')) {
      return (Save-VerifyReport $report $reportPath $output 2 'error' ("spec format '{0}' does not match {1}" -f $fmt, $ext.TrimStart('.')))
    }
    $sh = [string](Get-Prop $spec 'exampleSha256' '')
    if ($sh -and $sh -ne (Get-Sha256 $example)) {
      return (Save-VerifyReport $report $reportPath $output 2 'error' 'spec is stale: example changed; relearn first (learn)')
    }
  }
  $exText = $null; $outText = $null; $exEntries = $null; $outEntries = $null
  try {
    if ($script:OfficeExts -contains $ext) {
      Initialize-Core
      $exEntries = [DocgenZip]::ReadAll($example)
      $outEntries = [DocgenZip]::ReadAll($output)
      $diffs = New-Object 'System.Collections.Generic.List[string]'
      foreach ($d in @(Compare-PartNames $exEntries $outEntries)) { [void]$diffs.Add([string]$d) }
      if ($ext -eq '.pptx') {
        $sa = Get-PptxStructure $exEntries; $sb = Get-PptxStructure $outEntries
        foreach ($d in @(Compare-Pptx $sa $sb)) { [void]$diffs.Add([string]$d) }
      } elseif ($ext -eq '.docx') {
        $sa = Get-DocxStructure $exEntries; $sb = Get-DocxStructure $outEntries
        foreach ($d in @(Compare-Docx $sa $sb)) { [void]$diffs.Add([string]$d) }
      } else {
        $sa = Get-XlsxStructure $exEntries; $sb = Get-XlsxStructure $outEntries
        foreach ($d in @(Compare-Xlsx $sa $sb)) { [void]$diffs.Add([string]$d) }
      }
      $unresolved = @(Get-UnresolvedTokens $ext $outEntries)
    } else {
      $te = Read-TextFile $example; $to = Read-TextFile $output
      $exText = [string]$te.Text; $outText = [string]$to.Text
      $diffs = New-Object 'System.Collections.Generic.List[string]'
      if (-not (Test-TemplateMatch $exText $outText)) { [void]$diffs.Add('text differs from template') }
      $unresolved = @(Get-UnresolvedTokens $ext $null $outText)
    }
  } catch {
    return (Save-VerifyReport $report $reportPath $output 2 'error' ("cannot inspect documents: {0}" -f $_.Exception.Message))
  }
  if ($unresolved.Count -gt 0) { $diffs.Insert(0, ('unresolved placeholders: ' + ($unresolved -join ', '))) }
  $leftover = $false
  if ($script:OfficeExts -contains $ext) { $leftover = Test-LeftoverBraces $ext $outEntries }
  else { $leftover = Test-LeftoverBraces $ext $null $outText }
  if ($leftover) { $diffs.Insert(0, "malformed placeholder '{{' left in output") }
  $diffArr = @($diffs.ToArray())
  $report['structural'] = [ordered]@{ ok = ($diffArr.Count -eq 0); differences = @($diffArr | Select-Object -First 60) }
  if ($diffArr.Count -gt 0) {
    return (Save-VerifyReport $report $reportPath $output 1 'fail' ('structural differences: ' + ((@($diffArr | Select-Object -First 5)) -join '; ')))
  }
  if ($script:TextExts -contains $ext) {
    $report['visual'] = [ordered]@{ performed = $false; pixelCheck = $false; reason = 'text template: structure and placeholders verified' }
    return (Save-VerifyReport $report $reportPath $output 0 'pass')
  }
  $exRenderDir = Join-Path $reportDir 'example-render'
  $outRenderDir = Join-Path $reportDir 'output-render'
  foreach ($d in @($exRenderDir, $outRenderDir)) {
    if (Test-Path -LiteralPath $d) { try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction SilentlyContinue } catch { } }
  }
  try {
    $exR = Render-Document $example $exRenderDir
    $outR = Render-Document $output $outRenderDir
  } catch {
    return (Save-VerifyReport $report $reportPath $output 2 'error' $_.Exception.Message)
  }
  $report['renderer'] = if ($exR.Renderer -eq $outR.Renderer) { [string]$exR.Renderer } else { [string]$exR.Renderer + '/' + [string]$outR.Renderer }
  $exImgs = @($exR.Images); $outImgs = @($outR.Images)
  $exPdf = $exR.Pdf; $outPdf = $outR.Pdf
  $visual = [ordered]@{ performed = $false; pixelCheck = $false; reason = ''; picturesMasked = 0; tokenBoxesMasked = 0 }
  $report['visual'] = $visual
  $pagesOut = New-Object 'System.Collections.Generic.List[object]'

  if ($exImgs.Count -gt 0 -and $outImgs.Count -gt 0) {
    if ($exImgs.Count -ne $outImgs.Count) {
      $report['pages'] = @()
      return (Save-VerifyReport $report $reportPath $output 1 'fail' ("rendered page count differs: example={0} output={1}" -f $exImgs.Count, $outImgs.Count))
    }
    $maskFrac = New-Object 'System.Collections.Generic.List[object]'
    for ($p = 0; $p -lt $exImgs.Count; $p++) { $l = New-Object 'System.Collections.Generic.List[object]'; [void]$maskFrac.Add($l) }
    if ($ext -eq '.pptx') {
      $size = Get-SlideSize $exEntries
      $sw = [double]$size[0]; $sh = [double]$size[1]
      $m = Get-PptxMasks $spec $exEntries
      foreach ($s in @($m.Slots)) {
        $page = [int](Get-Prop $s 'slide' 0) - 1
        $b = Get-Prop $s 'bboxEmu' $null
        if ($page -ge 0 -and $page -lt $maskFrac.Count -and $null -ne $b -and $sw -gt 0 -and $sh -gt 0) {
          $l = [double](Get-Prop $b 'left' 0); $t = [double](Get-Prop $b 'top' 0)
          $w = [double](Get-Prop $b 'width' 0); $h = [double](Get-Prop $b 'height' 0)
          [void]$maskFrac[$page].Add([double[]]@(($l / $sw), ($t / $sh), (($l + $w) / $sw), (($t + $h) / $sh)))
          $visual['picturesMasked'] = [int]$visual['picturesMasked'] + 1
        }
      }
      foreach ($b in @($m.TokenBoxes)) {
        $page = [int](Get-Prop $b 'slide' 0) - 1
        if ($page -ge 0 -and $page -lt $maskFrac.Count -and $sw -gt 0 -and $sh -gt 0) {
          $l = [double](Get-Prop $b 'left' 0); $t = [double](Get-Prop $b 'top' 0)
          $w = [double](Get-Prop $b 'width' 0); $h = [double](Get-Prop $b 'height' 0)
          [void]$maskFrac[$page].Add([double[]]@(($l / $sw), ($t / $sh), (($l + $w) / $sw), (($t + $h) / $sh)))
          $visual['tokenBoxesMasked'] = [int]$visual['tokenBoxesMasked'] + 1
        }
      }
    } elseif ($ext -eq '.docx' -or $ext -eq '.xlsx') {
      $repPics = $false; $tokensPresent = $false
      if ($ext -eq '.docx') {
        if ($null -ne $spec) {
          foreach ($s in @(Get-Prop $spec 'slots' @())) { if ((Get-Prop $s 'replace' $true) -ne $false) { $repPics = $true } }
          $tokensPresent = ((@(Get-Prop $spec 'tokens' @())).Count -gt 0)
        } else {
          $x = [System.Text.Encoding]::UTF8.GetString($exEntries['word/document.xml'])
          $repPics = ((@(Get-DocxPictureBlocks $x)).Count -gt 0)
          $tokensPresent = ((@(Get-DocxScanTokens $exEntries)).Count -gt 0)
        }
      } else {
        if ($null -ne $spec) {
          $repPics = ((@(Get-Prop $spec 'slots' @())).Count -gt 0)
          $tokensPresent = ((@(Get-Prop $spec 'tokens' @())).Count -gt 0)
        } else {
          $repPics = $false
          $tokensPresent = ((@(Get-XlsxScanTokens $exEntries)).Count -gt 0)
        }
      }
      if ($repPics) {
        $visual['reason'] = ('replaced picture regions cannot be masked for {0} pixel diff; structure and rendered page count passed' -f $ext.TrimStart('.'))
        $report['visual'] = $visual
        return (Save-VerifyReport $report $reportPath $output 0 'pass')
      }
      if ($tokensPresent) {
        $visual['reason'] = ('placeholder text regions cannot be masked natively for {0} pixel diff; structure and rendered page count passed' -f $ext.TrimStart('.'))
        $report['visual'] = $visual
        return (Save-VerifyReport $report $reportPath $output 0 'pass')
      }
    }
    $visual['performed'] = $true
    $visual['pixelCheck'] = $true
    $prefix = 'page'
    if ($ext -eq '.pptx') { $prefix = 'slide' }
    $allOk = $true
    for ($i = 0; $i -lt $exImgs.Count; $i++) {
      $pageNo = $i + 1
      $sz = [DocgenImage]::Size($exImgs[$i])
      if ($sz[0] -le 0 -or $sz[1] -le 0) {
        $report['pages'] = @($pagesOut.ToArray())
        return (Save-VerifyReport $report $reportPath $output 2 'error' ("cannot decode rendered PNG page {0}" -f $pageNo))
      }
      $ew = [int]$sz[0]; $eh = [int]$sz[1]
      $pxMasks = New-Object 'System.Collections.Generic.List[int]'
      foreach ($fr in $maskFrac[$i]) {
        [void]$pxMasks.Add([int]($fr[0] * $ew) - $maskPadding)
        [void]$pxMasks.Add([int]($fr[1] * $eh) - $maskPadding)
        [void]$pxMasks.Add([int]($fr[2] * $ew) + $maskPadding + 1)
        [void]$pxMasks.Add([int]($fr[3] * $eh) + $maskPadding + 1)
      }
      $diffPath = Join-Path $reportDir ('{0}-{1:D2}-diff.png' -f $prefix, $pageNo)
      try {
        $cmp = [DocgenPng]::Compare($exImgs[$i], $outImgs[$i], [int[]]$pxMasks.ToArray(), $diffPath, $pixelThreshold, $maxMeanDiff, $maxChangedFraction)
      } catch {
        $report['pages'] = @($pagesOut.ToArray())
        return (Save-VerifyReport $report $reportPath $output 2 'error' ("cannot compare rendered page {0}: {1}" -f $pageNo, $_.Exception.Message))
      }
      if ($cmp.Error) {
        [void]$pagesOut.Add([ordered]@{ page = $pageNo; ok = $false; error = $cmp.Error })
        $allOk = $false
      } else {
        [void]$pagesOut.Add([ordered]@{
          page = $pageNo; ok = [bool]$cmp.Ok; width = $cmp.Width; height = $cmp.Height
          comparedPixels = [long]$cmp.ComparedPixels; maskedPixels = [long]$cmp.MaskedPixels
          meanDiff = [Math]::Round([double]$cmp.MeanDiff, 6); changedFraction = [Math]::Round([double]$cmp.ChangedFraction, 6)
          diffImage = [string]$cmp.DiffImage
        })
        if (-not $cmp.Ok) { $allOk = $false }
      }
      try {
        [System.IO.File]::Copy($exImgs[$i], (Join-Path $reportDir ('{0}-{1:D2}-example.png' -f $prefix, $pageNo)), $true)
        [System.IO.File]::Copy($outImgs[$i], (Join-Path $reportDir ('{0}-{1:D2}-output.png' -f $prefix, $pageNo)), $true)
      } catch { }
    }
    $report['pages'] = @($pagesOut.ToArray())
    if (-not $allOk) {
      $bad = @($pagesOut | Where-Object { -not $_.ok } | ForEach-Object { $_.page })
      return (Save-VerifyReport $report $reportPath $output 1 'fail' ('visual difference above threshold on page(s) ' + ($bad -join ', ')))
    }
    return (Save-VerifyReport $report $reportPath $output 0 'pass')
  }

  if (($ext -eq '.docx' -or $ext -eq '.xlsx') -and $exPdf -and $outPdf) {
    $exN = Get-PdfPageCount $exPdf
    $outN = Get-PdfPageCount $outPdf
    if ($exN -le 0 -or $outN -le 0) { return (Save-VerifyReport $report $reportPath $output 2 'error' 'rendered PDF produced but page count could not be read') }
    if ($exN -ne $outN) { return (Save-VerifyReport $report $reportPath $output 1 'fail' ("rendered page count differs: example={0} output={1}" -f $exN, $outN)) }
    $visual['reason'] = ('PDF rasterizer (pdftoppm) unavailable; page count verified ({0} page(s)), pixel diff skipped' -f $exN)
    $visual['pagesVerified'] = $exN
    $report['visual'] = $visual
    return (Save-VerifyReport $report $reportPath $output 0 'pass')
  }
  return (Save-VerifyReport $report $reportPath $output 2 'error' ("renderer produced neither PNG pages nor PDF for {0}" -f $ext))
}

function Invoke-Run {
  param($Opts)
  $specPath = [string](Get-Opt $Opts 'spec' '')
  $workDir = [string](Get-Opt $Opts 'work-dir' '')
  $out = [string](Get-Opt $Opts 'out' '')
  $root = [string](Get-Opt $Opts 'root' $script:DefaultRoot)
  $reportDir = [string](Get-Opt $Opts 'report-dir' '')
  if (-not $specPath -or -not $workDir -or -not $out) { throw 'run needs --spec, --work-dir and --out' }
  $outFull = [System.IO.Path]::GetFullPath($out)
  $ext = [System.IO.Path]::GetExtension($outFull).ToLowerInvariant()
  if ($script:TemplateExts -notcontains $ext) { throw ("unsupported output type {0} (use {1})" -f [System.IO.Path]::GetExtension($outFull), ($script:TemplateExts -join ', ')) }
  if (-not $reportDir) { $reportDir = Join-Path $root ('System/Temp/verify/' + [System.IO.Path]::GetFileNameWithoutExtension($outFull)) }
  if (-not (Test-Path -LiteralPath $reportDir)) { [void](New-Item -ItemType Directory -Force -Path $reportDir) }
  $tempOut = Join-Path $reportDir ('generated' + $ext)
  if (Test-Path -LiteralPath $tempOut) { try { [System.IO.File]::Delete($tempOut) } catch { } }
  $genOpts = @{ 'spec' = $specPath; 'work-dir' = $workDir; 'output' = $tempOut; 'root' = $root }
  try { [void](Invoke-Generate $genOpts) } catch {
    [Console]::Error.WriteLine('ERROR generate: ' + $_.Exception.Message)
    return 2
  }
  $spec = Read-Spec $specPath
  $example = Resolve-RootPath ([string](Get-Prop $spec 'example' '')) $root
  $verOpts = @{ 'example' = $example; 'output' = $tempOut; 'report-dir' = $reportDir; 'spec' = $specPath }
  if (Get-Opt $Opts 'max-mean-diff' '') { $verOpts['max-mean-diff'] = [string]$Opts['max-mean-diff'] }
  if (Get-Opt $Opts 'max-changed-fraction' '') { $verOpts['max-changed-fraction'] = [string]$Opts['max-changed-fraction'] }
  if (Get-Opt $Opts 'pixel-threshold' '') { $verOpts['pixel-threshold'] = [string]$Opts['pixel-threshold'] }
  if (Get-Opt $Opts 'mask-padding-px' '') { $verOpts['mask-padding-px'] = [string]$Opts['mask-padding-px'] }
  $code = Invoke-VerifyAction $verOpts
  if ($code -eq 0) {
    $outDir = [System.IO.Path]::GetDirectoryName($outFull)
    if ($outDir -and -not (Test-Path -LiteralPath $outDir)) { [void](New-Item -ItemType Directory -Force -Path $outDir) }
    $tmp = $outFull + '.tmp'
    [System.IO.File]::Copy($tempOut, $tmp, $true)
    if (Test-Path -LiteralPath $outFull) { [System.IO.File]::Delete($outFull) }
    [System.IO.File]::Move($tmp, $outFull)
    Write-Host ("delivered: {0} (verified)" -f $outFull)
  } else {
    $statusWord = 'error'
    if ($code -eq 1) { $statusWord = 'failed' }
    [Console]::Error.WriteLine(("NOT delivered: verification {0}; report: {1}; generated file kept at {2}" -f $statusWord, (Join-Path $reportDir 'report.json'), $tempOut))
  }
  return $code
}

# ---------- main ----------
try {
  $argv = @($args)
  if ($argv.Count -lt 1) { throw 'usage: docgen.ps1 learn|generate|verify|run [options]' }
  $action = ([string]$argv[0]).ToLowerInvariant()
  $opts = @{}
  $i = 1
  while ($i -lt $argv.Count) {
    $a = [string]$argv[$i]
    if ($a.StartsWith('--')) { $key = $a.Substring(2) }
    elseif ($a.StartsWith('-')) { $key = $a.Substring(1) }
    else { $i++; continue }
    $key = $key.ToLowerInvariant()
    if ($i + 1 -lt $argv.Count -and -not ([string]$argv[$i + 1]).StartsWith('-')) {
      $opts[$key] = [string]$argv[$i + 1]
      $i += 2
    } else {
      $opts[$key] = $true
      $i++
    }
  }
  $code = 2
  switch ($action) {
    'learn' { $code = Invoke-Learn $opts }
    'generate' { $code = Invoke-Generate $opts }
    'verify' { $code = Invoke-VerifyAction $opts }
    'run' { $code = Invoke-Run $opts }
    default { throw ("unknown action '{0}' (use learn, generate, verify or run)" -f $action) }
  }
  exit ([int]$code)
} catch {
  [Console]::Error.WriteLine('ERROR: ' + $_.Exception.Message)
  exit 2
}
