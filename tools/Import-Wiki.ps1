<#
.SYNOPSIS
    Imports the SUDO-Server-Wiki GitHub wiki into a DocFX-ready docs/ folder.

.DESCRIPTION
    The GitHub wiki is the single source of truth. This script converts it into
    something DocFX and GitHub Pages can actually serve correctly:

      * Strips the ".md.md" double extension off the generated price pages.
      * Slugifies every filename to lowercase-kebab. GitHub wikis resolve links
        case-insensitively; GitHub Pages does not. Normalising kills that entire
        class of 404 before it happens.
      * Rewrites bare wiki links -- [Text](Server-Details) -- into real relative
        links -- [Text](server-details.md) -- which is what DocFX expects.
      * Remaps known renamed pages, stubs out pages that are linked but never
        written, and de-links malformed targets.
      * Generates docs/toc.yml (the sidebar) from the wiki's own _Sidebar.md so
        the nav ordering stays owned by the wiki, not hardcoded here.

    Runs on Windows PowerShell 5.1, PowerShell 7, and pwsh on Linux (the
    GitHub Actions runner), so local preview and CI use the identical code path.

.PARAMETER WikiUrl
    Git URL of the wiki repo. Derived from this repo's origin remote when
    omitted, so renaming the GitHub account or repo needs no edit here.

.PARAMETER OutputPath
    Where the converted Markdown lands. Defaults to ../docs relative to this script.

.PARAMETER WorkPath
    Scratch dir for the wiki clone. Defaults to a temp folder.

.PARAMETER KeepClone
    Leave the wiki clone on disk afterwards (handy when debugging a conversion).

.EXAMPLE
    pwsh tools/Import-Wiki.ps1
#>
[CmdletBinding()]
param(
    [string] $WikiUrl,
    [string] $OutputPath,
    [string] $WorkPath,
    [switch] $KeepClone
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $OutputPath) { $OutputPath = Join-Path $repoRoot 'docs' }
if (-not $WorkPath)   { $WorkPath   = Join-Path ([System.IO.Path]::GetTempPath()) 'sudo-wiki-import' }

# A GitHub wiki lives at <repo>.wiki.git. Deriving it from origin means a
# username or repo rename needs no change here - and no stale URL to forget.
if (-not $WikiUrl) {
    $origin = git -C $repoRoot remote get-url origin 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $origin) {
        throw "No origin remote found. Pass -WikiUrl explicitly."
    }
    $WikiUrl = ($origin.Trim() -replace '\.git$', '') + '.wiki.git'
}

# Web URL of the wiki, for links written into generated pages.
$WikiWebUrl = ($WikiUrl -replace '\.wiki\.git$', '') + '/wiki'

# ---------------------------------------------------------------------------
# Conversion rules. Edit these as the wiki grows.
# ---------------------------------------------------------------------------

# Pages that are linked from the wiki but have never been written. Each gets a
# clearly-marked placeholder so the sidebar never dead-ends on a 404.
$Stubs = [ordered]@{
    'mod-pack-details'       = 'Mod Pack Details'
    'travelling-trader-info' = 'Travelling Trader'
    '3dprinter-info'         = '3D Printer'
    'planes-prices'          = 'Planes Prices'
}

# Links pointing at a page that was renamed. Key and value are both slugs.
$Aliases = @{
    'bbp-wiki' = 'bbp-cement-mixers'
}

# Files in the wiki that are navigation furniture, not content pages.
$SkipFiles = @('_Sidebar.md', '_Footer.md')

# Sidebar sections whose children should be sorted alphabetically rather than
# left in the wiki's hand-written order.
$SortedSections = @('Trader Pricing')

# ---------------------------------------------------------------------------

function Get-Slug {
    <#  Normalises a wiki page name into a lowercase-kebab slug.
        "Clothing_Accessories_Prices.md.md" -> "clothing-accessories-prices"  #>
    param([Parameter(Mandatory)][string] $Name)

    $s = $Name
    while ($s -match '\.md$') { $s = $s -replace '\.md$', '' }   # handles .md.md
    $s = $s -replace '[_\s]+', '-'
    $s = $s.ToLowerInvariant()
    $s = $s -replace '[^a-z0-9\-]+', '-'
    $s = $s -replace '-{2,}', '-'
    return $s.Trim('-')
}

function ConvertTo-YamlString {
    param([string] $Value)
    return '"' + ($Value -replace '\\', '\\' -replace '"', '\"') + '"'
}

