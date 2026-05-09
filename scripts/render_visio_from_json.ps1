param(
    [string]$DiagramId = "3_61_1",
    [string]$SpecPath = "",
    [string]$VsdxOut = "",
    [string]$EmfOut = "",
    [string]$PngOut = "",
    [switch]$KeepOpen,
    [switch]$Visible
)

$ErrorActionPreference = "Stop"

$ProjectRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot "..")).Path
if ([string]::IsNullOrWhiteSpace($SpecPath)) {
    $SpecPath = Join-Path $ProjectRoot "05_visio_diagrams\json\$DiagramId.json"
}
if ([string]::IsNullOrWhiteSpace($VsdxOut)) {
    $VsdxOut = Join-Path $ProjectRoot "05_visio_diagrams\vsdx\$DiagramId.vsdx"
}
if ([string]::IsNullOrWhiteSpace($EmfOut)) {
    $EmfOut = Join-Path $ProjectRoot "05_visio_diagrams\emf\$DiagramId.emf"
}
if ([string]::IsNullOrWhiteSpace($PngOut)) {
    $PngOut = Join-Path $ProjectRoot "05_visio_diagrams\check_png\${DiagramId}_check.png"
}

function Ensure-ParentDir {
    param([string]$Path)
    $parent = Split-Path -Parent $Path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Path $parent | Out-Null
    }
}

function Get-PropertyValue {
    param(
        [object]$Object,
        [string]$Name,
        [object]$Default = $null
    )
    if ($null -eq $Object) {
        return $Default
    }
    $prop = $Object.PSObject.Properties[$Name]
    if ($null -eq $prop -or $null -eq $prop.Value) {
        return $Default
    }
    return $prop.Value
}

function Convert-HexToVisioRgb {
    param([string]$Hex)
    if ([string]::IsNullOrWhiteSpace($Hex) -or $Hex -eq "none") {
        return $null
    }
    $clean = $Hex.Trim().TrimStart("#")
    if ($clean.Length -ne 6) {
        return $null
    }
    $r = [Convert]::ToInt32($clean.Substring(0, 2), 16)
    $g = [Convert]::ToInt32($clean.Substring(2, 2), 16)
    $b = [Convert]::ToInt32($clean.Substring(4, 2), 16)
    return "RGB($r,$g,$b)"
}

function Set-CellFormula {
    param(
        [object]$Shape,
        [string]$CellName,
        [string]$Formula
    )
    if ($null -eq $Shape -or [string]::IsNullOrWhiteSpace($Formula)) {
        return
    }
    try {
        $Shape.CellsU($CellName).FormulaU = $Formula
    }
    catch {
        Write-Warning "Could not set $CellName to $Formula on shape $($Shape.ID): $($_.Exception.Message)"
    }
}

function Convert-LabelText {
    param([string]$Text)
    if ($null -eq $Text) {
        return ""
    }
    $phi = [string][char]0x03C6
    $psi = [string][char]0x03C8
    $zeta = [string][char]0x03B6
    $subP = [string][char]0x209A
    $subR = [string][char]0x1D63
    $subZero = [string][char]0x2080
    $subOne = [string][char]0x2081
    $subTwo = [string][char]0x2082
    $subSand = "$([string][char]0x209B)$([string][char]0x2090)$([string][char]0x2099)d"

    $clean = $Text.Trim()
    switch -Regex ($clean) {
        "^phi'\s*\(deg\)$" { return "$phi'(deg)" }
        "^phi_p$" { return "$phi$subP" }
        "^phi_c$" { return "${phi}c" }
        "^phi_r$" { return "$phi$subR" }
        "^psi'\s*\(deg\)$" { return "$psi'(deg)" }
        "^psi_p$" { return "$psi$subP" }
        "^zeta_c$" { return "${zeta}c" }
        "^zeta_r$" { return "$zeta$subR" }
        "^zeta_sand$" { return "$zeta$subSand" }
        "^zeta$" { return "$zeta" }
        "^P_p$" { return "P$subP" }
        "^P_c$" { return "P" + "c" }
        "^P_r$" { return "P$subR" }
        "^k_1$" { return "k$subOne" }
        "^k_2$" { return "k$subTwo" }
    }

    $result = $clean
    $result = $result.Replace("_p", $subP)
    $result = $result.Replace("_r", $subR)
    $result = $result.Replace("_0", $subZero)
    $result = $result.Replace("_1", $subOne)
    $result = $result.Replace("_2", $subTwo)
    $result = $result.Replace("_sand", $subSand)
    $result = $result.Replace("_c", "c")
    return $result
}

