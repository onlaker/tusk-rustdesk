# Checkout pinned RustDesk, apply Tuskdesk overlay, build Windows x86_64 installer EXE.
# Requires RustDesk Windows toolchain: Flutter, Rust, VCPKG_ROOT, VS C++, LLVM/Clang (clang-cl + LIBCLANG_PATH).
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

function Test-IsClangCl([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $false }
    $name = [System.IO.Path]::GetFileNameWithoutExtension($Path)
    return ($name -ieq 'clang-cl')
}

function Find-ClangCl {
    $candidates = New-Object System.Collections.Generic.List[string]

    foreach ($envName in @('CXX', 'CC', 'CXX_x86_64_pc_windows_msvc', 'CC_x86_64_pc_windows_msvc')) {
        $val = [Environment]::GetEnvironmentVariable($envName)
        if ($val -and (Test-IsClangCl $val) -and (Test-Path -LiteralPath $val)) {
            $candidates.Add($val)
        }
    }

    $cmd = Get-Command clang-cl.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source) { $candidates.Add([string]$cmd.Source) }

    if ($env:LLVM_PATH) {
        $candidates.Add((Join-Path $env:LLVM_PATH 'bin\clang-cl.exe'))
        $candidates.Add((Join-Path $env:LLVM_PATH 'clang-cl.exe'))
    }

    foreach ($root in @(
            ${env:ProgramFiles},
            ${env:ProgramFiles(x86)},
            (Join-Path ${env:ProgramFiles} 'LLVM'),
            (Join-Path ${env:ProgramFiles(x86)} 'LLVM')
        )) {
        if (-not $root) { continue }
        $candidates.Add((Join-Path $root 'bin\clang-cl.exe'))
        $candidates.Add((Join-Path $root 'clang-cl.exe'))
    }

    $vs = Find-VsInstallPath
    if ($vs) {
        $candidates.Add((Join-Path $vs 'VC\Tools\Llvm\x64\bin\clang-cl.exe'))
        $candidates.Add((Join-Path $vs 'VC\Tools\Llvm\bin\clang-cl.exe'))
        Get-ChildItem -Path (Join-Path $vs 'VC\Tools\Llvm') -Filter clang-cl.exe -Recurse -ErrorAction SilentlyContinue |
            Select-Object -First 4 |
            ForEach-Object { $candidates.Add($_.FullName) }
    }

    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $vswhere) {
        $clangRoot = & $vswhere -latest -products * `
            -requires Microsoft.VisualStudio.Component.VC.Llvm.Clang `
            -property installationPath 2>$null
        if ($clangRoot) {
            $clangRoot = ([string]$clangRoot).Trim()
            $candidates.Add((Join-Path $clangRoot 'VC\Tools\Llvm\x64\bin\clang-cl.exe'))
            $candidates.Add((Join-Path $clangRoot 'VC\Tools\Llvm\bin\clang-cl.exe'))
        }
    }

    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c) -and (Test-IsClangCl $c)) {
            return (Resolve-Path -LiteralPath $c).Path
        }
    }
    return $null
}

