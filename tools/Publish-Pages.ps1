<#
.SYNOPSIS
    Imports the wiki, builds the site, and publishes it to the gh-pages branch.

.DESCRIPTION
    The manual equivalent of .github/workflows/docs.yml, for when GitHub Actions
    is unavailable. Pages is currently configured as a branch deploy
    (gh-pages, root), so this script is what actually publishes the site.

    Run it after editing the wiki, the theme, or the landing page:

        pwsh tools/Publish-Pages.ps1

    If Actions is ever restored, switch Pages back to "GitHub Actions" under
    Settings -> Pages and the workflow takes over again. Nothing here needs
    changing - the two paths build the site identically.

.PARAMETER Remote
    Repository to publish to. Derived from this repo's origin remote when
    omitted, so renaming the GitHub account or repo needs no edit here.

.PARAMETER Branch
    Branch Pages serves from.

.PARAMETER SkipImport
    Reuse the existing docs/ folder instead of re-cloning the wiki. Useful when
    iterating on the theme.

.PARAMETER WhatIf
    Build and stage everything, report what would change, but do not push.
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [string] $Remote,
    [string] $Branch = 'gh-pages',
    [switch] $SkipImport
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$repoRoot = Split-Path -Parent $PSScriptRoot
$siteDir  = Join-Path $repoRoot '_site'
$stage    = Join-Path ([System.IO.Path]::GetTempPath()) "sudo-pages-publish"

if (-not $Remote) {
    $Remote = git -C $repoRoot remote get-url origin 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $Remote) {
        throw "No origin remote found. Pass -Remote explicitly."
    }
    $Remote = $Remote.Trim()
}

# Project Pages URL is https://<owner>.github.io/<repo>/, owner lowercased.
$siteUrl = 'the Pages URL for this repo'
if ($Remote -match 'github\.com[:/]([^/]+)/([^/]+?)(\.git)?$') {
    $siteUrl = "https://$($Matches[1].ToLowerInvariant()).github.io/$($Matches[2])/"
}

function Step($msg) { Write-Host "`n==> $msg" -ForegroundColor Cyan }

# --- 1. Import the wiki ----------------------------------------------------

if ($SkipImport) {
    Step 'Skipping wiki import (-SkipImport)'
} else {
    Step 'Importing wiki'
    & (Join-Path $PSScriptRoot 'Import-Wiki.ps1')
}

# --- 2. Build --------------------------------------------------------------

Step 'Building site'

# docfx does not prune its output directory. Without this, a file deleted from
# source stays in _site and keeps getting published indefinitely - which is
# exactly how a removed image survived three deploys.
if (Test-Path $siteDir) { Remove-Item $siteDir -Recurse -Force }

$docfx = Get-Command docfx -ErrorAction SilentlyContinue
if (-not $docfx) {
    $candidate = Join-Path $HOME '.dotnet/tools/docfx'
    if ($IsWindows) { $candidate += '.exe' }
    if (Test-Path $candidate) {
        $docfx = $candidate
    } else {
        throw "docfx not found. Install it with: dotnet tool install -g docfx"
    }
} else {
    $docfx = $docfx.Source
}

Push-Location $repoRoot
try {
    & $docfx (Join-Path $repoRoot 'docfx.json')
    if ($LASTEXITCODE -ne 0) { throw "docfx build failed with exit code $LASTEXITCODE" }
} finally {
    Pop-Location
}

if (-not (Test-Path (Join-Path $siteDir 'index.html'))) {
    throw "Build produced no index.html at $siteDir"
}

# --- 3. Stage the branch ---------------------------------------------------

Step "Staging $Branch"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }

# Shallow clone of just the publish branch, so history stays intact and each
# publish is a normal commit rather than a force-push.
git clone --quiet --depth 1 --branch $Branch --single-branch $Remote $stage 2>$null
if ($LASTEXITCODE -ne 0) {
    Write-Host "  Branch $Branch does not exist yet - creating it."
    New-Item -ItemType Directory -Path $stage -Force | Out-Null
    git -C $stage init -q -b $Branch
    git -C $stage remote add origin $Remote
} else {
    # Drop tracked files so pages deleted from the wiki disappear from the site.
    # Only touches git-tracked paths, never .git itself.
    git -C $stage rm -r -q --ignore-unmatch . | Out-Null
}

# A fresh clone inherits no identity when none is set globally, and git refuses
# to commit without one. Carry over whatever the source repo uses.
$gitName  = git -C $repoRoot config user.name
$gitEmail = git -C $repoRoot config user.email
if (-not $gitName)  { $gitName  = git config --global user.name }
if (-not $gitEmail) { $gitEmail = git config --global user.email }
if (-not $gitName -or -not $gitEmail) {
    throw "No git identity found. Set one with: git config user.name '<name>' and git config user.email '<email>'"
}
git -C $stage config user.name  $gitName
git -C $stage config user.email $gitEmail

Copy-Item (Join-Path $siteDir '*') -Destination $stage -Recurse -Force

# GitHub runs Jekyll on branch deploys unless this file is present, which would
# strip any path beginning with an underscore.
New-Item -ItemType File -Path (Join-Path $stage '.nojekyll') -Force | Out-Null

git -C $stage add -A 2>$null | Out-Null

$pending = git -C $stage status --porcelain
if (-not $pending) {
    Step 'No changes to publish - site is already up to date.'
    return
}

$changed = ($pending | Measure-Object -Line).Lines
Write-Host "  $changed file(s) changed."

# --- 4. Publish ------------------------------------------------------------

if (-not $PSCmdlet.ShouldProcess($Remote, "push $changed file(s) to $Branch")) {
    Write-Host "`nWhatIf: staged at $stage, nothing pushed." -ForegroundColor Yellow
    return
}

Step "Publishing to $Branch"
$stamp = (Get-Date).ToString('yyyy-MM-dd HH:mm')
git -C $stage commit -q -m "Publish built site ($stamp)

Generated output only. Source lives on main; rebuild with
tools/Import-Wiki.ps1 followed by docfx docfx.json."
if ($LASTEXITCODE -ne 0) { throw "git commit failed with exit code $LASTEXITCODE" }

git -C $stage push -q origin $Branch
if ($LASTEXITCODE -ne 0) { throw "git push failed with exit code $LASTEXITCODE" }

Write-Host "`nPublished. GitHub Pages usually takes under a minute to serve it." -ForegroundColor Green
Write-Host "$siteUrl`n"
