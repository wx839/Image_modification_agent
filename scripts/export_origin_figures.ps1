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

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.Drawing

$Culture = [System.Globalization.CultureInfo]::InvariantCulture

function Get-DoubleValue([object]$value) {
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace([string]$value)) {
        return $null
    }
    $out = 0.0
    if ([double]::TryParse([string]$value, [System.Globalization.NumberStyles]::Float, $Culture, [ref]$out)) {
        return $out
    }
    return $null
}

function Test-ExtractionCsv([object[]]$rows) {
    if ($rows.Count -eq 0) {
        return $false
    }
    $names = $rows[0].PSObject.Properties.Name
    return $names -contains "curve_id" -and $names -contains "color_group" -and $names -contains "x" -and $names -contains "y"
}

function Test-ExtractionPixelCsv([object[]]$rows) {
    if ($rows.Count -eq 0) {
        return $false
    }
    $names = $rows[0].PSObject.Properties.Name
    return (Test-ExtractionCsv $rows) -and $names -contains "x_pixel" -and $names -contains "y_pixel"
}

function Get-NiceBounds([double]$min, [double]$max, [bool]$includeZero) {
    if ([double]::IsNaN($min) -or [double]::IsInfinity($min) -or [double]::IsNaN($max) -or [double]::IsInfinity($max)) {
        return [pscustomobject]@{ Min = 0.0; Max = 1.0 }
    }
    if ($includeZero) {
        if ($min -gt 0) { $min = 0.0 }
        if ($max -lt 0) { $max = 0.0 }
    }
    if ([Math]::Abs($max - $min) -lt 1e-12) {
        $min -= 0.5
        $max += 0.5
    }
    $pad = ($max - $min) * 0.06
    return [pscustomobject]@{ Min = $min - $pad; Max = $max + $pad }
}

function New-GraphicsTarget([string]$OutputPath, [int]$TargetWidth, [int]$TargetHeight) {
    $extension = [System.IO.Path]::GetExtension($OutputPath).ToLowerInvariant()
    if ($extension -eq ".emf") {
        $referenceBitmap = [System.Drawing.Bitmap]::new(1, 1)
        $referenceGraphics = [System.Drawing.Graphics]::FromImage($referenceBitmap)
        $referenceHdc = $referenceGraphics.GetHdc()
        $frame = [System.Drawing.RectangleF]::new(0, 0, $TargetWidth, $TargetHeight)
        $metafile = [System.Drawing.Imaging.Metafile]::new(
            $OutputPath,
            $referenceHdc,
            $frame,
            [System.Drawing.Imaging.MetafileFrameUnit]::Pixel,
            [System.Drawing.Imaging.EmfType]::EmfOnly
        )
        $graphics = [System.Drawing.Graphics]::FromImage($metafile)
        return [pscustomobject]@{
            Graphics = $graphics
            Bitmap = $null
            Metafile = $metafile
            ReferenceBitmap = $referenceBitmap
            ReferenceGraphics = $referenceGraphics
            ReferenceHdc = $referenceHdc
            IsEmf = $true
            OutputPath = $OutputPath
        }
    }

    $bitmap = [System.Drawing.Bitmap]::new($TargetWidth, $TargetHeight)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    return [pscustomobject]@{
        Graphics = $graphics
        Bitmap = $bitmap
        Metafile = $null
        ReferenceBitmap = $null
        ReferenceGraphics = $null
        ReferenceHdc = [System.IntPtr]::Zero
        IsEmf = $false
        OutputPath = $OutputPath
    }
}

