[CmdletBinding()]
param(
    [string]$ProjectRoot = "",
    [string[]]$FigureId,
    [switch]$All,
    [switch]$Force,
    [int]$Width = 1100,
    [int]$Height = 820,
    [int]$Scale = 4,
    [double]$CurveWidth = 2.4,
    [switch]$OverlayCsvCurves
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..\..\..")).Path
}
else {
    $ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
}

$projectScript = Join-Path $ProjectRoot "scripts\export_origin_figures.ps1"
if (-not (Test-Path -LiteralPath $projectScript)) {
    throw "Project renderer not found: $projectScript"
}

$params = @{
    ProjectRoot = $ProjectRoot
    Width = $Width
    Height = $Height
    Scale = $Scale
    CurveWidth = $CurveWidth
}
if ($FigureId -and $FigureId.Count -gt 0) {
    $params.FigureId = $FigureId
}
if ($All) {
    $params.All = $true
}
if ($Force) {
    $params.Force = $true
}
if ($OverlayCsvCurves) {
    $params.OverlayCsvCurves = $true
}

& $projectScript @params
