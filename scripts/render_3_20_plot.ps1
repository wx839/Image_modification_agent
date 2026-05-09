param(
    [string]$CsvPath = "",
    [string]$SourceImagePath = "",
    [string]$EmfPath = "",
    [string]$PngPath = "",
    [int]$Scale = 4,
    [double]$CurveWidth = 5.2
)

$ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($CsvPath)) {
    $CsvPath = Join-Path $ProjectRoot "02_extracted_data\csv_for_origin\3_20.csv"
}
if ([string]::IsNullOrWhiteSpace($SourceImagePath)) {
    $SourceImagePath = Join-Path $ProjectRoot "01_origin_images\3_20.png"
}
if ([string]::IsNullOrWhiteSpace($EmfPath)) {
    $EmfPath = Join-Path $ProjectRoot "04_figures_origin\emf\3_20_final.emf"
}
if ([string]::IsNullOrWhiteSpace($PngPath)) {
    $PngPath = Join-Path $ProjectRoot "04_figures_origin\png\3_20_final_emf_check.png"
}

Add-Type -AssemblyName System.Drawing

$culture = [System.Globalization.CultureInfo]::InvariantCulture

function Get-Double([object]$value) {
    return [double]::Parse([string]$value, $culture)
}

function Get-AxisFit([object[]]$rows, [string]$valueName, [string]$pixelName) {
    $groups = @{}
    foreach ($row in $rows) {
        $pixel = Get-Double $row.$pixelName
        $value = Get-Double $row.$valueName
        if (-not $groups.ContainsKey($pixel)) {
            $groups[$pixel] = [System.Collections.Generic.List[double]]::new()
        }
        $groups[$pixel].Add($value)
    }

    $points = foreach ($key in $groups.Keys) {
        $values = $groups[$key]
        [pscustomobject]@{
            Pixel = [double]$key
            Value = ($values | Measure-Object -Average).Average
        }
    }

    $n = $points.Count
    $sumX = 0.0
    $sumY = 0.0
    $sumXY = 0.0
    $sumXX = 0.0
    foreach ($point in $points) {
        $sumX += $point.Pixel
        $sumY += $point.Value
        $sumXY += $point.Pixel * $point.Value
        $sumXX += $point.Pixel * $point.Pixel
    }

    $denom = $n * $sumXX - $sumX * $sumX
    if ([Math]::Abs($denom) -lt 1e-9) {
        throw "Cannot calculate axis fit for $valueName/$pixelName."
    }
    $slope = ($n * $sumXY - $sumX * $sumY) / $denom
    $intercept = ($sumY - $slope * $sumX) / $n

    return [pscustomobject]@{
        Slope = $slope
        Intercept = $intercept
    }
}

function Get-PixelForValue([object]$fit, [double]$value) {
    return ($value - $fit.Intercept) / $fit.Slope
}

function Test-IsRed([System.Drawing.Color]$color) {
    return $color.R -gt 120 -and ($color.R - $color.G) -gt 25 -and ($color.R - $color.B) -gt 25
}

function Test-IsBlue([System.Drawing.Color]$color) {
    return $color.B -gt 120 -and ($color.B - $color.R) -gt 10 -and ($color.B - $color.G) -gt 10
}