function Get-ElementText {
    param([object]$Element)
    $ascii = Get-PropertyValue $Element "text_ascii" $null
    if (-not [string]::IsNullOrWhiteSpace([string]$ascii)) {
        return [string]$ascii
    }
    return [string](Get-PropertyValue $Element "text" "")
}

function Get-Point {
    param([object]$Point)
    return @([double]$Point[0], [double]$Point[1])
}

function New-LineStyle {
    param(
        [object]$Shape,
        [object]$Style,
        [object]$Defaults,
        [bool]$ForceSolid = $false
    )

    $stroke = Get-PropertyValue $Style "stroke" (Get-PropertyValue $Defaults "stroke" "#202020")
    if ($stroke -eq "none") {
        Set-CellFormula $Shape "LinePattern" "0"
    }
    else {
        $rgb = Convert-HexToVisioRgb $stroke
        if ($rgb) {
            Set-CellFormula $Shape "LineColor" $rgb
        }
        $linePattern = if ($ForceSolid) { "solid" } else { Get-PropertyValue $Style "line_pattern" "solid" }
        switch ($linePattern) {
            "dash" { Set-CellFormula $Shape "LinePattern" "2" }
            "dot" { Set-CellFormula $Shape "LinePattern" "3" }
            "dashdot" { Set-CellFormula $Shape "LinePattern" "4" }
            default { Set-CellFormula $Shape "LinePattern" "1" }
        }
    }

    $strokeWidth = [double](Get-PropertyValue $Style "stroke_width_pt" (Get-PropertyValue $Defaults "stroke_width_pt" 1.6))
    Set-CellFormula $Shape "LineWeight" "$strokeWidth pt"

    $startArrow = Get-PropertyValue $Style "start_arrow" "none"
    $endArrow = Get-PropertyValue $Style "end_arrow" "none"
    if ($startArrow -ne "none") {
        Set-CellFormula $Shape "BeginArrow" "13"
        Set-CellFormula $Shape "BeginArrowSize" "1"
    }
    if ($endArrow -ne "none") {
        Set-CellFormula $Shape "EndArrow" "13"
        Set-CellFormula $Shape "EndArrowSize" "1"
    }
}

function New-FillStyle {
    param(
        [object]$Shape,
        [object]$Style,
        [object]$Defaults
    )
    $fill = Get-PropertyValue $Style "fill" (Get-PropertyValue $Defaults "fill" "none")
    if ($fill -eq "none") {
        Set-CellFormula $Shape "FillPattern" "0"
        return
    }
    $rgb = Convert-HexToVisioRgb $fill
    if ($rgb) {
        Set-CellFormula $Shape "FillPattern" "1"
        Set-CellFormula $Shape "FillForegnd" $rgb
    }
}

function Add-LineElement {
    param([object]$Element)
    $linePattern = Get-PropertyValue $Element.style "line_pattern" "solid"
    if ($linePattern -eq "dash") {
        return Add-DashedLineElement $Element
    }
    $p0 = Get-Point $Element.points[0]
    $p1 = Get-Point $Element.points[1]
    $shape = $script:Page.DrawLine((XIn $p0[0]), (YIn $p0[1]), (XIn $p1[0]), (YIn $p1[1]))
    New-LineStyle $shape $Element.style $script:Defaults
    return $shape
}

