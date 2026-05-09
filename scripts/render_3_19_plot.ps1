param(
    [string]$CsvPath = "",
    [string]$OutputPath = "",
    [int]$Width = 1000,
    [int]$Height = 620,
    [double]$CurveWidth = 4.2,
    [int]$SmoothWindow = 17,
    [double]$SplineTension = 0.3
)

$ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($CsvPath)) {
    $CsvPath = Join-Path $ProjectRoot "02_extracted_data\csv_for_origin\3_19.csv"
}
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
    $OutputPath = Join-Path $ProjectRoot "04_figures_origin\png\3_19_final_emf_check.png"
}

Add-Type -AssemblyName System.Drawing

$culture = [System.Globalization.CultureInfo]::InvariantCulture
$rows = Import-Csv -LiteralPath $CsvPath
$points = foreach ($row in $rows) {
    [pscustomobject]@{
        X = [double]::Parse($row.x_kPa, $culture)
        Y = [double]::Parse($row.depth_cm, $culture)
    }
}

$outDir = Split-Path -Parent $OutputPath
if ($outDir) {
    New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}

$extension = [System.IO.Path]::GetExtension($OutputPath).ToLowerInvariant()
$bmp = $null
$metafile = $null
$referenceBitmap = $null
$referenceGraphics = $null
$referenceHdc = [System.IntPtr]::Zero

if ($extension -eq ".emf") {
    $referenceBitmap = [System.Drawing.Bitmap]::new(1, 1)
    $referenceGraphics = [System.Drawing.Graphics]::FromImage($referenceBitmap)
    $referenceHdc = $referenceGraphics.GetHdc()
    $frame = [System.Drawing.RectangleF]::new(0, 0, $Width, $Height)
    $metafile = [System.Drawing.Imaging.Metafile]::new(
        $OutputPath,
        $referenceHdc,
        $frame,
        [System.Drawing.Imaging.MetafileFrameUnit]::Pixel,
        [System.Drawing.Imaging.EmfType]::EmfOnly
    )
    $g = [System.Drawing.Graphics]::FromImage($metafile)
} else {
    $bmp = [System.Drawing.Bitmap]::new($Width, $Height)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
}

$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::ClearTypeGridFit
$g.Clear([System.Drawing.Color]::White)

$plotLeft = 145
$plotTop = 88
$plotRight = 72
$plotBottom = 86
$plotWidth = $Width - $plotLeft - $plotRight
$plotHeight = $Height - $plotTop - $plotBottom

$xMin = 0.0
$xMax = 10.0
$yMin = 0.0
$yMax = 35.0

function Convert-X([double]$x) {
    return [single]($plotLeft + (($x - $xMin) / ($xMax - $xMin)) * $plotWidth)
}

function Convert-Y([double]$y) {
    return [single]($plotTop + (($y - $yMin) / ($yMax - $yMin)) * $plotHeight)
}

function Smooth-DataPoints([object[]]$sourcePoints, [int]$window) {
    if ($window -lt 3 -or $sourcePoints.Count -lt 3) {
        return $sourcePoints
    }

    if ($window % 2 -eq 0) {
        $window += 1
    }

    $radius = [int][Math]::Floor($window / 2)
    $smoothed = New-Object object[] $sourcePoints.Count

    for ($i = 0; $i -lt $sourcePoints.Count; $i++) {
        if ($i -eq 0 -or $i -eq ($sourcePoints.Count - 1)) {
            $smoothed[$i] = $sourcePoints[$i]
            continue
        }

        $sumWeight = 0.0
        $sumX = 0.0
        $sumY = 0.0

        for ($j = [Math]::Max(0, $i - $radius); $j -le [Math]::Min($sourcePoints.Count - 1, $i + $radius); $j++) {
            $weight = $radius + 1 - [Math]::Abs($i - $j)
            $sumWeight += $weight
            $sumX += $sourcePoints[$j].X * $weight
            $sumY += $sourcePoints[$j].Y * $weight
        }

        $smoothed[$i] = [pscustomobject]@{
            X = $sumX / $sumWeight
            Y = $sumY / $sumWeight
        }
    }

    return $smoothed
}

$axisPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 2.0)
$framePen = [System.Drawing.Pen]::new([System.Drawing.Color]::FromArgb(95, 95, 95), 1.8)
$tickPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 1.8)
$curvePen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, $CurveWidth)
$curvePen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Round
$curvePen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
$curvePen.EndCap = [System.Drawing.Drawing2D.LineCap]::Round
$arrowPen = [System.Drawing.Pen]::new([System.Drawing.Color]::Black, 2.0)
$arrowCap = [System.Drawing.Drawing2D.AdjustableArrowCap]::new(5.5, 7.5)
$arrowPen.CustomEndCap = $arrowCap

$brush = [System.Drawing.SolidBrush]::new([System.Drawing.Color]::Black)
$fontName = "SimSun"
$titleFont = [System.Drawing.Font]::new($fontName, 24, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$axisFont = [System.Drawing.Font]::new($fontName, 21, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
$tickFont = [System.Drawing.Font]::new("Times New Roman", 20, [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)

$left = [single]$plotLeft
$right = [single]($plotLeft + $plotWidth)
$top = [single]$plotTop
$bottom = [single]($plotTop + $plotHeight)

# Frame lines: the top and left axes carry arrows, while bottom/right close the plot box.
$g.DrawLine($framePen, $left, $bottom, $right, $bottom)
$g.DrawLine($framePen, $right, $top, $right, $bottom)
$g.DrawLine($arrowPen, $left, $top, $right, $top)
$g.DrawLine($arrowPen, $left, $top, $left, $bottom)

$tickLength = 11
foreach ($xTick in 0, 2, 4, 6, 8, 10) {
    $x = Convert-X $xTick
    $g.DrawLine($tickPen, $x, $top, $x, $top + $tickLength)
    $label = [string]$xTick
    $size = $g.MeasureString($label, $tickFont)
    $g.DrawString($label, $tickFont, $brush, $x - $size.Width / 2, $top - $size.Height - 10)
}

foreach ($yTick in 0, 5, 10, 15, 20, 25, 30, 35) {
    $y = Convert-Y $yTick
    $g.DrawLine($tickPen, $left, $y, $left + $tickLength, $y)
    $label = [string]$yTick
    $size = $g.MeasureString($label, $tickFont)
    $g.DrawString($label, $tickFont, $brush, $left - $size.Width - 18, $y - $size.Height / 2)
}

$xTitle = (-join @(
    [char]0x4E0D, [char]0x6392, [char]0x6C34, [char]0x6297,
    [char]0x526A, [char]0x5F3A, [char]0x5EA6
)) + "/kPa"
$xTitleSize = $g.MeasureString($xTitle, $titleFont)
$g.DrawString($xTitle, $titleFont, $brush, $left + ($plotWidth - $xTitleSize.Width) / 2, 19)

$yTitle = (-join @(
    [char]0x5165, [char]0x6E17, [char]0x6DF1, [char]0x5EA6
)) + "/cm"
$state = $g.Save()
$g.TranslateTransform(78, $top + $plotHeight / 2)
$g.RotateTransform(-90)
$yTitleSize = $g.MeasureString($yTitle, $axisFont)
$g.DrawString($yTitle, $axisFont, $brush, -$yTitleSize.Width / 2, -$yTitleSize.Height / 2)
$g.Restore($state)

$plotPoints = Smooth-DataPoints $points $SmoothWindow
$polyline = New-Object System.Drawing.PointF[] $plotPoints.Count
for ($i = 0; $i -lt $plotPoints.Count; $i++) {
    $polyline[$i] = [System.Drawing.PointF]::new((Convert-X $plotPoints[$i].X), (Convert-Y $plotPoints[$i].Y))
}
if ($SplineTension -gt 0 -and $plotPoints.Count -gt 2) {
    $g.DrawCurve($curvePen, $polyline, [single]$SplineTension)
} else {
    $g.DrawLines($curvePen, $polyline)
}

if ($extension -eq ".emf") {
    $g.Dispose()
    $metafile.Dispose()
    if ($referenceHdc -ne [System.IntPtr]::Zero) {
        $referenceGraphics.ReleaseHdc($referenceHdc)
    }
    $referenceGraphics.Dispose()
    $referenceBitmap.Dispose()
} else {
    $bmp.Save($OutputPath, [System.Drawing.Imaging.ImageFormat]::Png)
    $g.Dispose()
    $bmp.Dispose()
}

$curvePen.Dispose()
$tickPen.Dispose()
$axisPen.Dispose()
$framePen.Dispose()
$arrowPen.Dispose()
$brush.Dispose()
$titleFont.Dispose()
$axisFont.Dispose()
$tickFont.Dispose()

Write-Host "Rendered $OutputPath"