function Find-LibClangDir([string]$ClangClPath) {
    if ($env:LIBCLANG_PATH) {
        $existing = $env:LIBCLANG_PATH.Trim().TrimEnd('\')
        if ((Test-Path -LiteralPath (Join-Path $existing 'libclang.dll')) -or
            (Test-Path -LiteralPath (Join-Path $existing 'libclang.lib'))) {
            return $existing
        }
    }

    $dirs = New-Object System.Collections.Generic.List[string]
    if ($ClangClPath) {
        $bin = Split-Path -Parent $ClangClPath
        $dirs.Add($bin)
        $dirs.Add((Join-Path (Split-Path -Parent $bin) 'lib'))
        $dirs.Add((Join-Path (Split-Path -Parent $bin) 'bin'))
    }
    if ($env:LLVM_PATH) {
        $dirs.Add((Join-Path $env:LLVM_PATH 'bin'))
        $dirs.Add((Join-Path $env:LLVM_PATH 'lib'))
        $dirs.Add($env:LLVM_PATH)
    }
    foreach ($root in @(${env:ProgramFiles}, ${env:ProgramFiles(x86)})) {
        if (-not $root) { continue }
        $dirs.Add((Join-Path $root 'LLVM\bin'))
        $dirs.Add((Join-Path $root 'LLVM\lib'))
    }
    $vs = Find-VsInstallPath
    if ($vs) {
        $dirs.Add((Join-Path $vs 'VC\Tools\Llvm\x64\bin'))
        $dirs.Add((Join-Path $vs 'VC\Tools\Llvm\bin'))
    }

    foreach ($d in $dirs) {
        if (-not $d) { continue }
        if (Test-Path -LiteralPath (Join-Path $d 'libclang.dll')) { return $d }
    }
    return $null
}

function Assert-VcpkgRootReady {
    $root = [string]$env:VCPKG_ROOT
    if ([string]::IsNullOrWhiteSpace($root)) {
        throw @'
VCPKG_ROOT is not set.

RustDesk Windows builds need vcpkg (official docs / CI). Example:
  git clone https://github.com/microsoft/vcpkg C:\vcpkg
  C:\vcpkg\bootstrap-vcpkg.bat
  setx VCPKG_ROOT C:\vcpkg
  # new shell, then:
  %VCPKG_ROOT%\vcpkg install libvpx:x64-windows-static libyuv:x64-windows-static opus:x64-windows-static aom:x64-windows-static

Then re-run Build-Tuskdesk.ps1 from a shell where VCPKG_ROOT is set.
'@
    }
    $vcpkgExe = Join-Path $root 'vcpkg.exe'
    if (-not (Test-Path -LiteralPath $vcpkgExe)) {
        throw ("VCPKG_ROOT={0} but vcpkg.exe not found. Point VCPKG_ROOT at a bootstrapped vcpkg tree." -f $root)
    }
    Write-Host ('Using VCPKG_ROOT: {0}' -f $root)
}

function Assert-ClangClReady {
    # rustdesk-org/rust-webm (webm-sys) unconditionally passes GCC flags
    # (-fno-rtti -std=gnu++11 -fno-exceptions). MSVC cl.exe rejects them (D9002 / exit 2).
    # Official RustDesk Windows CI installs LLVM/Clang; clang-cl accepts those flags
    # while still targeting the MSVC ABI/linker.
    $clangCl = Find-ClangCl
    if (-not $clangCl) {
        throw @'
clang-cl.exe not found (required for webm-sys / RustDesk Windows MSVC build).

Cause:
  webm-sys build.rs always passes -fno-rtti -std=gnu++11 -fno-exceptions.
  MSVC cl.exe does not accept those flags (warning D9002, then build exit 2).

Official path (same as rustdesk/rustdesk Windows CI): install LLVM/Clang and put it on PATH.

Option A - LLVM release (recommended, matches CI LLVM_VERSION ~15+):
  1. Install from https://github.com/llvm/llvm-project/releases
     (Windows x64 installer, e.g. LLVM-15.0.6-win64.exe) or https://releases.llvm.org/
  2. Tick "Add LLVM to the system PATH" OR add "C:\Program Files\LLVM\bin" to PATH
  3. setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"
  4. Open a new shell and re-run Build-Tuskdesk.ps1

Option B - Visual Studio "C++ Clang tools for Windows":
  VS Installer -> Modify -> Individual components ->
    "C++ Clang Compiler for Windows" (Microsoft.VisualStudio.Component.VC.Llvm.Clang)
  Then re-run from "x64 Native Tools Command Prompt for VS".

Optional override:
  $env:CC = "C:\Program Files\LLVM\bin\clang-cl.exe"
  $env:CXX = $env:CC
'@
    }

    $clangBin = Split-Path -Parent $clangCl
    $env:Path = $clangBin + ';' + $env:Path
    $env:CC = $clangCl
    $env:CXX = $clangCl
    $env:CC_x86_64_pc_windows_msvc = $clangCl
    $env:CXX_x86_64_pc_windows_msvc = $clangCl
    # Newer cc-rs: prefer clang-cl over cl.exe when both exist.
    $env:CC_PREFER_CLANG_CL_OVER_MSVC = '1'

    # Drop stale GCC/MSVC flag soup that would confuse clang-cl / cl discovery.
    foreach ($n in @('CFLAGS', 'CXXFLAGS', 'CFLAGS_x86_64_pc_windows_msvc', 'CXXFLAGS_x86_64_pc_windows_msvc')) {
        if (Test-Path -Path ('Env:' + $n)) {
            Remove-Item -Path ('Env:' + $n) -ErrorAction SilentlyContinue
        }
    }

    $libclangDir = Find-LibClangDir $clangCl
    if (-not $libclangDir) {
        throw @'
LIBCLANG_PATH / libclang.dll not found.

bindgen (RustDesk deps) needs LLVM libclang on Windows.
After installing LLVM:
  setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"
Open a new shell, confirm:
  dir "$env:LIBCLANG_PATH\libclang.dll"
Then re-run Build-Tuskdesk.ps1.
'@
    }
    $env:LIBCLANG_PATH = $libclangDir

    Write-Host ('Using clang-cl (webm-sys): {0}' -f $clangCl)
    Write-Host ('LIBCLANG_PATH: {0}' -f $env:LIBCLANG_PATH)
    Write-Host 'CC/CXX forced to clang-cl; CC_PREFER_CLANG_CL_OVER_MSVC=1'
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
# RustDesk Windows requires vcpkg + LLVM/clang-cl (webm-sys GCC flags break cl.exe).
Assert-VcpkgRootReady
Assert-ClangClReady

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