function Add-DashedLineElement {
    param([object]$Element)
    $p0 = Get-Point $Element.points[0]
    $p1 = Get-Point $Element.points[1]
    $dx = $p1[0] - $p0[0]
    $dy = $p1[1] - $p0[1]
    $length = [Math]::Sqrt($dx * $dx + $dy * $dy)
    if ($length -le 0.001) {
        return $null
    }

    $pattern = Get-PropertyValue $Element.style "dash_px" (Get-PropertyValue $script:Defaults "guide_dash" @(4, 3))
    $dash = 4.0
    $gap = 3.0
    if ($pattern -is [System.Array] -or $pattern -is [System.Collections.IList]) {
        if ($pattern.Count -ge 1) { $dash = [double]$pattern[0] }
        if ($pattern.Count -ge 2) { $gap = [double]$pattern[1] }
    }

    $ux = $dx / $length
    $uy = $dy / $length
    $offset = 0.0
    $lastShape = $null
    while ($offset -lt $length) {
        $endOffset = [Math]::Min($offset + $dash, $length)
        if (($endOffset - $offset) -gt 0.1) {
            $sx = $p0[0] + $ux * $offset
            $sy = $p0[1] + $uy * $offset
            $ex = $p0[0] + $ux * $endOffset
            $ey = $p0[1] + $uy * $endOffset
            $shape = $script:Page.DrawLine((XIn $sx), (YIn $sy), (XIn $ex), (YIn $ey))
            New-LineStyle $shape $Element.style $script:Defaults $true
            $lastShape = $shape
        }
        $offset = $endOffset + $gap
    }
    return $lastShape
}

function Add-PolylineElement {
    param([object]$Element)
    $lastShape = $null
    for ($i = 0; $i -lt ($Element.points.Count - 1); $i++) {
        $p0 = Get-Point $Element.points[$i]
        $p1 = Get-Point $Element.points[$i + 1]
        $shape = $script:Page.DrawLine((XIn $p0[0]), (YIn $p0[1]), (XIn $p1[0]), (YIn $p1[1]))
        New-LineStyle $shape $Element.style $script:Defaults
        $lastShape = $shape
    }
    return $lastShape
}

function Add-OvalElement {
    param(
        [object]$Element,
        [bool]$WithText = $false
    )
    $center = if ($Element.center) { Get-Point $Element.center } else { Get-Point $Element.position }
    $radius = [double](Get-PropertyValue $Element "radius_px" 4)
    $left = XIn ($center[0] - $radius)
    $right = XIn ($center[0] + $radius)
    $bottom = YIn ($center[1] + $radius)
    $top = YIn ($center[1] - $radius)
    $shape = $script:Page.DrawOval($left, $bottom, $right, $top)
    New-LineStyle $shape $Element.style $script:Defaults
    New-FillStyle $shape $Element.style $script:Defaults
    if ($WithText) {
        $shape.Text = (Convert-LabelText (Get-ElementText $Element))
        New-TextStyle $shape $Element.style $false
    }
    return $shape
}

function New-TextStyle {
    param(
        [object]$Shape,
        [object]$Style,
        [bool]$HideFrame = $true
    )
    $fontSize = [double](Get-PropertyValue $Style "font_size_pt" (Get-PropertyValue $script:Defaults "font_size_pt" 14))
    $fontName = [string](Get-PropertyValue $Style "font_family" (Get-PropertyValue $script:Defaults "font_family" "Times New Roman"))
    Set-CellFormula $Shape "Char.Size" "$fontSize pt"
    if ($script:Doc -and -not [string]::IsNullOrWhiteSpace($fontName)) {
        try {
            $font = $script:Doc.Fonts.Item($fontName)
            Set-CellFormula $Shape "Char.Font" "$($font.ID)"
        }
        catch {
            # Visio installations expose font collections inconsistently; default font is acceptable.
        }
    }
    $italic = [bool](Get-PropertyValue $Style "italic" $false)
    $bold = [bool](Get-PropertyValue $Style "bold" $false)
    $charStyle = 0
    if ($bold -and $italic) {
        $charStyle = 3
    }
    elseif ($bold) {
        $charStyle = 1
    }
    elseif ($italic) {
        $charStyle = 2
    }
    Set-CellFormula $Shape "Char.Style" "$charStyle"
    Set-CellFormula $Shape "Para.HorzAlign" "1"
    Set-CellFormula $Shape "VerticalAlign" "1"
    if ($HideFrame) {
        Set-CellFormula $Shape "LinePattern" "0"
        Set-CellFormula $Shape "FillPattern" "0"
    }
}