function Format-Title {
    <#  Cleans up a heading lifted straight out of the wiki.
        "# #STR_EXPANSION_MARKET_TRADER_BUILDING_SUPPLIES - Price List"
            -> "Building Supplies"  #>
    param([Parameter(Mandatory)][AllowEmptyString()][string] $Value)

    $t = $Value.Trim()
    $t = $t -replace '^#+\s*', ''                               # stray leading hashes
    $t = $t -replace '(?i)^STR_EXPANSION_MARKET_TRADER_', ''    # Expansion locale key
    $t = $t -replace '(?i)\s*[-–]\s*Price List$', ''       # redundant suffix
    $t = ($t -replace '_', ' ') -replace '\s{2,}', ' '
    $t = $t.Trim()

    # SHOUTED headings become Title Case; anything with existing lowercase is
    # left alone so "DJ Mixtapes" and "CZ Stims" keep their casing.
    if ($t -cmatch '^[^a-z]*$' -and $t -match '[A-Z]') {
        $t = ($t.ToLowerInvariant() -split ' ' | ForEach-Object {
            if ($_) { $_.Substring(0,1).ToUpperInvariant() + $_.Substring(1) }
        }) -join ' '
    }

    return $t
}

Write-Host ''
Write-Host 'SUDO wiki -> DocFX import' -ForegroundColor Cyan
Write-Host ('=' * 60)

# --- 1. Fetch the wiki ------------------------------------------------------

$clonePath = Join-Path $WorkPath 'wiki'
if (Test-Path $clonePath) { Remove-Item $clonePath -Recurse -Force }
New-Item -ItemType Directory -Path $WorkPath -Force | Out-Null

Write-Host "Cloning $WikiUrl ..."
git clone --depth 1 --quiet $WikiUrl $clonePath
if ($LASTEXITCODE -ne 0) { throw "git clone failed with exit code $LASTEXITCODE" }

$wikiFiles = Get-ChildItem $clonePath -Filter *.md -File |
             Where-Object { $SkipFiles -notcontains $_.Name } |
             Sort-Object Name

Write-Host ("Found {0} content pages." -f $wikiFiles.Count)

# --- 2. Build the slug map --------------------------------------------------

# Maps every plausible way a page might be referenced -> its final slug.
$slugOf   = @{}   # lookup key  -> slug
$pageMeta = @{}   # slug        -> @{ Slug; Title; Source }

foreach ($f in $wikiFiles) {
    $slug = Get-Slug $f.Name
    $pageMeta[$slug] = @{ Slug = $slug; Title = $null; Source = $f.FullName }

    # Every alias a link might legitimately use, all lowercased.
    $bare = $f.Name
    while ($bare -match '\.md$') { $bare = $bare -replace '\.md$', '' }
    foreach ($key in @($slug, $bare.ToLowerInvariant(), ($bare -replace '[_\s]+', '-').ToLowerInvariant())) {
        $slugOf[$key] = $slug
    }
}

foreach ($slug in $Stubs.Keys) {
    if (-not $pageMeta.ContainsKey($slug)) {
        $pageMeta[$slug] = @{ Slug = $slug; Title = $Stubs[$slug]; Source = $null }
    }
    $slugOf[$slug] = $slug
}

foreach ($from in $Aliases.Keys) { $slugOf[$from] = $Aliases[$from] }

# --- 2b. Resolve page titles up front --------------------------------------
#
# Titles have to be settled before any page is written, because two wiki pages
# can share an H1 (hunter-prices and hunting-prices are both "Hunting Trader").
# Duplicate sidebar entries are indistinguishable to a reader, so any collision
# falls back to the slug, which is unique by construction.

function Get-SlugTitle {
    param([Parameter(Mandatory)][string] $Slug)
    return (($Slug -split '-' | ForEach-Object {
        if ($_) { $_.Substring(0,1).ToUpperInvariant() + $_.Substring(1) }
    }) -join ' ')
}

foreach ($f in $wikiFiles) {
    $slug = Get-Slug $f.Name
    $head = Get-Content $f.FullName -TotalCount 40 -Encoding UTF8

    $title = $null
    foreach ($line in $head) {
        if ($line -match '^\#\s+(.+?)\s*$') { $title = Format-Title $Matches[1]; break }
    }
    if (-not $title -or $title.Length -gt 80) { $title = Get-SlugTitle $slug }

    # Price pages carry shouted category names ("WEAPONS"); tag them so the
    # sidebar reads as a list of traders rather than a list of nouns.
    if ($slug -match 'prices$' -and $title -notmatch '(?i)price|trader') {
        $title = "$title Prices"
    }

    $pageMeta[$slug].Title = $title
}

