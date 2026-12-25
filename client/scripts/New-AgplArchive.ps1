# Build the AGPL source archive that ships next to the site EXE.
# Archive = pinned upstream sources + Tuskdesk overlay changes + installer build inputs.
#Requires -Version 5.1
param(
    [string]$OutDir = '',
    [string]$WorkRoot = '',
    # When set, require an existing pin-matching checkout (no network clone).
    [switch]$ReuseExistingCheckout
)

$ErrorActionPreference = 'Stop'
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ClientRoot = Split-Path -Parent $ScriptDir
$RepoRoot = Split-Path -Parent $ClientRoot
$OverlayRoot = Join-Path $ClientRoot 'overlay'
$PinFile = Join-Path $OverlayRoot 'upstream.pin'
$BuildOverlay = Join-Path $OverlayRoot 'Build-Tuskdesk.ps1'
$UiRoot = Join-Path $ClientRoot 'ui'
$ManifestFile = Join-Path $ClientRoot 'installer-require-admin.manifest'

function Get-PowerShellExe {
    $win = Get-Command powershell.exe -ErrorAction SilentlyContinue
    if ($win) { return [string]$win.Source }
    $pwsh = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($pwsh) { return [string]$pwsh.Source }
    throw 'Neither powershell.exe nor pwsh is available to apply the overlay.'
}

function Copy-SourceTree([string]$Source, [string]$Destination, [string[]]$ExcludeDirNames) {
    if (-not (Test-Path -LiteralPath $Source)) { throw "Missing $Source" }
    New-Item -ItemType Directory -Force -Path $Destination | Out-Null
    $exclude = @{}
    foreach ($name in $ExcludeDirNames) { $exclude[$name.ToLowerInvariant()] = $true }
    Get-ChildItem -LiteralPath $Source -Force | ForEach-Object {
        if ($_.PSIsContainer) {
            if ($exclude.ContainsKey($_.Name.ToLowerInvariant())) { return }
            Copy-SourceTree $_.FullName (Join-Path $Destination $_.Name) $ExcludeDirNames
        } else {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $Destination $_.Name) -Force
        }
    }
}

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

function Test-PinnedRustDeskCheckout([string]$RustDeskRoot, [string]$ExpectedCommit) {
    $gitDir = Join-Path $RustDeskRoot '.git'
    if (-not (Test-Path -LiteralPath $gitDir)) { return $false }
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        $head = (git -C $RustDeskRoot rev-parse HEAD 2>$null)
        if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($head)) { return $false }
        return ($head.Trim() -eq $ExpectedCommit)
    } catch {
        return $false
    } finally {
        $ErrorActionPreference = $prevEap
    }
}

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
$pin = Get-PinMap $PinFile
if (-not $OutDir) { $OutDir = Join-Path $ClientRoot 'dist' }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null

$drive = $env:SystemDrive
if ([string]::IsNullOrWhiteSpace($drive) -or -not (Test-Path -LiteralPath $drive)) {
    $drive = [System.IO.Path]::GetTempPath()
}
$defaultBuildRoot = Join-Path $drive ('tuskdesk-build\rustdesk-' + $pin.upstream_tag)
$defaultRepo = Join-Path $defaultBuildRoot 'rustdesk'

# Scratch zip staging (never pollute the reused build tree).
$stageRoot = Join-Path $drive ('tuskdesk-build\agpl-pack-' + [guid]::NewGuid().ToString('n'))
$stage = Join-Path $stageRoot 'stage'
New-Item -ItemType Directory -Force -Path $stage | Out-Null

