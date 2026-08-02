<#
.SYNOPSIS
    Renders the SUDO DayZ Servers logo set.

.DESCRIPTION
    Regenerates every brand asset from code so the lockup can be tweaked and
    re-rendered rather than hand-edited in an image editor.

    Pure wordmark stamped into a chamfered steel plate - no pictorial symbol.
    The plate carries its own dark background, so the logo sits on either the
    light or the dark site theme without needing a second colourway or a CSS
    invert filter.

    Outputs into images/:
      mark.png     512px square plate, SUDO only. Navbar and favicon source.
      logo.png     Full lockup with the DAYZ SERVERS line. README, social.
      favicon.png  256px square, derived from the mark.

    Typeface is Bahnschrift Condensed (DIN-derived, ships with Windows 10+).
    Text is rendered to pixels here, so the published assets do not depend on
    the viewer having the font.

.EXAMPLE
    pwsh tools/New-Logo.ps1
#>
[CmdletBinding()]
param(
    [string] $OutputPath
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputPath) { $OutputPath = Join-Path $repoRoot 'images' }
New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null

# --- palette (matches templates/sudo/public/main.css) -----------------------
$Pal = @{
    Plate  = [System.Drawing.Color]::FromArgb(255,  20,  17,  17)
    Edge   = [System.Drawing.Color]::FromArgb(255,  62,  44,  44)
    Accent = [System.Drawing.Color]::FromArgb(255, 224,  53,  60)
    Ink    = [System.Drawing.Color]::FromArgb(255, 241, 238, 236)
    Dim    = [System.Drawing.Color]::FromArgb(255, 150, 138, 136)
}

function New-Canvas([int]$w, [int]$h) {
    $bmp = New-Object System.Drawing.Bitmap $w, $h, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode     = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAliasGridFit
    $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
    $g.PixelOffsetMode   = [System.Drawing.Drawing2D.PixelOffsetMode]::HighQuality
    return @{ Bitmap = $bmp; Graphics = $g }
}

function New-ChamferPath([double]$x, [double]$y, [double]$w, [double]$h, [double]$cut) {
    # Corner-cut rectangle - reads as a stamped equipment plate rather than a
    # generic rounded box.
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    # Typed array: AddPolygon has both Point[] and PointF[] overloads, and
    # PowerShell cannot pick one from a loosely-typed Object[].
    [System.Drawing.PointF[]] $pts = @(
        (New-Object System.Drawing.PointF ([float]($x + $cut)), ([float]$y)),
        (New-Object System.Drawing.PointF ([float]($x + $w - $cut)), ([float]$y)),
        (New-Object System.Drawing.PointF ([float]($x + $w)), ([float]($y + $cut))),
        (New-Object System.Drawing.PointF ([float]($x + $w)), ([float]($y + $h - $cut))),
        (New-Object System.Drawing.PointF ([float]($x + $w - $cut)), ([float]($y + $h))),
        (New-Object System.Drawing.PointF ([float]($x + $cut)), ([float]($y + $h))),
        (New-Object System.Drawing.PointF ([float]$x), ([float]($y + $h - $cut))),
        (New-Object System.Drawing.PointF ([float]$x), ([float]($y + $cut)))
    )
    $p.AddPolygon($pts)
    return $p
}

function Get-Font([string]$family, [single]$size, $style) {
    foreach ($name in @($family, 'Bahnschrift Condensed', 'Bahnschrift', 'Arial Narrow', 'Segoe UI')) {
        try { return New-Object System.Drawing.Font $name, $size, $style, ([System.Drawing.GraphicsUnit]::Pixel) } catch { }
    }
    throw "No usable font found."
}

function Measure-Tracked($g, [string]$text, $font, [double]$tracking) {
    $fmt = [System.Drawing.StringFormat]::GenericTypographic
    $w = 0.0
    foreach ($ch in $text.ToCharArray()) {
        $w += $g.MeasureString([string]$ch, $font, [System.Drawing.PointF]::Empty, $fmt).Width + $tracking
    }
    return ($w - $tracking)
}

function Draw-Tracked($g, [string]$text, $font, $brush, [double]$x, [double]$y, [double]$tracking) {
    $fmt = [System.Drawing.StringFormat]::GenericTypographic
    foreach ($ch in $text.ToCharArray()) {
        $g.DrawString([string]$ch, $font, $brush, [float]$x, [float]$y, $fmt)
        $x += $g.MeasureString([string]$ch, $font, [System.Drawing.PointF]::Empty, $fmt).Width + $tracking
    }
}

function Get-FittedFont($g, [string]$text, [double]$targetWidth, [double]$tracking, $style) {
    # Measure once at a reference size, then scale linearly. Glyph advances are
    # proportional to em size, so one measurement is enough.
    $probe = Get-Font 'Bahnschrift Condensed' 100 $style
    $w = Measure-Tracked $g $text $probe ($tracking * 100 / 188)
    $probe.Dispose()
    return Get-Font 'Bahnschrift Condensed' ([single](100 * $targetWidth / $w)) $style
}