function Add-TextElement {
    param([object]$Element)
    $pos = Get-Point $Element.position
    $style = $Element.style
    $text = Convert-LabelText (Get-ElementText $Element)
    $fontSize = [double](Get-PropertyValue $style "font_size_pt" (Get-PropertyValue $script:Defaults "font_size_pt" 14))
    $rotation = [double](Get-PropertyValue $Element "rotation_deg" 0)
    $charCount = [Math]::Max(1, $text.Length)
    $defaultWidthPx = [Math]::Max(58, $charCount * $fontSize * 0.95)
    $defaultHeightPx = [Math]::Max(28, $fontSize * 1.85)
    $widthPx = [double](Get-PropertyValue $Element "width_px" $defaultWidthPx)
    $heightPx = [double](Get-PropertyValue $Element "height_px" $defaultHeightPx)

    $left = XIn ($pos[0] - $widthPx / 2.0)
    $right = XIn ($pos[0] + $widthPx / 2.0)
    $bottom = YIn ($pos[1] + $heightPx / 2.0)
    $top = YIn ($pos[1] - $heightPx / 2.0)
    $shape = $script:Page.DrawRectangle($left, $bottom, $right, $top)
    $shape.Text = $text
    New-TextStyle $shape $style
    if ([Math]::Abs($rotation) -gt 0.001) {
        Set-CellFormula $shape "Angle" "$rotation deg"
    }
    return $shape
}

function XIn {
    param([double]$Xpx)
    return $Xpx / $script:PxPerIn
}

function YIn {
    param([double]$Ypx)
    return $script:PageHeightIn - ($Ypx / $script:PxPerIn)
}

Ensure-ParentDir $VsdxOut
Ensure-ParentDir $EmfOut
Ensure-ParentDir $PngOut

$spec = Get-Content -Raw -Encoding UTF8 -Path $SpecPath | ConvertFrom-Json
$script:Defaults = $spec.style_defaults
$script:PageWidthIn = [double]$spec.coordinate_system.visio_mapping.page_width_in
$script:PageHeightIn = [double]$spec.coordinate_system.visio_mapping.page_height_in
$script:PxPerIn = [double]$spec.coordinate_system.visio_mapping.px_per_in

$visio = New-Object -ComObject Visio.Application
$visio.Visible = ($Visible.IsPresent -or $KeepOpen.IsPresent)
$doc = $null

try {
    $doc = $visio.Documents.Add("")
    $script:Doc = $doc
    $script:Page = $visio.ActivePage
    $script:Page.PageSheet.CellsU("PageWidth").FormulaU = "$script:PageWidthIn in"
    $script:Page.PageSheet.CellsU("PageHeight").FormulaU = "$script:PageHeightIn in"

    $background = $script:Page.DrawRectangle(0, 0, $script:PageWidthIn, $script:PageHeightIn)
    Set-CellFormula $background "LinePattern" "0"
    Set-CellFormula $background "FillPattern" "1"
    Set-CellFormula $background "FillForegnd" "RGB(255,255,255)"
    $background.SendToBack() | Out-Null

    foreach ($element in $spec.elements) {
        switch ($element.type) {
            "line" { Add-LineElement $element | Out-Null }
            "polyline" { Add-PolylineElement $element | Out-Null }
            "circle_marker" { Add-OvalElement $element $false | Out-Null }
            "circle_text" { Add-OvalElement $element $true | Out-Null }
            "text" { Add-TextElement $element | Out-Null }
            default { Write-Warning "Skipping unsupported element type '$($element.type)' for id '$($element.id)'." }
        }
    }

    $doc.SaveAs($VsdxOut)
    $script:Page.Export($EmfOut)
    $script:Page.Export($PngOut)
    Write-Host "Rendered VSDX: $VsdxOut"
    Write-Host "Exported EMF: $EmfOut"
    Write-Host "Exported PNG: $PngOut"
}
finally {
    if ($doc -and -not $KeepOpen) {
        $doc.Close()
    }
    if (-not $KeepOpen) {
        $visio.Quit()
    }
}