$collisions = $pageMeta.Keys |
    Where-Object { $pageMeta[$_].Title } |
    Group-Object { $pageMeta[$_].Title } |
    Where-Object { $_.Count -gt 1 }

foreach ($group in $collisions) {
    foreach ($slug in $group.Group) {
        $pageMeta[$slug].Title = Get-SlugTitle $slug
    }
    Write-Host ("Title collision '{0}' -> renamed to slug for: {1}" -f
        $group.Name, ($group.Group -join ', ')) -ForegroundColor Yellow
}

# --- 3. Convert each page ---------------------------------------------------

if (Test-Path $OutputPath) { Remove-Item $OutputPath -Recurse -Force }
New-Item -ItemType Directory -Path $OutputPath -Force | Out-Null

$broken   = New-Object System.Collections.Generic.List[string]
$delinked = New-Object System.Collections.Generic.List[string]

foreach ($f in $wikiFiles) {
    $slug = Get-Slug $f.Name
    $text = Get-Content $f.FullName -Raw -Encoding UTF8

    # Title was resolved (and de-duplicated) in pass 2b.
    $title = $pageMeta[$slug].Title

    # Rewrite internal links.
    $sourceName = $f.Name
    $evaluator = {
        param($m)
        $label  = $m.Groups[1].Value
        $target = $m.Groups[2].Value.Trim()

        # Leave external and mail links alone.
        if ($target -match '^(https?:|mailto:|ftp:|//)') { return $m.Value }

        # A genuine in-page anchor is a hash with no whitespace after it.
        # "(# DayZ Server Configuration.md)" is not that - it's a broken link
        # that happens to start with a hash, so let it fall through.
        if ($target -match '^#\S*$') { return $m.Value }

        # Split any trailing anchor off the target.
        $anchor = ''
        if ($target -match '^(.*?)(\#.*)$') { $target = $Matches[1]; $anchor = $Matches[2] }

        # Malformed targets (spaces, stray hashes) can't be salvaged reliably.
        if ($target -match '[\s]' -or $target -eq '') {
            $script:delinked.Add(("{0}: [{1}]({2})" -f $sourceName, $label, $m.Groups[2].Value))
            return $label
        }

        $key = (Get-Slug $target)
        if ($slugOf.ContainsKey($key)) {
            return "[$label]($($slugOf[$key]).md$anchor)"
        }

        $script:broken.Add(("{0}: [{1}]({2})" -f $sourceName, $label, $m.Groups[2].Value))
        return $m.Value
    }

    $text = [regex]::Replace($text, '\[([^\]]*)\]\(([^)]+)\)', $evaluator)

    # DocFX renders the YAML title as the page header, so drop a duplicate
    # leading H1 to avoid the title appearing twice.
    $body = $text -replace '(?s)^\s*\#\s+.+?(\r?\n)', ''

    $frontMatter = @(
        '---'
        "title: $(ConvertTo-YamlString $title)"
        "description: $(ConvertTo-YamlString ("SUDO DayZ server documentation - $title"))"
        '---'
        ''
        "# $title"
        ''
        ''
    ) -join "`n"

    $outFile = Join-Path $OutputPath "$slug.md"
    Set-Content -Path $outFile -Value ($frontMatter + $body.TrimStart()) -Encoding UTF8 -NoNewline
}

# --- 4. Write stubs for linked-but-missing pages ----------------------------

foreach ($slug in $Stubs.Keys) {
    $outFile = Join-Path $OutputPath "$slug.md"
    if (Test-Path $outFile) { continue }   # the wiki grew this page - leave it alone

    $title = $Stubs[$slug]
    @"
---
title: $(ConvertTo-YamlString $title)
description: $(ConvertTo-YamlString ("SUDO DayZ server documentation - $title"))
---

# $title

> [!NOTE]
> This page is linked from the wiki navigation but has not been written yet.
> Create a page named ``$title`` in the
> [server wiki]($WikiWebUrl) and it will
> replace this placeholder on the next build.
"@ | Set-Content -Path $outFile -Encoding UTF8
    $pageMeta[$slug].Title = $title
}

# --- 5. Generate the sidebar from _Sidebar.md -------------------------------

$sidebarFile = Join-Path $clonePath '_Sidebar.md'
$toc         = New-Object System.Collections.Generic.List[object]
$placed      = New-Object System.Collections.Generic.HashSet[string]
$current     = $null   # currently open section, or $null for top level

