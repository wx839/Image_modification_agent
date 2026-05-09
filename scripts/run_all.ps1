[CmdletBinding()]
param(
    [string]$ProjectRoot = "",
    [string[]]$FigureId,
    [string[]]$DiagramId,
    [switch]$SkipExtract,
    [switch]$SkipOrigin,
    [switch]$SkipVisio,
    [switch]$UseOcr,
    [switch]$Force,
    [switch]$VisibleVisio
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Join-Path $PSScriptRoot ".."
}
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path

$extractScript = Join-Path $ProjectRoot "scripts\extract_plot_data.py"
$originScript = Join-Path $ProjectRoot "scripts\export_origin_figures.ps1"
$visioScript = Join-Path $ProjectRoot "scripts\export_visio_diagrams.ps1"

if (-not $SkipExtract) {
    Write-Host "== Extract plot data =="
    $extractArgs = @(
        $extractScript,
        "--source-dir", (Join-Path $ProjectRoot "01_origin_images"),
        "--csv-dir", (Join-Path $ProjectRoot "02_extracted_data\csv_for_origin"),
        "--debug-dir", (Join-Path $ProjectRoot "02_extracted_data\digitized_from_plots\debug_overlays"),
        "--summary", (Join-Path $ProjectRoot "02_extracted_data\digitized_from_plots\extraction_summary.csv")
    )
    if (-not $UseOcr) {
        $extractArgs += "--no-ocr"
    }
    & python @extractArgs
}

if (-not $SkipOrigin) {
    Write-Host "== Export plot EMF figures =="
    $originParams = @{
        ProjectRoot = $ProjectRoot
    }
    if ($FigureId -and $FigureId.Count -gt 0) {
        $originParams.FigureId = $FigureId
    }
    else {
        $originParams.All = $true
    }
    if ($Force) {
        $originParams.Force = $true
    }
    & $originScript @originParams
}

if (-not $SkipVisio) {
    Write-Host "== Export Visio diagrams =="
    $visioParams = @{
        ProjectRoot = $ProjectRoot
    }
    if ($DiagramId -and $DiagramId.Count -gt 0) {
        $visioParams.DiagramId = $DiagramId
    }
    if ($Force) {
        $visioParams.Force = $true
    }
    if ($VisibleVisio) {
        $visioParams.Visible = $true
    }
    & $visioScript @visioParams
}

Write-Host "Done."