function Close-GraphicsTarget([object]$Target) {
    if ($Target.IsEmf) {
        $Target.Graphics.Dispose()
        $Target.Metafile.Dispose()
        if ($Target.ReferenceHdc -ne [System.IntPtr]::Zero) {
            $Target.ReferenceGraphics.ReleaseHdc($Target.ReferenceHdc)
        }
        $Target.ReferenceGraphics.Dispose()
        $Target.ReferenceBitmap.Dispose()
    } else {
        $Target.Bitmap.Save($Target.OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
        $Target.Graphics.Dispose()
        $Target.Bitmap.Dispose()
    }
}

function Convert-EmfToPng([string]$EmfPath, [string]$PngPath, [int]$TargetWidth, [int]$TargetHeight) {
    $image = [System.Drawing.Image]::FromFile($EmfPath)
    $bitmap = [System.Drawing.Bitmap]::new($TargetWidth, $TargetHeight)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $graphics.Clear([System.Drawing.Color]::White)
        $graphics.DrawImage($image, 0, 0, $TargetWidth, $TargetHeight)
        $bitmap.Save($PngPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
        $image.Dispose()
    }
}

function Get-ColorForSeries([string]$ColorGroup, [int]$Index) {
    switch -Regex ($ColorGroup) {
        "red" { return [System.Drawing.Color]::FromArgb(230, 30, 30) }
        "blue|purple" { return [System.Drawing.Color]::FromArgb(65, 75, 245) }
        "green" { return [System.Drawing.Color]::FromArgb(40, 150, 80) }
        "orange|yellow" { return [System.Drawing.Color]::FromArgb(235, 145, 35) }
        "cyan" { return [System.Drawing.Color]::FromArgb(20, 150, 180) }
        "black" { return [System.Drawing.Color]::Black }
    }
    $palette = @(
        [System.Drawing.Color]::FromArgb(40, 70, 180),
        [System.Drawing.Color]::FromArgb(200, 60, 45),
        [System.Drawing.Color]::FromArgb(40, 135, 90),
        [System.Drawing.Color]::FromArgb(160, 80, 170),
        [System.Drawing.Color]::FromArgb(210, 125, 30)
    )
    return $palette[$Index % $palette.Count]
}

function Get-SeriesFromCsv([object[]]$Rows) {
    $series = [System.Collections.Generic.List[object]]::new()
    if (Test-ExtractionCsv $Rows) {
        $groups = $Rows | Group-Object curve_id
        $idx = 0
        foreach ($group in $groups) {
            $points = [System.Collections.Generic.List[object]]::new()
            $ordered = $group.Group | Sort-Object {
                $order = Get-DoubleValue $_.point_order
                if ($null -eq $order) { return 0.0 }
                return $order
            }
            foreach ($row in $ordered) {
                $x = Get-DoubleValue $row.x
                $y = Get-DoubleValue $row.y
                if ($null -ne $x -and $null -ne $y) {
                    $points.Add([pscustomobject]@{ X = $x; Y = $y })
                }
            }
            if ($points.Count -gt 1) {
                $colorGroup = [string]($group.Group | Select-Object -First 1).color_group
                $series.Add([pscustomobject]@{
                    Name = [string]$group.Name
                    ColorGroup = $colorGroup
                    Points = $points.ToArray()
                    Index = $idx
                })
                $idx++
            }
        }
        return $series.ToArray()
    }

    if ($Rows.Count -eq 0) {
        return @()
    }
    $columns = @($Rows[0].PSObject.Properties.Name)
    if ($columns.Count -lt 2) {
        return @()
    }

    $xColumn = $columns[0]
    $idx = 0
    foreach ($yColumn in $columns[1..($columns.Count - 1)]) {
        if ($yColumn -match "(?i)(^|_)err(or)?$|err") {
            continue
        }
        $points = [System.Collections.Generic.List[object]]::new()
        foreach ($row in $Rows) {
            $x = Get-DoubleValue $row.$xColumn
            $y = Get-DoubleValue $row.$yColumn
            if ($null -ne $x -and $null -ne $y) {
                $points.Add([pscustomobject]@{ X = $x; Y = $y })
            }
        }
        if ($points.Count -gt 1) {
            $series.Add([pscustomobject]@{
                Name = [string]$yColumn
                ColorGroup = ""
                Points = $points.ToArray()
                Index = $idx
            })
            $idx++
        }
    }
    return $series.ToArray()
}

function Get-PixelSeriesFromCsv([object[]]$Rows) {
    $series = [System.Collections.Generic.List[object]]::new()
    if (-not (Test-ExtractionPixelCsv $Rows)) {
        return @()
    }

    $groups = $Rows | Group-Object curve_id
    $idx = 0
    foreach ($group in $groups) {
        $points = [System.Collections.Generic.List[object]]::new()
        $ordered = $group.Group | Sort-Object {
            $order = Get-DoubleValue $_.point_order
            if ($null -eq $order) { return 0.0 }
            return $order
        }
        foreach ($row in $ordered) {
            $x = Get-DoubleValue $row.x_pixel
            $y = Get-DoubleValue $row.y_pixel
            if ($null -ne $x -and $null -ne $y) {
                $points.Add([pscustomobject]@{ X = $x; Y = $y })
            }
        }
        if ($points.Count -gt 1) {
            $colorGroup = [string]($group.Group | Select-Object -First 1).color_group
            $series.Add([pscustomobject]@{
                Name = [string]$group.Name
                ColorGroup = $colorGroup
                Points = $points.ToArray()
                Index = $idx
            })
            $idx++
        }
    }
    return $series.ToArray()
}

function Get-SourceImagePathForCsv([object[]]$Rows, [string]$FigureName, [string]$SourceDir) {
    $candidates = [System.Collections.Generic.List[string]]::new()
    if ($Rows.Count -gt 0 -and $Rows[0].PSObject.Properties.Name -contains "image_name") {
        $imageName = [string]$Rows[0].image_name
        if (-not [string]::IsNullOrWhiteSpace($imageName)) {
            $candidates.Add((Join-Path $SourceDir $imageName))
        }
    }
    $candidates.Add((Join-Path $SourceDir "$FigureName.png"))
    $candidates.Add((Join-Path $SourceDir "$FigureName.jpg"))
    $candidates.Add((Join-Path $SourceDir "$FigureName.jpeg"))

    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) {
            return (Resolve-Path -LiteralPath $candidate).Path
        }
    }
    return $null
}

