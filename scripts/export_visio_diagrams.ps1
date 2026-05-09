[CmdletBinding()]
param(
    [string]$ProjectRoot = "",
    [string[]]$DiagramId,
    [switch]$Force,
    [switch]$Visible
)

$ErrorActionPreference = "Stop"

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Join-Path $PSScriptRoot ".."
}
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path

$jsonDir = Join-Path $ProjectRoot "05_visio_diagrams\json"
$vsdxDir = Join-Path $ProjectRoot "05_visio_diagrams\vsdx"
$emfDir = Join-Path $ProjectRoot "05_visio_diagrams\emf"
$pngDir = Join-Path $ProjectRoot "05_visio_diagrams\check_png"
$reportDir = Join-Path $ProjectRoot "05_visio_diagrams\exports"
$renderer = Join-Path $ProjectRoot "scripts\render_visio_from_json.ps1"
$reportPath = Join-Path $reportDir "visio_export_report.csv"

New-Item -ItemType Directory -Force -Path $vsdxDir, $emfDir, $pngDir, $reportDir | Out-Null

function Convert-ToProjectRelative([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) {
        return ""
    }
    $fullPath = [System.IO.Path]::GetFullPath($Path)
    $rootPrefix = $ProjectRoot.TrimEnd("\") + "\"
    if ($fullPath.StartsWith($rootPrefix, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $fullPath.Substring($rootPrefix.Length)
    }
    return $Path
}

if (-not (Test-Path -LiteralPath $renderer)) {
    throw "Visio renderer not found: $renderer"
}

if ($DiagramId -and $DiagramId.Count -gt 0) {
    $jsonFiles = foreach ($id in $DiagramId) {
        $path = Join-Path $jsonDir "$id.json"
        if (-not (Test-Path -LiteralPath $path)) {
            throw "Visio JSON not found: $path"
        }
        Get-Item -LiteralPath $path
    }
}
else {
    $jsonFiles = Get-ChildItem -LiteralPath $jsonDir -Filter "*.json" | Sort-Object Name
}

$report = [System.Collections.Generic.List[object]]::new()
foreach ($json in $jsonFiles) {
    $id = $json.BaseName
    $vsdxOut = Join-Path $vsdxDir "$id.vsdx"
    $emfOut = Join-Path $emfDir "$id.emf"
    $pngOut = Join-Path $pngDir "${id}_check.png"

    if ((Test-Path -LiteralPath $vsdxOut) -and (Test-Path -LiteralPath $emfOut) -and (Test-Path -LiteralPath $pngOut) -and -not $Force) {
        Write-Host "SKIP $id (outputs exist; use -Force to overwrite)"
        $report.Add([pscustomobject]@{ diagram = $id; status = "skipped"; vsdx = (Convert-ToProjectRelative $vsdxOut); emf = (Convert-ToProjectRelative $emfOut); png = (Convert-ToProjectRelative $pngOut); message = "outputs exist" })
        continue
    }

    try {
        Write-Host "RENDER $id using Visio JSON renderer"
        $params = @{
            DiagramId = $id
            SpecPath = $json.FullName
            VsdxOut = $vsdxOut
            EmfOut = $emfOut
            PngOut = $pngOut
        }
        if ($Visible) {
            $params.Visible = $true
        }
        & $renderer @params
        $report.Add([pscustomobject]@{ diagram = $id; status = "ok"; vsdx = (Convert-ToProjectRelative $vsdxOut); emf = (Convert-ToProjectRelative $emfOut); png = (Convert-ToProjectRelative $pngOut); message = "" })
    }
    catch {
        Write-Warning "FAILED $id : $($_.Exception.Message)"
        $report.Add([pscustomobject]@{ diagram = $id; status = "failed"; vsdx = (Convert-ToProjectRelative $vsdxOut); emf = (Convert-ToProjectRelative $emfOut); png = (Convert-ToProjectRelative $pngOut); message = $_.Exception.Message })
    }
}

$report | Export-Csv -LiteralPath $reportPath -NoTypeInformation -Encoding UTF8
Write-Host "Report: $reportPath"