# Prefer the same ASCII tree Build-Tuskdesk uses when HEAD matches the pin —
# avoids a fresh GitHub clone (schannel/TLS flakes) for AGPL packaging.
$skipClone = $false
$ownedUpstreamRoot = $false
if (-not $WorkRoot) {
    if (Test-PinnedRustDeskCheckout $defaultRepo $pin.upstream_commit) {
        $WorkRoot = $defaultBuildRoot
        $skipClone = $true
        Write-Host ("Reusing pinned checkout for AGPL archive: {0}" -f $defaultRepo)
    } elseif ($ReuseExistingCheckout) {
        throw @"
-ReuseExistingCheckout set but no pin-matching tree at:
  $defaultRepo
  expected commit $($pin.upstream_commit)

Run Build-Tuskdesk.ps1 once (or omit -ReuseExistingCheckout to allow a clone).
"@
    } else {
        $WorkRoot = Join-Path $drive ('tuskdesk-build\agpl-' + [guid]::NewGuid().ToString('n'))
        $ownedUpstreamRoot = $true
        if (Test-Path -LiteralPath $defaultRepo) {
            Write-Warning ("Default build tree exists but pin mismatch or incomplete: {0}" -f $defaultRepo)
            Write-Warning 'Falling back to a fresh AGPL workroot (will clone).'
        }
    }
} elseif ($ReuseExistingCheckout) {
    $candidate = Join-Path $WorkRoot 'rustdesk'
    if (-not (Test-PinnedRustDeskCheckout $candidate $pin.upstream_commit)) {
        throw ("-ReuseExistingCheckout: pin mismatch or missing git checkout at {0}" -f $candidate)
    }
    $skipClone = $true
}

$upstreamRoot = if ($skipClone) { $WorkRoot } else { Join-Path $WorkRoot 'upstream' }
if ($ownedUpstreamRoot -and (Test-Path -LiteralPath $WorkRoot)) {
    Remove-Item -LiteralPath $WorkRoot -Recurse -Force
}

# 1) Pinned upstream tree with overlay applied (full sources for this binary).
$psExe = Get-PowerShellExe
$buildArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $BuildOverlay, '-WorkRoot', $upstreamRoot, '-SkipBuild')
if ($skipClone) { $buildArgs += '-SkipClone' }
& $psExe @buildArgs
if ($LASTEXITCODE -ne 0) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    throw @"
Build-Tuskdesk -SkipBuild failed: $LASTEXITCODE

Often a transient GitHub TLS/schannel failure while cloning rustdesk/rustdesk.
If the site EXE is already packed, re-run AGPL later or pack with -SkipAgplArchive:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 ... -SkipAgplArchive

Or reuse an existing ASCII tree after a successful Build-Tuskdesk.ps1:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\scripts\New-AgplArchive.ps1 -ReuseExistingCheckout
"@
}
$upstreamRepo = Join-Path $upstreamRoot 'rustdesk'
if (-not (Test-Path -LiteralPath $upstreamRepo)) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    throw "Overlay checkout missing at $upstreamRepo"
}
$destUpstream = Join-Path $stage 'rustdesk-upstream'
New-Item -ItemType Directory -Force -Path $destUpstream | Out-Null
# Copy without .git / build outputs to keep the archive focused on sources.
$robocopy = Get-Command robocopy.exe -ErrorAction SilentlyContinue
if (-not $robocopy) { $robocopy = Get-Command robocopy -ErrorAction SilentlyContinue }
if ($robocopy) {
    & $robocopy.Source $upstreamRepo $destUpstream /E /XD .git target flutter\build /NFL /NDL /NJH /NJS /nc /ns /np | Out-Null
    $rc = $LASTEXITCODE
    if ($rc -ge 8) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
        throw "robocopy upstream failed: $rc"
    }
} else {
    Copy-SourceTree $upstreamRepo $destUpstream @('.git', 'target')
    $flutterBuild = Join-Path $destUpstream 'flutter\build'
    if (-not (Test-Path -LiteralPath $flutterBuild)) {
        $flutterBuild = Join-Path $destUpstream 'flutter/build'
    }
    if (Test-Path -LiteralPath $flutterBuild) {
        Remove-Item -LiteralPath $flutterBuild -Recurse -Force
    }
}