if (Test-Path $sidebarFile) {
    foreach ($line in (Get-Content $sidebarFile -Encoding UTF8)) {
        $line = $line.Trim()
        if (-not $line -or $line -match '^_{3,}$') { continue }

        # "**Section Name**" opens a new nav group.
        if ($line -match '^\*\*(.+?)\*\*$') {
            $current = @{ Name = $Matches[1].Trim(); Items = (New-Object System.Collections.Generic.List[object]) }
            $toc.Add($current)
            continue
        }

        # "- [Label](Target)" is a page link.
        if ($line -match '^[-*]\s*\[([^\]]+)\]\(([^)]+)\)') {
            $label  = $Matches[1].Trim()
            $key    = Get-Slug $Matches[2].Trim()
            if (-not $slugOf.ContainsKey($key)) { continue }
            $slug   = $slugOf[$key]
            if (-not $placed.Add($slug)) { continue }

            $entry = @{ Name = $label; Href = "$slug.md" }
            if ($current) { $current.Items.Add($entry) } else { $toc.Add($entry) }
        }
    }
}

# Everything the sidebar didn't mention still needs a home. Price pages go under
# "Trader Pricing"; anything else lands in "Other Pages" so it stays reachable.
$pricing = $toc | Where-Object { $_.ContainsKey('Items') -and $_.Name -eq 'Trader Pricing' } | Select-Object -First 1
if (-not $pricing) {
    $pricing = @{ Name = 'Trader Pricing'; Items = (New-Object System.Collections.Generic.List[object]) }
    $toc.Add($pricing)
}

$other = @{ Name = 'Other Pages'; Items = (New-Object System.Collections.Generic.List[object]) }

foreach ($slug in ($pageMeta.Keys | Sort-Object)) {
    if ($placed.Contains($slug)) { continue }
    $entry = @{ Name = $pageMeta[$slug].Title; Href = "$slug.md" }
    if ($slug -match 'prices$') { $pricing.Items.Add($entry) } else { $other.Items.Add($entry) }
    [void]$placed.Add($slug)
}

foreach ($section in $toc) {
    if ($section.ContainsKey('Items') -and $SortedSections -contains $section.Name) {
        $sorted = $section.Items | Sort-Object { $_.Name }
        $section.Items.Clear()
        foreach ($i in $sorted) { $section.Items.Add($i) }
    }
}

if ($other.Items.Count -gt 0) { $toc.Add($other) }

$yaml = New-Object System.Collections.Generic.List[string]
$yaml.Add('# Generated by tools/Import-Wiki.ps1 - do not edit by hand.')
$yaml.Add('# Nav order is controlled by _Sidebar.md in the wiki.')
foreach ($node in $toc) {
    if ($node.ContainsKey('Items')) {
        if ($node.Items.Count -eq 0) { continue }
        $yaml.Add("- name: $(ConvertTo-YamlString $node.Name)")
        $yaml.Add('  items:')
        foreach ($i in $node.Items) {
            $yaml.Add("  - name: $(ConvertTo-YamlString $i.Name)")
            $yaml.Add("    href: $($i.Href)")
        }
    } else {
        $yaml.Add("- name: $(ConvertTo-YamlString $node.Name)")
        $yaml.Add("  href: $($node.Href)")
    }
}
Set-Content -Path (Join-Path $OutputPath 'toc.yml') -Value ($yaml -join "`n") -Encoding UTF8

# --- 6. Report --------------------------------------------------------------

$written = (Get-ChildItem $OutputPath -Filter *.md -File).Count
Write-Host ''
Write-Host ("Wrote {0} pages + toc.yml to {1}" -f $written, $OutputPath) -ForegroundColor Green

if ($Stubs.Count -gt 0) {
    Write-Host ''
    Write-Host 'Placeholder pages (linked in the wiki, never written):' -ForegroundColor Yellow
    foreach ($s in $Stubs.Keys) { Write-Host "  - $($Stubs[$s])  ->  $s.md" }
}

if ($delinked.Count -gt 0) {
    Write-Host ''
    Write-Host 'Malformed links converted to plain text:' -ForegroundColor Yellow
    $delinked | Sort-Object -Unique | ForEach-Object { Write-Host "  - $_" }
}

if ($broken.Count -gt 0) {
    Write-Host ''
    Write-Host 'Unresolved links (left as-is, will warn during build):' -ForegroundColor Red
    $broken | Sort-Object -Unique | ForEach-Object { Write-Host "  - $_" }
}

if (-not $KeepClone) { Remove-Item $clonePath -Recurse -Force -ErrorAction SilentlyContinue }
Write-Host ''