function Draw-Plate($g, [double]$w, [double]$h, [double]$pad, [double]$cut, [double]$edgeW) {
    $plate = New-ChamferPath $pad $pad ($w - $pad*2) ($h - $pad*2) $cut
    $g.FillPath((New-Object System.Drawing.SolidBrush $Pal.Plate), $plate)
    $pen = New-Object System.Drawing.Pen $Pal.Edge, $edgeW
    $g.DrawPath($pen, $plate)
    $pen.Dispose()
    return $plate
}

# ===========================================================================
# 1. Square mark - wordmark only, has to survive 16px in a browser tab
# ===========================================================================

$S = 512
$c = New-Canvas $S $S
$g = $c.Graphics

$inset = $S * 0.045
Draw-Plate $g $S $S $inset ($S * 0.155) ($S * 0.022) | Out-Null

# Accent keyline just inside the edge - the "stamped" detail.
$innerPad = $inset + $S * 0.055
$inner = New-ChamferPath $innerPad $innerPad ($S - $innerPad*2) ($S - $innerPad*2) ($S * 0.115)
$innerPen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(90, $Pal.Accent)), ($S * 0.009)
$g.DrawPath($innerPen, $inner)
$innerPen.Dispose()

# SUDO set as wide as the plate allows. Four heavy condensed letters stay
# legible far smaller than any pictorial symbol would.
$trackMark = $S * 0.030
$fontMark = Get-FittedFont $g 'SUDO' ($S * 0.60) $trackMark ([System.Drawing.FontStyle]::Bold)
$wMark = Measure-Tracked $g 'SUDO' $fontMark $trackMark
$hMark = $g.MeasureString('SUDO', $fontMark, [System.Drawing.PointF]::Empty,
                          [System.Drawing.StringFormat]::GenericTypographic).Height

$markX = ($S - $wMark) / 2
$markY = ($S - $hMark) / 2 - $S * 0.045
Draw-Tracked $g 'SUDO' $fontMark (New-Object System.Drawing.SolidBrush $Pal.Ink) $markX $markY $trackMark

# Accent rule beneath, same width as the wordmark.
$g.FillRectangle((New-Object System.Drawing.SolidBrush $Pal.Accent),
                 [float]$markX, [float]($markY + $hMark + $S * 0.028),
                 [float]$wMark, [float]($S * 0.038))

$g.Dispose()
$c.Bitmap.Save((Join-Path $OutputPath 'mark.png'), [System.Drawing.Imaging.ImageFormat]::Png)
Write-Host "mark.png     $S x $S"

# --- favicon: same mark, smaller ---
$fav = New-Object System.Drawing.Bitmap 256, 256, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
$fg = [System.Drawing.Graphics]::FromImage($fav)
$fg.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
$fg.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$fg.DrawImage($c.Bitmap, 0, 0, 256, 256)
$fg.Dispose()
$fav.Save((Join-Path $OutputPath 'favicon.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$fav.Dispose()
Write-Host "favicon.png  256 x 256"
$c.Bitmap.Dispose()

# ===========================================================================
# 2. Full lockup
# ===========================================================================

$H = 420
$padX = 96

$scratch = New-Canvas 8 8
$sg = $scratch.Graphics

$trackMain = 16
$trackSub  = 20
$fontMain = Get-Font 'Bahnschrift Condensed' 200 ([System.Drawing.FontStyle]::Bold)
$fontSub  = Get-Font 'Bahnschrift Condensed'  76 ([System.Drawing.FontStyle]::Regular)

$wMain = Measure-Tracked $sg 'SUDO' $fontMain $trackMain
$wSub  = Measure-Tracked $sg 'DAYZ SERVERS' $fontSub $trackSub
$scratch.Graphics.Dispose(); $scratch.Bitmap.Dispose()

# Plate sized to its contents rather than a fixed width, which previously left
# a slab of dead space beside the wordmark.
$content = [Math]::Max($wMain, $wSub)
$W = [int]($content + $padX * 2)

$c = New-Canvas $W $H
$g = $c.Graphics
Draw-Plate $g $W $H 18 54 12 | Out-Null

$brushInk    = New-Object System.Drawing.SolidBrush $Pal.Ink
$brushDim    = New-Object System.Drawing.SolidBrush $Pal.Dim
$brushAccent = New-Object System.Drawing.SolidBrush $Pal.Accent

Draw-Tracked $g 'SUDO' $fontMain $brushInk (($W - $wMain) / 2) 84 $trackMain

# Accent rule spanning the wider of the two lines, tying them together.
$g.FillRectangle($brushAccent, [float](($W - $content) / 2), [float]292, [float]$content, [float]7)

Draw-Tracked $g 'DAYZ SERVERS' $fontSub $brushDim (($W - $wSub) / 2) 312 $trackSub

$g.Dispose()
$c.Bitmap.Save((Join-Path $OutputPath 'logo.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$c.Bitmap.Dispose()
Write-Host "logo.png     $W x $H"

Write-Host "`nWrote 3 assets to $OutputPath" -ForegroundColor Green