function Render-ExtractionOverlayCsv([object[]]$Rows, [string]$SourceImagePath, [string]$EmfPath, [string]$PngPath) {
    $series = @(Get-PixelSeriesFromCsv $Rows)
    if ($series.Count -eq 0) {
        throw "No pixel-coordinate series found."
    }

    $sourceBitmap = [System.Drawing.Bitmap]::FromFile($SourceImagePath)
    $baseBitmap = [System.Drawing.Bitmap]::new($sourceBitmap.Width, $sourceBitmap.Height, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
    $baseGraphics = [System.Drawing.Graphics]::FromImage($baseBitmap)
    try {
        $baseGraphics.Clear([System.Drawing.Color]::White)
        $baseGraphics.DrawImage($sourceBitmap, 0, 0, $sourceBitmap.Width, $sourceBitmap.Height)
    } finally {
        $baseGraphics.Dispose()
    }
    for ($y = 0; $y -lt $sourceBitmap.Height; $y++) {
        for ($x = 0; $x -lt $sourceBitmap.Width; $x++) {
            $pixel = $sourceBitmap.GetPixel($x, $y)
            if ($pixel.A -lt 245) {
                $baseBitmap.SetPixel($x, $y, [System.Drawing.Color]::White)
            }
        }
    }
    $targetWidth = [int]($sourceBitmap.Width * $Scale)
    $targetHeight = [int]($sourceBitmap.Height * $Scale)

    function Draw-Content([object]$Graphics) {
        $g = $Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.PixelOffsetMode = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear([System.Drawing.Color]::White)
        $dest = [System.Drawing.Rectangle]::new(0, 0, $targetWidth, $targetHeight)
        $g.DrawImage($baseBitmap, $dest)

        if ($OverlayCsvCurves) {
            foreach ($item in $series) {
                $color = Get-ColorForSeries $item.ColorGroup $item.Index
                $width = [single][Math]::Max(1.0, $CurveWidth)
                $pen = [System.Drawing.Pen]::new($color, $width)
                $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
                $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
                $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
                try {
                    $pointArray = New-Object System.Drawing.PointF[] $item.Points.Count
                    for ($i = 0; $i -lt $item.Points.Count; $i++) {
                        $pointArray[$i] = [System.Drawing.PointF]::new(
                            [single](($item.Points[$i].X + 0.5) * $Scale),
                            [single](($item.Points[$i].Y + 0.5) * $Scale)
                        )
                    }
                    if ($pointArray.Count -gt 1) {
                        $g.DrawLines($pen, $pointArray)
                    }
                } finally {
                    $pen.Dispose()
                }
            }
        }
    }

    try {
        $target = New-GraphicsTarget $EmfPath $targetWidth $targetHeight
        try {
            Draw-Content $target.Graphics
        } finally {
            Close-GraphicsTarget $target
        }

        try {
            Convert-EmfToPng $EmfPath $PngPath $targetWidth $targetHeight
        } catch {
            $pngTarget = New-GraphicsTarget $PngPath $targetWidth $targetHeight
            try {
                Draw-Content $pngTarget.Graphics
            } finally {
                Close-GraphicsTarget $pngTarget
            }
        }
    } finally {
        $baseBitmap.Dispose()
        $sourceBitmap.Dispose()
    }
}

function Render-GenericCsv([string]$CsvPath, [string]$EmfPath, [string]$PngPath, [string]$FigureName) {
    $rows = @(Import-Csv -LiteralPath $CsvPath)
    $series = @(Get-SeriesFromCsv $rows)
    if ($series.Count -eq 0) {
        throw "No plottable series found."
    }

    $allX = [System.Collections.Generic.List[double]]::new()
    $allY = [System.Collections.Generic.List[double]]::new()
    foreach ($item in $series) {
        foreach ($point in $item.Points) {
            $allX.Add($point.X)
            $allY.Add($point.Y)
        }
    }
    $xStats = $allX | Measure-Object -Minimum -Maximum
    $yStats = $allY | Measure-Object -Minimum -Maximum
    $xBounds = Get-NiceBounds $xStats.Minimum $xStats.Maximum $true
    $yBounds = Get-NiceBounds $yStats.Minimum $yStats.Maximum $true

    $plotLeft = 125
    $plotTop = 95
    $plotRight = 60
    $plotBottom = 95
    $plotWidth = $Width - $plotLeft - $plotRight
    $plotHeight = $Height - $plotTop - $plotBottom

    function Map-X([double]$x) {
        return [single]($plotLeft + (($x - $xBounds.Min) / ($xBounds.Max - $xBounds.Min)) * $plotWidth)
    }
    function Map-Y([double]$y) {
        return [single]($plotTop + (1.0 - (($y - $yBounds.Min) / ($yBounds.Max - $yBounds.Min))) * $plotHeight)
    }

    function Draw-Content([object]$Graphics) {
        $g = $Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $g.Clear([System.Drawing.Color]::White)

        $axisPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 1.8)
        $tickPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 1.2)
        $brush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::Black)
        $font = [System.Drawing.Font]::new("Times New Roman", 18, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
        $titleFont = [System.Drawing.Font]::new("Times New Roman", 22, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
        $legendFont = [System.Drawing.Font]::new("Times New Roman", 15, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)

        $left = [single]$plotLeft
        $right = [single]($plotLeft + $plotWidth)
        $top = [single]$plotTop
        $bottom = [single]($plotTop + $plotHeight)

        $g.DrawRectangle($axisPen, $left, $top, [single]$plotWidth, [single]$plotHeight)
        $titleSize = $g.MeasureString($FigureName, $titleFont)
        $g.DrawString($FigureName, $titleFont, $brush, [single](($Width - $titleSize.Width) / 2), 22)

        for ($i = 0; $i -le 5; $i++) {
            $xValue = $xBounds.Min + ($xBounds.Max - $xBounds.Min) * $i / 5.0
            $x = Map-X $xValue
            $g.DrawLine($tickPen, $x, $bottom, $x, [single]($bottom + 8))
            $label = "{0:g4}" -f $xValue
            $size = $g.MeasureString($label, $font)
            $g.DrawString($label, $font, $brush, [single]($x - $size.Width / 2), [single]($bottom + 10))
        }

        for ($i = 0; $i -le 5; $i++) {
            $yValue = $yBounds.Min + ($yBounds.Max - $yBounds.Min) * $i / 5.0
            $y = Map-Y $yValue
            $g.DrawLine($tickPen, [single]($left - 8), $y, $left, $y)
            $label = "{0:g4}" -f $yValue
            $size = $g.MeasureString($label, $font)
            $g.DrawString($label, $font, $brush, [single]($left - $size.Width - 12), [single]($y - $size.Height / 2))
        }

        $legendX = [single]($right - 210)
        $legendY = [single]($top + 18)
        foreach ($item in $series) {
            $color = Get-ColorForSeries $item.ColorGroup $item.Index
            $pen = [System.Drawing.Pen]::new($color, [single]$CurveWidth)
            $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
            $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
            $pen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
            try {
                $pointArray = New-Object System.Drawing.PointF[] $item.Points.Count
                for ($i = 0; $i -lt $item.Points.Count; $i++) {
                    $pointArray[$i] = [System.Drawing.PointF]::new((Map-X $item.Points[$i].X), (Map-Y $item.Points[$i].Y))
                }
                if ($pointArray.Count -gt 1) {
                    $g.DrawLines($pen, $pointArray)
                }
                $g.DrawLine($pen, $legendX, $legendY, [single]($legendX + 34), $legendY)
                $legendName = [string]$item.Name
                if ($legendName.Length -gt 22) {
                    $legendName = $legendName.Substring(0, 22)
                }
                $g.DrawString($legendName, $legendFont, $brush, [single]($legendX + 42), [single]($legendY - 10))
                $legendY += 22
            } finally {
                $pen.Dispose()
            }
        }

        $axisPen.Dispose()
        $tickPen.Dispose()
        $brush.Dispose()
        $font.Dispose()
        $titleFont.Dispose()
        $legendFont.Dispose()
    }

    $target = New-GraphicsTarget $EmfPath $Width $Height
    try {
        Draw-Content $target.Graphics
    } finally {
        Close-GraphicsTarget $target
    }

    try {
        Convert-EmfToPng $EmfPath $PngPath $Width $Height
    } catch {
        $pngTarget = New-GraphicsTarget $PngPath $Width $Height
        try {
            Draw-Content $pngTarget.Graphics
        } finally {
            Close-GraphicsTarget $pngTarget
        }
    }
}

