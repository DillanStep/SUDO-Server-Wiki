<#
.SYNOPSIS
    Renders the SUDO DayZ Servers logo set.

.DESCRIPTION
    Regenerates every brand asset from code so the lockup can be tweaked and
    re-rendered rather than hand-edited in an image editor.

    Concept: "sudo" is a shell command, so the mark is a terminal prompt -
    a chevron and a cursor - stamped into a chamfered metal plate. The plate
    carries its own dark background, which means the logo sits on either the
    light or the dark site theme without needing a second colourway or a CSS
    invert filter.

    Outputs into images/:
      mark.png     512px square plate. Navbar and favicon source.
      glyph.png    Prompt glyph alone on transparency, for the hero watermark.
      logo.png     Full horizontal lockup. README, social, general use.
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
    Plate  = [System.Drawing.Color]::FromArgb(255, 20, 17, 17)
    Edge   = [System.Drawing.Color]::FromArgb(255, 62, 44, 44)
    Accent = [System.Drawing.Color]::FromArgb(255, 224,  53,  60)
    Ink    = [System.Drawing.Color]::FromArgb(255, 241, 238, 236)
    Dim    = [System.Drawing.Color]::FromArgb(255, 139, 130, 128)
    Rust   = [System.Drawing.Color]::FromArgb(255, 176,  68,  42)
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

function Draw-Prompt($g, [double]$cx, [double]$cy, [double]$size, $chevronColor, $cursorColor) {
    # A ">" chevron followed by an underscore cursor: a shell prompt.
    $stroke = $size * 0.17
    $pen = New-Object System.Drawing.Pen $chevronColor, $stroke
    $pen.StartCap = [System.Drawing.Drawing2D.LineCap]::Round
    $pen.EndCap   = [System.Drawing.Drawing2D.LineCap]::Round
    $pen.LineJoin = [System.Drawing.Drawing2D.LineJoin]::Miter

    $armW = $size * 0.30
    $armH = $size * 0.34
    $chevX = $cx - $size * 0.30

    [System.Drawing.PointF[]] $chev = @(
        (New-Object System.Drawing.PointF ([float]($chevX - $armW/2)), ([float]($cy - $armH))),
        (New-Object System.Drawing.PointF ([float]($chevX + $armW/2)), ([float]$cy)),
        (New-Object System.Drawing.PointF ([float]($chevX - $armW/2)), ([float]($cy + $armH)))
    )
    $g.DrawLines($pen, $chev)
    $pen.Dispose()

    # Cursor bar, sitting on the prompt baseline.
    $barW = $size * 0.46
    $barH = $stroke
    $barX = $cx + $size * 0.03
    $barY = $cy + $armH - $barH/2
    $brush = New-Object System.Drawing.SolidBrush $cursorColor
    $g.FillRectangle($brush, [float]$barX, [float]$barY, [float]$barW, [float]$barH)
    $brush.Dispose()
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

function Get-Font([string]$family, [single]$size, $style) {
    foreach ($name in @($family, 'Bahnschrift Condensed', 'Bahnschrift', 'Arial Narrow', 'Segoe UI')) {
        try { return New-Object System.Drawing.Font $name, $size, $style, ([System.Drawing.GraphicsUnit]::Pixel) } catch { }
    }
    throw "No usable font found."
}

# ===========================================================================
# 1. Square mark
# ===========================================================================

$S = 512
$c = New-Canvas $S $S
$g = $c.Graphics

$inset = $S * 0.045
$plate = New-ChamferPath $inset $inset ($S - $inset*2) ($S - $inset*2) ($S * 0.155)
$g.FillPath((New-Object System.Drawing.SolidBrush $Pal.Plate), $plate)

$edgePen = New-Object System.Drawing.Pen $Pal.Edge, ($S * 0.022)
$g.DrawPath($edgePen, $plate)

# Accent keyline just inside the edge - the "stamped" detail.
$inner = New-ChamferPath ($inset + $S*0.055) ($inset + $S*0.055) `
                         ($S - ($inset + $S*0.055)*2) ($S - ($inset + $S*0.055)*2) ($S * 0.115)
$innerPen = New-Object System.Drawing.Pen $Pal.Accent, ($S * 0.009)
$innerPen.Color = [System.Drawing.Color]::FromArgb(90, $Pal.Accent)
$g.DrawPath($innerPen, $inner)

# Nudged left of centre because the prompt group is visually weighted right by
# the cursor bar. No wear marks or extra detail here - the mark has to survive
# being rendered at 16px in a browser tab.
Draw-Prompt $g ($S * 0.48) ($S * 0.44) ($S * 0.48) $Pal.Accent $Pal.Ink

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
# 2. Glyph only, on transparency - hero watermark
# ===========================================================================

$G = 512
$c = New-Canvas $G $G
Draw-Prompt $c.Graphics ($G * 0.5) ($G * 0.5) ($G * 0.78) $Pal.Ink $Pal.Ink
$c.Graphics.Dispose()
$c.Bitmap.Save((Join-Path $OutputPath 'glyph.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$c.Bitmap.Dispose()
Write-Host "glyph.png    $G x $G"

# ===========================================================================
# 3. Horizontal lockup
# ===========================================================================

$H = 420
$textX = 424

# Measure first, then size the plate to its contents. Hardcoding the width left
# a slab of dead space to the right of the wordmark.
$fontMain = Get-Font 'Bahnschrift Condensed' 188 ([System.Drawing.FontStyle]::Bold)
$fontSub  = Get-Font 'Bahnschrift Condensed'  74 ([System.Drawing.FontStyle]::Regular)

$scratch = New-Canvas 8 8
$wMain = Measure-Tracked $scratch.Graphics 'SUDO' $fontMain 14
$wSub  = Measure-Tracked $scratch.Graphics 'DAYZ SERVERS' $fontSub 17
$scratch.Graphics.Dispose(); $scratch.Bitmap.Dispose()

$W = [int]($textX + [Math]::Max($wMain, $wSub) + 92)

$c = New-Canvas $W $H
$g = $c.Graphics

$pad = 18
$plate = New-ChamferPath $pad $pad ($W - $pad*2) ($H - $pad*2) 54
$g.FillPath((New-Object System.Drawing.SolidBrush $Pal.Plate), $plate)
$edgePen = New-Object System.Drawing.Pen $Pal.Edge, 12
$g.DrawPath($edgePen, $plate)

# Prompt mark on the left, with a divider rule separating it from the wordmark.
Draw-Prompt $g 210 ($H * 0.47) 210 $Pal.Accent $Pal.Ink

$rulePen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(110, $Pal.Edge)), 4
$g.DrawLine($rulePen, 350, 96, 350, ($H - 96))

$brushInk   = New-Object System.Drawing.SolidBrush $Pal.Ink
$brushDim   = New-Object System.Drawing.SolidBrush $Pal.Dim
$brushAccent = New-Object System.Drawing.SolidBrush $Pal.Accent

Draw-Tracked $g 'SUDO' $fontMain $brushInk $textX 88 14

# Accent rule under the wordmark, matching the width of the tracked subtitle.
$subWidth = $wSub
$g.FillRectangle($brushAccent, [float]$textX, [float]292, [float]$subWidth, [float]6)

Draw-Tracked $g 'DAYZ SERVERS' $fontSub $brushDim $textX 308 17

$g.Dispose()
$c.Bitmap.Save((Join-Path $OutputPath 'logo.png'), [System.Drawing.Imaging.ImageFormat]::Png)
$c.Bitmap.Dispose()
Write-Host "logo.png     $W x $H"

Write-Host "`nWrote 4 assets to $OutputPath" -ForegroundColor Green