function Get-SourceCurvePoints(
    [string]$imagePath,
    [int]$panelX0,
    [int]$panelY0,
    [int]$panelX1,
    [int]$panelY1,
    [string]$colorName
) {
    $bitmap = [System.Drawing.Bitmap]::FromFile($imagePath)
    try {
        $buckets = @{}
        for ($y = $panelY0; $y -le $panelY1; $y++) {
            for ($x = $panelX0; $x -le $panelX1; $x++) {
                $insideLegend = $x -ge 155 -and $x -le 226 -and $y -ge 50 -and $y -le 88
                if ($insideLegend) {
                    continue
                }
                $color = $bitmap.GetPixel($x, $y)
                $isMatch = $false
                if ($colorName -eq "red") {
                    $isMatch = Test-IsRed $color
                } elseif ($colorName -eq "blue") {
                    $isMatch = Test-IsBlue $color
                }
                if (-not $isMatch) {
                    continue
                }
                if (-not $buckets.ContainsKey($y)) {
                    $buckets[$y] = [System.Collections.Generic.List[double]]::new()
                }
                $buckets[$y].Add([double]$x)
            }
        }

        $points = [System.Collections.Generic.List[object]]::new()
        foreach ($key in ($buckets.Keys | Sort-Object {[int]$_})) {
            $xs = $buckets[$key]
            if ($xs.Count -lt 1) {
                continue
            }
            $avgX = ($xs | Measure-Object -Average).Average
            $points.Add([pscustomobject]@{ X = $avgX; Y = [double]$key })
        }
        return $points.ToArray()
    } finally {
        $bitmap.Dispose()
    }
}

function Convert-ToPointArray([object[]]$points, [double]$scaleX, [double]$scaleY) {
    $array = New-Object System.Drawing.PointF[] $points.Count
    for ($i = 0; $i -lt $points.Count; $i++) {
        $array[$i] = [System.Drawing.PointF]::new(
            [single](($points[$i].X + 0.5) * $scaleX),
            [single](($points[$i].Y + 0.5) * $scaleY)
        )
    }
    return $array
}