function Invoke-ProjectRenderer([string]$RendererPath, [string]$CsvPath, [string]$EmfPath, [string]$PngPath) {
    $scriptText = Get-Content -LiteralPath $RendererPath -Raw

    if ($scriptText -match "\`$EmfPath" -and $scriptText -match "\`$PngPath") {
        & powershell -ExecutionPolicy Bypass -File $RendererPath -CsvPath $CsvPath -EmfPath $EmfPath -PngPath $PngPath | Write-Host
        return
    }

    if ($scriptText -match "\`$OutputPath") {
        & powershell -ExecutionPolicy Bypass -File $RendererPath -CsvPath $CsvPath -OutputPath $EmfPath | Write-Host
        & powershell -ExecutionPolicy Bypass -File $RendererPath -CsvPath $CsvPath -OutputPath $PngPath | Write-Host
        return
    }

    & powershell -ExecutionPolicy Bypass -File $RendererPath | Write-Host
}

if ([string]::IsNullOrWhiteSpace($ProjectRoot)) {
    $ProjectRoot = Join-Path $PSScriptRoot ".."
}
$ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot).Path
$csvDir = Join-Path $ProjectRoot "02_extracted_data\csv_for_origin"
$sourceDir = Join-Path $ProjectRoot "01_origin_images"
$emfDir = Join-Path $ProjectRoot "04_figures_origin\emf"
$pngDir = Join-Path $ProjectRoot "04_figures_origin\png"
$projectScriptsDir = Join-Path $ProjectRoot "scripts"
$reportDir = Join-Path $ProjectRoot "04_figures_origin\reports"
$reportPath = Join-Path $reportDir "export_report.csv"