# 2) Overlay inputs + packaging scripts from this repo (the Tuskdesk changes).
# Layout matches client\ so New-TuskSupportClient.ps1 can rebuild both installers.
$destOverlay = Join-Path $stage 'tuskdesk-overlay'
New-Item -ItemType Directory -Force -Path $destOverlay | Out-Null
Copy-Item -LiteralPath $OverlayRoot -Destination (Join-Path $destOverlay 'overlay') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $ClientRoot 'install.ps1') -Destination (Join-Path $destOverlay 'install.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ClientRoot 'New-TuskSupportClient.ps1') -Destination (Join-Path $destOverlay 'New-TuskSupportClient.ps1') -Force
Copy-Item -LiteralPath (Join-Path $ClientRoot 'README.md') -Destination (Join-Path $destOverlay 'README.md') -Force
if (-not (Test-Path -LiteralPath $ManifestFile)) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    throw "Missing $ManifestFile"
}
Copy-Item -LiteralPath $ManifestFile -Destination (Join-Path $destOverlay 'installer-require-admin.manifest') -Force
$exampleJson = Join-Path $ClientRoot 'tusk-support.client.json.example'
if (Test-Path -LiteralPath $exampleJson) {
    Copy-Item -LiteralPath $exampleJson -Destination (Join-Path $destOverlay 'tusk-support.client.json.example') -Force
}
# Never copy the gitignored site JSON; it can hold ServerIp / PublicKey / EngineerId.
$secretJson = Join-Path $destOverlay 'tusk-support.client.json'
if (Test-Path -LiteralPath $secretJson) {
    Remove-Item -LiteralPath $secretJson -Force
}
if (-not (Test-Path -LiteralPath $UiRoot)) {
    Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    throw "Missing $UiRoot"
}
Copy-SourceTree $UiRoot (Join-Path $destOverlay 'ui') @('node_modules', 'dist', 'target', 'gen', '.vite')
$destScripts = Join-Path $destOverlay 'scripts'
New-Item -ItemType Directory -Force -Path $destScripts | Out-Null
Copy-Item -LiteralPath (Join-Path $ScriptDir 'New-AgplArchive.ps1') -Destination (Join-Path $destScripts 'New-AgplArchive.ps1') -Force
# Keep the previous archive path so older NOTICE text still finds the pack script.
Copy-Item -LiteralPath (Join-Path $ScriptDir 'New-AgplArchive.ps1') -Destination (Join-Path $destOverlay 'New-AgplArchive.ps1') -Force
Copy-Item -LiteralPath (Join-Path $RepoRoot 'README.md') -Destination (Join-Path $destOverlay 'REPO-README.md') -Force

$notice = @"
Tuskdesk $($pin.product_version) - AGPL source bundle
=====================================================

This archive corresponds to the Tuskdesk Windows client built from:

- Upstream RustDesk tag $($pin.upstream_tag) (commit $($pin.upstream_commit))
- hbb_common commit $($pin.hbb_common_commit)
- Tuskdesk overlay under tuskdesk-overlay/overlay
- Installer / packaging scripts under tuskdesk-overlay/
- Tauri setup-window sources under tuskdesk-overlay/ui
- Administrator manifest tuskdesk-overlay/installer-require-admin.manifest

RustDesk is licensed under AGPL-3.0. Tuskdesk is a modified client; this
archive is the Corresponding Source for the binary you received.

Build overlay client (Windows):
  powershell -NoProfile -ExecutionPolicy Bypass -File tuskdesk-overlay\overlay\Build-Tuskdesk.ps1

Build installer window (Windows; Node.js, Rust, MSVC/lld):
  powershell -NoProfile -ExecutionPolicy Bypass -File tuskdesk-overlay\ui\scripts\Build-TuskSupport.ps1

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
Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
if ($ownedUpstreamRoot) {
    Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
}
Write-Output $zipPath
