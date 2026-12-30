<#
.SYNOPSIS
  Render a PowerPoint/Word/Excel document with the local Microsoft Office COM apps.

.DESCRIPTION
  Called by System/scripts/docgen.ps1 (native Windows PowerShell) during render verification on Windows.
    .pptx -> Slide1.PNG, Slide2.PNG, ... in -OutDir (PowerPoint export)
    .docx -> rendered.pdf (Word ExportAsFixedFormat)
    .xlsx -> rendered.pdf (Excel ExportAsFixedFormat)
  Hidden: starts the Office apps with their windows disabled (PowerPoint opens the
  presentation without a window where the installed version allows it). Excel/Word
  are automated with Visible=$false and DisplayAlerts off.

.PARAMETER Path
  Input .pptx, .docx or .xlsx file (read-only).

.PARAMETER OutDir
  Output folder (created when missing).

.EXAMPLE
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File System\scripts\Render-Office.ps1 -Path C:\x\System\Temp\verify\deck\generated.pptx -OutDir C:\x\System\Temp\verify\deck\output-render
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Path,
  [Parameter(Mandatory = $true)][string]$OutDir
)

$ErrorActionPreference = "Stop"

function Release-Com($obj) {
  if ($null -ne $obj) {
    try { [void][System.Runtime.InteropServices.Marshal]::FinalReleaseComObject($obj) } catch { }
  }
}

$full = [System.IO.Path]::GetFullPath($Path)
$out = [System.IO.Path]::GetFullPath($OutDir)
if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { throw "File not found: $full" }
New-Item -ItemType Directory -Force -Path $out | Out-Null
$ext = [System.IO.Path]::GetExtension($full).ToLowerInvariant()
$existing = @(Get-ChildItem -LiteralPath $out -File -ErrorAction SilentlyContinue)
if ($existing.Count -gt 0) { $existing | Remove-Item -Force -ErrorAction SilentlyContinue }

try {
  if ($ext -eq ".pptx") {
    $app = $null; $pres = $null
    try {
      $app = New-Object -ComObject PowerPoint.Application
      # Open(FileName, ReadOnly=-1, Untitled=0, WithWindow=0)
      $pres = $app.Presentations.Open($full, -1, 0, 0)
      $pres.Export($out, "PNG")
    } finally {
      if ($null -ne $pres) { try { $pres.Close() } catch { } }
      Release-Com $pres
      if ($null -ne $app) { try { $app.Quit() } catch { } }
      Release-Com $app
    }
    $pngs = @(Get-ChildItem -LiteralPath $out -Filter *.png -File -ErrorAction SilentlyContinue)
    if ($pngs.Count -eq 0) { throw "PowerPoint export produced no PNG slides" }
    Write-Output "Rendered $($pngs.Count) slide(s) to $out"
    exit 0
  }

  if ($ext -eq ".docx") {
    $app = $null; $doc = $null
    try {
      $app = New-Object -ComObject Word.Application
      $app.Visible = $false
      $app.DisplayAlerts = 0
      # Open(FileName, ConfirmConversions=$false, ReadOnly=$true)
      $doc = $app.Documents.Open($full, $false, $true)
      $pdf = Join-Path $out "rendered.pdf"
      # wdExportFormatPDF = 17
      $doc.ExportAsFixedFormat($pdf, 17)
    } finally {
      if ($null -ne $doc) { try { $doc.Close($false) } catch { } }
      Release-Com $doc
      if ($null -ne $app) { try { $app.Quit($false) } catch { } }
      Release-Com $app
    }
    if (-not (Test-Path -LiteralPath (Join-Path $out "rendered.pdf"))) { throw "Word export produced no PDF" }
    Write-Output "Rendered to $(Join-Path $out 'rendered.pdf')"
    exit 0
  }

  if ($ext -eq ".xlsx") {
    $app = $null; $wb = $null
    try {
      $app = New-Object -ComObject Excel.Application
      $app.Visible = $false
      $app.DisplayAlerts = $false
      $app.ScreenUpdating = $false
      # Open(FileName, UpdateLinks=0, ReadOnly=$true)
      $wb = $app.Workbooks.Open($full, 0, $true)
      $pdf = Join-Path $out "rendered.pdf"
      # xlTypePDF = 0
      $wb.ExportAsFixedFormat(0, $pdf)
    } finally {
      if ($null -ne $wb) { try { $wb.Close($false) } catch { } }
      Release-Com $wb
      if ($null -ne $app) { try { $app.Quit() } catch { } }
      Release-Com $app
    }
    if (-not (Test-Path -LiteralPath (Join-Path $out "rendered.pdf"))) { throw "Excel export produced no PDF" }
    Write-Output "Rendered to $(Join-Path $out 'rendered.pdf')"
    exit 0
  }

  throw "Unsupported file type (expected .pptx, .docx or .xlsx): $ext"
} catch {
  [Console]::Error.WriteLine($_.Exception.Message)
  exit 1
}
