# Checkout pinned RustDesk, apply Tuskdesk overlay, build Windows x86_64 installer EXE.
# Requires the usual RustDesk Windows build toolchain (Flutter, Rust, vcpkg, VS).
#Requires -Version 5.1
param(
    # Override checkout/build directory. Must be ASCII-only (no Cyrillic) and without spaces:
    # GNU link.exe / RustDesk Windows builds break on paths like C:\Users\Кирилл Ли\...
    # Env alternative: $env:TUSKDESK_BUILD_ROOT
    [string]$WorkRoot = '',
    [switch]$SkipBuild,
    [switch]$SkipClone
)

$ErrorActionPreference = 'Stop'
$OverlayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$ClientRoot = Split-Path -Parent $OverlayRoot
$PinFile = Join-Path $OverlayRoot 'upstream.pin'
$Apply = Join-Path $OverlayRoot 'Apply-Overlay.ps1'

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

# RustDesk Windows / GNU link: non-ASCII or spaces in the build path break the linker
# ("extra operand" with octal-escaped Cyrillic). Keep the tree under an ASCII path.
function Test-SafeBuildPath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    foreach ($ch in $Path.ToCharArray()) {
        $code = [int][char]$ch
        if ($code -lt 32 -or $code -gt 126) { return $false }
        if ($ch -eq ' ') { return $false }
    }
    return $true
}

function Get-DefaultBuildRoot([string]$UpstreamTag) {
    $drive = $env:SystemDrive
    if ([string]::IsNullOrWhiteSpace($drive)) { $drive = 'C:' }
    return (Join-Path $drive ('tuskdesk-build\rustdesk-' + $UpstreamTag))
}

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
if (-not (Test-Path -LiteralPath $Apply)) { throw "Missing $Apply" }
$pin = Get-PinMap $PinFile

$requested = $WorkRoot
if (-not $requested) { $requested = [string]$env:TUSKDESK_BUILD_ROOT }
$requested = $requested.Trim()
$defaultRoot = Get-DefaultBuildRoot $pin.upstream_tag

if (-not $requested) {
    $WorkRoot = $defaultRoot
    Write-Host ("Build root (ASCII default): {0}" -f $WorkRoot)
} elseif (-not (Test-SafeBuildPath $requested)) {
    Write-Warning ("Build path is not safe for RustDesk/GNU link (non-ASCII or spaces): {0}" -f $requested)
    Write-Warning ("Auto-switching to ASCII path: {0}" -f $defaultRoot)
    Write-Warning 'Pass -WorkRoot or set $env:TUSKDESK_BUILD_ROOT to an ASCII path without spaces to override.'
    $WorkRoot = $defaultRoot
} else {
    $WorkRoot = $requested
    Write-Host ("Build root: {0}" -f $WorkRoot)
}

if (-not (Test-SafeBuildPath $WorkRoot)) {
    throw ("Refusing build root '{0}'. Use an ASCII path without spaces, e.g. {1}" -f $WorkRoot, $defaultRoot)
}

New-Item -ItemType Directory -Force -Path $WorkRoot | Out-Null
$repo = Join-Path $WorkRoot 'rustdesk'

if (-not $SkipClone) {
    if (Test-Path -LiteralPath (Join-Path $repo '.git')) {
        Push-Location $repo
        try {
            git fetch --tags origin
            git checkout --force $pin.upstream_tag
            git submodule update --init --recursive
            git reset --hard $pin.upstream_commit
            git submodule update --init --recursive
        } finally {
            Pop-Location
        }
    } else {
        git clone --depth 1 --branch $pin.upstream_tag $pin.upstream_repo $repo
        Push-Location $repo
        try {
            git fetch --depth 1 origin $pin.upstream_commit
            git checkout --force $pin.upstream_commit
            git submodule update --init --recursive
        } finally {
            Pop-Location
        }
    }
    $head = (git -C $repo rev-parse HEAD).Trim()
    if ($head -ne $pin.upstream_commit) {
        throw "Pinned commit mismatch: HEAD=$head expected=$($pin.upstream_commit)"
    }
}

& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $Apply -RustDeskRoot $repo
if ($LASTEXITCODE -ne 0) { throw "Apply-Overlay failed: $LASTEXITCODE" }

$commonHead = (git -C (Join-Path $repo 'libs\hbb_common') rev-parse HEAD).Trim()
if ($commonHead -ne $pin.hbb_common_commit) {
    Write-Warning ('hbb_common HEAD={0} pin={1} - check submodule pin' -f $commonHead, $pin.hbb_common_commit)
}

if ($SkipBuild) {
    Write-Output $repo
    return
}

Push-Location $repo
try {
    # Official Windows flutter build entry used by RustDesk CI / docs.
    python3 build.py --flutter --portable
    if ($LASTEXITCODE -ne 0) {
        throw ('rustdesk build.py failed with code {0}' -f $LASTEXITCODE)
    }
} finally {
    Pop-Location
}

$vendor = Join-Path $ClientRoot 'vendor'
New-Item -ItemType Directory -Force -Path $vendor | Out-Null
$outName = 'tuskdesk-{0}-x86_64.exe' -f $pin.product_version
$out = Join-Path $vendor $outName

$candidates = @(
    (Join-Path $repo ('rustdesk-{0}-x86_64.exe' -f $pin.upstream_version)),
    (Join-Path $repo 'flutter\build\windows\x64\runner\Release\rustdesk.exe')
)
# Prefer generated portable/installer artifacts from build.py output dirs.
Get-ChildItem -LiteralPath $repo -Filter '*.exe' -Recurse -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -match 'rustdesk|tuskdesk' -and $_.Length -gt 5MB } |
    Sort-Object LastWriteTime -Descending |
    Select-Object -First 8 |
    ForEach-Object { $candidates += $_.FullName }

$built = $null
foreach ($c in $candidates) {
    if ($c -and (Test-Path -LiteralPath $c)) { $built = $c; break }
}
if (-not $built) {
    throw ('Build finished but no Tuskdesk/RustDesk EXE found under {0}. Copy the portable/setup EXE to {1} manually.' -f $repo, $out)
}
Copy-Item -LiteralPath $built -Destination $out -Force
Write-Output $out
