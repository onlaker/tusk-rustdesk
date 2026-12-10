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

function Find-VsInstallPath {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return $null }
    $install = & $vswhere -latest -products * `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 `
        -property installationPath 2>$null
    if ($install) { return ([string]$install).Trim() }
    return $null
}

function Find-MsvcLink {
    $install = Find-VsInstallPath
    if (-not $install) { return $null }
    $link = Get-ChildItem -Path (Join-Path $install 'VC\Tools\MSVC') -Filter link.exe -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\Hostx64\\x64\\link\.exe$' } |
        Select-Object -First 1
    if ($link) { return $link.FullName }
    return $null
}

function Test-IsMsvcLink([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $norm = $Path.Replace('/', '\')
    if ($norm -match '(?i)\\Git\\(usr|mingw64)\\bin\\link\.exe$') { return $false }
    if ($norm -match '(?i)\\VC\\Tools\\MSVC\\.+\\Hostx64\\x64\\link\.exe$') { return $true }
    if ($norm -match '(?i)\\VC\\bin\\') { return $true }
    return $false
}

function Get-FirstLinkOnPath {
    $cmd = Get-Command link.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source) { return [string]$cmd.Source }
    $where = & where.exe link 2>$null
    if ($where) {
        $first = @($where | Where-Object { $_ -and $_.Trim() }) | Select-Object -First 1
        if ($first) { return [string]$first }
    }
    return $null
}

function Import-VsDevEnvironment {
    $install = Find-VsInstallPath
    if (-not $install) { return $false }
    $vcvars = Join-Path $install 'VC\Auxiliary\Build\vcvars64.bat'
    $batchCmd = $null
    if (Test-Path -LiteralPath $vcvars) {
        $batchCmd = '"' + $vcvars + '" && set'
    } else {
        $vsDev = Join-Path $install 'Common7\Tools\VsDevCmd.bat'
        if (-not (Test-Path -LiteralPath $vsDev)) { return $false }
        $batchCmd = '"' + $vsDev + '" -arch=amd64 -host_arch=amd64 && set'
    }
    $lines = & cmd.exe /c $batchCmd 2>$null
    if (-not $lines) { return $false }
    foreach ($line in $lines) {
        if ($line -match '^([^=]+)=(.*)$') {
            Set-Item -Path ('Env:' + $Matches[1]) -Value $Matches[2]
        }
    }
    return $true
}

function Assert-MsvcLinkerReady {
    $imported = Import-VsDevEnvironment
    $msvcLink = Find-MsvcLink
    if ($msvcLink) {
        $env:Path = (Split-Path -Parent $msvcLink) + ';' + $env:Path
    }

    $first = Get-FirstLinkOnPath
    if (Test-IsMsvcLink $first) {
        Write-Host ('Using MSVC linker: {0}' -f $first)
        if ($imported) { Write-Host 'VS x64 environment loaded (vcvars64/VsDevCmd).' }
        return
    }

    $hint = @'
Wrong or missing Microsoft linker (link.exe).

"link: extra operand" usually means PATH hits Git\usr\bin\link (GNU),
not MSVC link.exe from Visual Studio Build Tools.

Immediate check:
  where link
  # first line must be ...\VC\Tools\MSVC\...\Hostx64\x64\link.exe
  # NOT ...\Git\usr\bin\link.exe

Fix:
1. Install Visual Studio Build Tools with "Desktop development with C++"
2. Open "x64 Native Tools Command Prompt for VS" (or "Developer PowerShell for VS")
3. Re-run Build-Tuskdesk.ps1 from that prompt so vcvars is already loaded
'@
    if ($first) {
        throw ("First link.exe on PATH is not MSVC:`n  {0}`n`n{1}" -f $first, $hint)
    }
    if (-not $msvcLink) {
        throw ("MSVC link.exe not found via vswhere.`n`n{0}" -f $hint)
    }
    throw ("MSVC link exists at {0} but is not first on PATH.`n`n{1}" -f $msvcLink, $hint)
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

# Prefer MSVC link over Git\usr\bin\link (GNU) before cargo/flutter build.
Assert-MsvcLinkerReady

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
