# Checkout pinned RustDesk, apply Tuskdesk overlay, build Windows x86_64 installer EXE.
# Requires the usual RustDesk Windows build toolchain (Flutter, Rust, vcpkg, VS).
#Requires -Version 5.1
param(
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

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
if (-not (Test-Path -LiteralPath $Apply)) { throw "Missing $Apply" }
$pin = Get-PinMap $PinFile

if (-not $WorkRoot) {
    $WorkRoot = Join-Path $env:LOCALAPPDATA ('tuskdesk-build\rustdesk-' + $pin.upstream_tag)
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
    Write-Warning "hbb_common HEAD=$commonHead pin=$($pin.hbb_common_commit) — check submodule pin"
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
        throw "rustdesk build.py failed with code $LASTEXITCODE"
    }
} finally {
    Pop-Location
}

$vendor = Join-Path $ClientRoot 'vendor'
New-Item -ItemType Directory -Force -Path $vendor | Out-Null
$outName = 'tuskdesk-{0}-x86_64.exe' -f $pin.product_version
$out = Join-Path $vendor $outName

$candidates = @(
    (Join-Path $repo 'rustdesk-' + $pin.upstream_version + '-x86_64.exe'),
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
    throw "Build finished but no Tuskdesk/RustDesk EXE found under $repo. Copy the portable/setup EXE to $out manually."
}
Copy-Item -LiteralPath $built -Destination $out -Force
Write-Output $out
