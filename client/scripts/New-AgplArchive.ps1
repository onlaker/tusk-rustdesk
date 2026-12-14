# Build the AGPL source archive that ships next to the site EXE.
# Archive = pinned upstream sources + Tuskdesk overlay changes + build scripts.
#Requires -Version 5.1
param(
    [string]$OutDir = '',
    [string]$WorkRoot = ''
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ClientRoot = Split-Path -Parent $ScriptDir
$RepoRoot = Split-Path -Parent $ClientRoot
$OverlayRoot = Join-Path $ClientRoot 'overlay'
$PinFile = Join-Path $OverlayRoot 'upstream.pin'
$BuildOverlay = Join-Path $OverlayRoot 'Build-Tuskdesk.ps1'

function Get-PinMap([string]$Path) {
    $map = @{}
    Get-Content -LiteralPath $Path | ForEach-Object {
        $line = $_.Trim()
        if (-not $line -or $line.StartsWith('#')) { return }
        $i = $line.IndexOf('=')
        if ($i -lt 1) { return }
        $map[$line.Substring(0, $i).Trim()] = $line.Substring($i + 1).Trim()
    }
    return $map
}

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
$pin = Get-PinMap $PinFile
if (-not $OutDir) { $OutDir = Join-Path $ClientRoot 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

# Keep scratch under ASCII SystemDrive path - %TEMP% often lives under a Cyrillic profile.
if (-not $WorkRoot) {
    $drive = $env:SystemDrive
    if ([string]::IsNullOrWhiteSpace($drive)) { $drive = 'C:' }
    $WorkRoot = Join-Path $drive ('tuskdesk-build\agpl-' + [guid]::NewGuid().ToString('n'))
}
$stage = Join-Path $WorkRoot 'stage'
$upstreamRoot = Join-Path $WorkRoot 'upstream'
if (Test-Path -LiteralPath $WorkRoot) { Remove-Item -LiteralPath $WorkRoot -Recurse -Force }
New-Item -ItemType Directory -Force -Path $stage | Out-Null

# 1) Pinned upstream tree with overlay applied (full sources for this binary).
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $BuildOverlay -WorkRoot $upstreamRoot -SkipBuild
if ($LASTEXITCODE -ne 0) { throw "Build-Tuskdesk -SkipBuild failed: $LASTEXITCODE" }
$upstreamRepo = Join-Path $upstreamRoot 'rustdesk'
if (-not (Test-Path -LiteralPath $upstreamRepo)) {
    throw "Overlay checkout missing at $upstreamRepo"
}
$destUpstream = Join-Path $stage 'rustdesk-upstream'
New-Item -ItemType Directory -Force -Path $destUpstream | Out-Null
# Copy without .git to keep the archive focused on sources.
& robocopy $upstreamRepo $destUpstream /E /XD .git target flutter\build /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
$rc = $LASTEXITCODE
if ($rc -ge 8) { throw "robocopy upstream failed: $rc" }

# 2) Overlay inputs + packaging scripts from this repo (the Tuskdesk changes).
$destOverlay = Join-Path $stage 'tuskdesk-overlay'
New-Item -ItemType Directory -Force -Path $destOverlay | Out-Null
Copy-Item -LiteralPath $OverlayRoot -Destination (Join-Path $destOverlay 'overlay') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $ClientRoot 'install.ps1') -Destination (Join-Path $destOverlay 'install.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ClientRoot 'New-TuskSupportClient.ps1') -Destination (Join-Path $destOverlay 'New-TuskSupportClient.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ScriptDir 'New-AgplArchive.ps1') -Destination (Join-Path $destOverlay 'New-AgplArchive.ps1') -Force
Copy-Item -LiteralPath (Join-Path $RepoRoot 'README.md') -Destination (Join-Path $destOverlay 'README.md') -Force

$notice = @"
Tuskdesk $($pin.product_version) - AGPL source bundle
=====================================================

This archive corresponds to the Tuskdesk Windows client built from:

- Upstream RustDesk tag $($pin.upstream_tag) (commit $($pin.upstream_commit))
- hbb_common commit $($pin.hbb_common_commit)
- Tuskdesk overlay under tuskdesk-overlay/overlay
- Installer / packaging scripts under tuskdesk-overlay/

RustDesk is licensed under AGPL-3.0. Tuskdesk is a modified client; this
archive is the Corresponding Source for the binary you received.

Build (Windows):
  powershell -NoProfile -ExecutionPolicy Bypass -File tuskdesk-overlay\overlay\Build-Tuskdesk.ps1

Package site EXE + this archive:
  powershell -NoProfile -ExecutionPolicy Bypass -File tuskdesk-overlay\New-TuskSupportClient.ps1 ...

Contact: ТАСК (if this archive or a download link is unavailable, ask your Tusk engineer).
"@
$utf8 = New-Object System.Text.UTF8Encoding $false
[System.IO.File]::WriteAllText((Join-Path $stage 'NOTICE.txt'), $notice, $utf8)
Copy-Item -LiteralPath $PinFile -Destination (Join-Path $stage 'upstream.pin') -Force

$zipName = 'Tuskdesk-{0}-source.zip' -f $pin.product_version
$zipPath = Join-Path $OutDir $zipName
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
Add-Type -AssemblyName System.IO.Compression.FileSystem
[System.IO.Compression.ZipFile]::CreateFromDirectory($stage, $zipPath)
Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
Write-Output $zipPath