function New-GraphicsTarget([string]$outputPath, [int]$width, [int]$height) {
    $extension = [System.IO.Path]::GetExtension($outputPath).ToLowerInvariant()
    if ($extension -eq ".emf") {
        $referenceBitmap = [System.Drawing.Bitmap]::new(1, 1)
        $referenceGraphics = [System.Drawing.Graphics]::FromImage($referenceBitmap)
        $referenceHdc = $referenceGraphics.GetHdc()
        $frame = [System.Drawing.RectangleF]::new(0, 0, $width, $height)
        $metafile = [System.Drawing.Imaging.Metafile]::new(
            $outputPath,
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
            OutputPath = $outputPath
        }
    }

    $bitmap = [System.Drawing.Bitmap]::new($width, $height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    return [pscustomobject]@{
        Graphics = $graphics
        Bitmap = $bitmap
        Metafile = $null
        ReferenceBitmap = $null
        ReferenceGraphics = $null
        ReferenceHdc = [System.IntPtr]::Zero
        IsEmf = $false
        OutputPath = $outputPath
    }
}

function Close-GraphicsTarget([object]$target) {
    if ($target.IsEmf) {
        $target.Graphics.Dispose()
        $target.Metafile.Dispose()
        if ($target.ReferenceHdc -ne [System.IntPtr]::Zero) {
            $target.ReferenceGraphics.ReleaseHdc($target.ReferenceHdc)
        }
        $target.ReferenceGraphics.Dispose()
        $target.ReferenceBitmap.Dispose()
    } else {
        $target.Bitmap.Save($target.OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
        $target.Graphics.Dispose()
        $target.Bitmap.Dispose()
    }
}

function Render-Plot([string]$outputPath) {
    $rows = @(Import-Csv -LiteralPath $CsvPath)
    if ($rows.Count -eq 0) {
        throw "CSV has no rows: $CsvPath"
    }

    $sourceBitmap = [System.Drawing.Bitmap]::FromFile($SourceImagePath)
    $sourceWidth = $sourceBitmap.Width
    $sourceHeight = $sourceBitmap.Height
    $sourceBitmap.Dispose()

    $width = $sourceWidth * $Scale
    $height = $sourceHeight * $Scale
    $scaleX = $width / $sourceWidth
    $scaleY = $height / $sourceHeight

    $firstRow = $rows[0]
    $panelX0 = [int](Get-Double $firstRow.panel_x0)
    $panelY0 = [int](Get-Double $firstRow.panel_y0)
    $panelX1 = [int](Get-Double $firstRow.panel_x1)
    $panelY1 = [int](Get-Double $firstRow.panel_y1)

    $xFit = Get-AxisFit $rows "x" "x_pixel"
    $yFit = Get-AxisFit $rows "y" "y_pixel"
    $axisX = Get-PixelForValue $xFit 0.0
    $axisY = Get-PixelForValue $yFit 0.0
    $xAxisRight = [Math]::Max($panelX1, (Get-PixelForValue $xFit 2200.0))
    $yAxisBottom = Get-PixelForValue $yFit -140.0

    $redPoints = Get-SourceCurvePoints $SourceImagePath $panelX0 $panelY0 $panelX1 $panelY1 "red"
    $bluePoints = Get-SourceCurvePoints $SourceImagePath $panelX0 $panelY0 $panelX1 $panelY1 "blue"

    $outDir = Split-Path -Parent $outputPath
    if ($outDir) {
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    }

    $target = New-GraphicsTarget $outputPath $width $height
    $g = $target.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
    $g.Clear([System.Drawing.Color]::White)

    $axisPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, [single](1.2 * $Scale))
    $tickPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, [single](1.0 * $Scale))
    $redPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(255, 20, 20), [single]$CurveWidth)
    $bluePen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(70, 70, 255), [single]$CurveWidth)
    $legendBorderPen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(185, 185, 185), [single](1.0 * $Scale))
    $brush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::Black)
    $legendBrush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 255, 255))

    $redPen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $redPen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $redPen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
    $bluePen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
    $bluePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $bluePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round

    $titleFont = [System.Drawing.Font]::new("SimSun", [single](10.5 * $Scale), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $axisFont = [System.Drawing.Font]::new("SimSun", [single](10.0 * $Scale), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $tickFont = [System.Drawing.Font]::new("Times New Roman", [single](8.6 * $Scale), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
    $legendFont = [System.Drawing.Font]::new("SimSun", [single](10.0 * $Scale), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)

    function MX([double]$x) { return [single]($x * $scaleX) }
    function MY([double]$y) { return [single]($y * $scaleY) }

    $left = MX $axisX
    $right = MX $xAxisRight
    $top = MY $axisY
    $bottom = MY $yAxisBottom

    $g.DrawLine($axisPen, $left, $top, $right, $top)
    $g.DrawLine($axisPen, $left, $top, $left, $bottom)

    $tickLen = 4.0 * $Scale
    foreach ($xTick in 500, 1000, 1500, 2000) {
        $tickX = MX (Get-PixelForValue $xFit ([double]$xTick))
        $g.DrawLine($tickPen, $tickX, $top, $tickX, [single]($top + $tickLen))
        $label = [string]$xTick
        $size = $g.MeasureString($label, $tickFont)
        $g.DrawString($label, $tickFont, $brush, [single]($tickX - $size.Width / 2), [single]($top + 3.0 * $Scale))
    }

    foreach ($yTick in 0, -20, -40, -60, -80, -100, -120, -140) {
        $tickY = MY (Get-PixelForValue $yFit ([double]$yTick))
        $g.DrawLine($tickPen, $left, $tickY, [single]($left + $tickLen), $tickY)
        $label = [string]$yTick
        $size = $g.MeasureString($label, $tickFont)
        $g.DrawString($label, $tickFont, $brush, [single]($left - $size.Width - 4.0 * $Scale), [single]($tickY - $size.Height / 2))
    }

    $xTitle = (-join @([char]0x627F, [char]0x8F7D, [char]0x529B)) + " (N)"
    $xTitleSize = $g.MeasureString($xTitle, $titleFont)
    $xTitleX = ($left + $right - $xTitleSize.Width) / 2
    $g.DrawString($xTitle, $titleFont, $brush, [single]$xTitleX, [single](2.0 * $Scale))

    $yTitle = (-join @([char]0x5165, [char]0x571F, [char]0x6DF1, [char]0x5EA6)) + " (cm)"
    $state = $g.Save()
    $g.TranslateTransform([single](13.0 * $Scale), [single](($top + $bottom) / 2))
    $g.RotateTransform(-90)
    $yTitleSize = $g.MeasureString($yTitle, $axisFont)
    $g.DrawString($yTitle, $axisFont, $brush, [single](-$yTitleSize.Width / 2), [single](-$yTitleSize.Height / 2))
    $g.Restore($state)

    if ($redPoints.Count -gt 1) {
        $g.DrawLines($redPen, (Convert-ToPointArray $redPoints $scaleX $scaleY))
    }
    if ($bluePoints.Count -gt 1) {
        $g.DrawLines($bluePen, (Convert-ToPointArray $bluePoints $scaleX $scaleY))
    }

    $legendLeft = MX 155.0
    $legendTop = MY 48.0
    $legendWidth = 72.0 * $Scale
    $legendHeight = 40.0 * $Scale
    $g.FillRectangle($legendBrush, $legendLeft, $legendTop, [single]$legendWidth, [single]$legendHeight)
    $g.DrawRectangle($legendBorderPen, $legendLeft, $legendTop, [single]$legendWidth, [single]$legendHeight)

    $g.DrawLine($redPen, (MX 164.0), (MY 61.5), (MX 184.0), (MY 61.5))
    $g.DrawLine($bluePen, (MX 164.0), (MY 78.0), (MX 184.0), (MY 78.0))
    $legendRed = -join @([char]0x8BD5, [char]0x9A8C, [char]0x5256, [char]0x7EBF)
    $legendBlue = -join @([char]0x7406, [char]0x8BBA, [char]0x8BA1, [char]0x7B97)
    $g.DrawString($legendRed, $legendFont, $brush, (MX 187.0), (MY 53.0))
    $g.DrawString($legendBlue, $legendFont, $brush, (MX 187.0), (MY 70.0))

    $axisPen.Dispose()
    $tickPen.Dispose()
    $redPen.Dispose()
    $bluePen.Dispose()
    $legendBorderPen.Dispose()
    $brush.Dispose()
    $legendBrush.Dispose()
    $titleFont.Dispose()
    $axisFont.Dispose()
    $tickFont.Dispose()
    $legendFont.Dispose()

    Close-GraphicsTarget $target

    return [pscustomobject]@{
        Width = $width
        Height = $height
        RedPointCount = $redPoints.Count
        BluePointCount = $bluePoints.Count
    }
}

function Convert-EmfToPng([string]$emfPath, [string]$pngPath, [int]$width, [int]$height) {
    $outDir = Split-Path -Parent $pngPath
    if ($outDir) {
        New-Item -ItemType Directory -Force -Path $outDir | Out-Null
    }

    $image = [System.Drawing.Image]::FromFile($emfPath)
    $bitmap = [System.Drawing.Bitmap]::new($width, $height)
    $graphics = [System.Drawing.Graphics]::FromImage($bitmap)
    try {
        $graphics.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        $graphics.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
        $graphics.Clear([System.Drawing.Color]::White)
        $graphics.DrawImage($image, 0, 0, $width, $height)
        $bitmap.Save($pngPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $graphics.Dispose()
        $bitmap.Dispose()
        $image.Dispose()
    }
}

$result = Render-Plot $EmfPath
try {
    Convert-EmfToPng $EmfPath $PngPath $result.Width $result.Height
} catch {
    Write-Warning "Could not rasterize EMF directly; rendering PNG with the same drawing routine. $($_.Exception.Message)"
    Render-Plot $PngPath | Out-Null
}

Write-Host "Rendered EMF: $EmfPath"
Write-Host "Rendered check PNG: $PngPath"
Write-Host "Canvas: $($result.Width)x$($result.Height), red points: $($result.RedPointCount), blue points: $($result.BluePointCount)"