New-Item -ItemType Directory -Force -Path $emfDir, $pngDir, $reportDir | Out-Null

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

if ($FigureId -and $FigureId.Count -gt 0) {
    $csvFiles = foreach ($id in $FigureId) {
        $path = Join-Path $csvDir "$id.csv"
        if (-not (Test-Path -LiteralPath $path)) {
            throw "CSV not found: $path"
        }
        Get-Item -LiteralPath $path
    }
} else {
    $csvFiles = Get-ChildItem -LiteralPath $csvDir -Filter "*.csv" | Where-Object { $_.BaseName -notlike "_*" }
}

if (-not $All -and (-not $FigureId -or $FigureId.Count -eq 0)) {
    Write-Host "No -FigureId was supplied; defaulting to all CSV files. Use -FigureId for a focused run."
}

$report = [System.Collections.Generic.List[object]]::new()
foreach ($csv in $csvFiles) {
    $figure = $csv.BaseName
    $emfPath = Join-Path $emfDir "${figure}_final.emf"
    $pngPath = Join-Path $pngDir "${figure}_final_emf_check.png"
    $rendererPath = Join-Path $projectScriptsDir "render_${figure}_plot.ps1"

    if ((Test-Path -LiteralPath $emfPath) -and (Test-Path -LiteralPath $pngPath) -and -not $Force) {
        Write-Host "SKIP $figure (outputs exist; use -Force to overwrite)"
        $report.Add([pscustomobject]@{ figure = $figure; status = "skipped"; method = ""; emf = (Convert-ToProjectRelative $emfPath); png = (Convert-ToProjectRelative $pngPath); message = "outputs exist" })
        continue
    }

    try {
        if (Test-Path -LiteralPath $rendererPath) {
            Write-Host "RENDER $figure using project renderer"
            Invoke-ProjectRenderer $rendererPath $csv.FullName $emfPath $pngPath
            $method = "project-renderer"
        } else {
            $rows = @(Import-Csv -LiteralPath $csv.FullName)
            $sourceImagePath = Get-SourceImagePathForCsv $rows $figure $sourceDir
            if ((Test-ExtractionPixelCsv $rows) -and $sourceImagePath) {
                Write-Host "RENDER $figure using source-overlay renderer"
                Render-ExtractionOverlayCsv $rows $sourceImagePath $emfPath $pngPath
                $method = "source-overlay"
            } else {
                Write-Host "RENDER $figure using generic renderer"
                Render-GenericCsv $csv.FullName $emfPath $pngPath $figure
                $method = "generic"
            }
        }
        $report.Add([pscustomobject]@{ figure = $figure; status = "ok"; method = $method; emf = (Convert-ToProjectRelative $emfPath); png = (Convert-ToProjectRelative $pngPath); message = "" })
    } catch {
        Write-Warning "FAILED $figure : $($_.Exception.Message)"
        $report.Add([pscustomobject]@{ figure = $figure; status = "failed"; method = ""; emf = (Convert-ToProjectRelative $emfPath); png = (Convert-ToProjectRelative $pngPath); message = $_.Exception.Message })
    }
}

$report | Export-Csv -LiteralPath $reportPath -NoTypeInformation -Encoding UTF8
Write-Host "Report: $reportPath"
