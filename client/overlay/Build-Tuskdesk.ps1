# Checkout pinned RustDesk, apply Tuskdesk overlay, build Windows x86_64 installer EXE.
# Requires RustDesk Windows toolchain: Flutter, Rust, VCPKG_ROOT, VS C++ (MSVC cl/link), LLVM libclang (bindgen).
# webm-sys is patched for MSVC cl; do not force global CC/CXX=clang-cl (breaks dylib_virtual_display).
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
    if ([string]::IsNullOrWhiteSpace($drive) -or -not (Test-Path -LiteralPath $drive)) {
        $drive = [System.IO.Path]::GetTempPath()
    }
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

function Get-MsvcVersionKey([string]$VersionFolderName) {
    # "14.52.37025" -> sortable Version; invalid names sort as 0.0.
    try {
        return [version]$VersionFolderName
    } catch {
        return [version]'0.0'
    }
}

function Get-MsvcToolsetInfos {
    # Prefer the newest VC\Tools\MSVC\<ver>\bin\Hostx64\x64 (not the first recursive hit).
    # Mixing an older cl.exe with newer STL headers causes STL1001 (expected MSVC 19.52+).
    $install = Find-VsInstallPath
    if (-not $install) { return @() }
    $msvcRoot = Join-Path $install 'VC\Tools\MSVC'
    if (-not (Test-Path -LiteralPath $msvcRoot)) { return @() }

    $list = New-Object System.Collections.Generic.List[object]
    Get-ChildItem -LiteralPath $msvcRoot -Directory -ErrorAction SilentlyContinue | ForEach-Object {
        $verName = $_.Name
        $bin = Join-Path $_.FullName 'bin\Hostx64\x64'
        $cl = Join-Path $bin 'cl.exe'
        $link = Join-Path $bin 'link.exe'
        if ((Test-Path -LiteralPath $cl) -and (Test-Path -LiteralPath $link)) {
            $list.Add([pscustomobject]@{
                    VersionName = $verName
                    VersionKey  = (Get-MsvcVersionKey $verName)
                    BinDir      = $bin
                    ClPath      = $cl
                    LinkPath    = $link
                    InstallPath = $install
                })
        }
    }
    return @($list | Sort-Object -Property VersionKey -Descending)
}

function Find-NewestMsvcToolset {
    $all = Get-MsvcToolsetInfos
    if ($all -and $all.Count -gt 0) { return $all[0] }
    return $null
}

function Find-MsvcLink {
    $toolset = Find-NewestMsvcToolset
    if ($toolset) { return [string]$toolset.LinkPath }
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

function Get-FirstClOnPath {
    $cmd = Get-Command cl.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd -and $cmd.Source) { return [string]$cmd.Source }
    $where = & where.exe cl 2>$null
    if ($where) {
        $first = @($where | Where-Object { $_ -and $_.Trim() }) | Select-Object -First 1
        if ($first) { return [string]$first }
    }
    return $null
}

function Import-VsDevEnvironment([string]$VcVersionName = '') {
    $install = Find-VsInstallPath
    if (-not $install) { return $false }
    $vcvarsAll = Join-Path $install 'VC\Auxiliary\Build\vcvarsall.bat'
    $vcvars64 = Join-Path $install 'VC\Auxiliary\Build\vcvars64.bat'
    $batchCmd = $null
    # Pin -vcvars_ver so INCLUDE/LIB match the newest toolset (avoids STL1001 mismatch).
    if ((Test-Path -LiteralPath $vcvarsAll) -and -not [string]::IsNullOrWhiteSpace($VcVersionName)) {
        $batchCmd = '"' + $vcvarsAll + '" x64 -vcvars_ver=' + $VcVersionName + ' && set'
    } elseif (Test-Path -LiteralPath $vcvars64) {
        if (-not [string]::IsNullOrWhiteSpace($VcVersionName)) {
            $batchCmd = '"' + $vcvars64 + '" -vcvars_ver=' + $VcVersionName + ' && set'
        } else {
            $batchCmd = '"' + $vcvars64 + '" && set'
        }
    } else {
        $vsDev = Join-Path $install 'Common7\Tools\VsDevCmd.bat'
        if (-not (Test-Path -LiteralPath $vsDev)) { return $false }
        if (-not [string]::IsNullOrWhiteSpace($VcVersionName)) {
            $batchCmd = '"' + $vsDev + '" -arch=amd64 -host_arch=amd64 -vcvars_ver=' + $VcVersionName + ' && set'
        } else {
            $batchCmd = '"' + $vsDev + '" -arch=amd64 -host_arch=amd64 && set'
        }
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

function Set-NewestMsvcBinFirstOnPath([string]$NewestBinDir) {
    if ([string]::IsNullOrWhiteSpace($NewestBinDir)) { return }
    $newestNorm = $NewestBinDir.TrimEnd('\').ToLowerInvariant()
    $parts = @($env:Path -split ';' | Where-Object { $_ -and $_.Trim() })
    $kept = New-Object System.Collections.Generic.List[string]
    foreach ($p in $parts) {
        $n = $p.TrimEnd('\').ToLowerInvariant()
        # Drop every Hostx64\x64 MSVC bin; re-add newest at front so cl/link/headers match.
        if ($n -match '(?i)\\vc\\tools\\msvc\\[^\\]+\\bin\\hostx64\\x64$') { continue }
        if ($n -eq $newestNorm) { continue }
        $kept.Add($p)
    }
    $env:Path = $NewestBinDir + ';' + ($kept -join ';')
}

function Assert-MsvcLinkerReady {
    $toolset = Find-NewestMsvcToolset
    $vcVer = if ($toolset) { [string]$toolset.VersionName } else { '' }
    $imported = Import-VsDevEnvironment -VcVersionName $vcVer

    if ($toolset) {
        Set-NewestMsvcBinFirstOnPath $toolset.BinDir
        Write-Host ('Using MSVC toolset: {0}' -f $toolset.VersionName)
        Write-Host ('Using MSVC cl: {0}' -f $toolset.ClPath)
        Write-Host ('Using MSVC linker: {0}' -f $toolset.LinkPath)
    } else {
        $msvcLink = Find-MsvcLink
        if ($msvcLink) {
            Set-NewestMsvcBinFirstOnPath (Split-Path -Parent $msvcLink)
        }
    }

    $firstLink = Get-FirstLinkOnPath
    $firstCl = Get-FirstClOnPath
    if ($toolset -and $firstCl -and ($firstCl -ne $toolset.ClPath)) {
        Write-Warning ("First cl.exe on PATH is not the newest toolset:`n  PATH: {0}`n  expected: {1}" -f $firstCl, $toolset.ClPath)
    }
    if (Test-IsMsvcLink $firstLink) {
        if ($imported) {
            Write-Host ('VS x64 environment loaded (vcvars, -vcvars_ver={0}).' -f $(if ($vcVer) { $vcVer } else { 'default' }))
        }
        if ($firstLink -and $toolset -and ($firstLink -ne $toolset.LinkPath)) {
            Write-Warning ("First link.exe on PATH differs from newest toolset:`n  PATH: {0}`n  expected: {1}" -f $firstLink, $toolset.LinkPath)
        }
        return
    }

    $hint = @'
Wrong or missing Microsoft linker (link.exe).

"link: extra operand" usually means PATH hits Git\usr\bin\link (GNU),
not MSVC link.exe from Visual Studio Build Tools.

STL1001 "expected MSVC Compiler 19.52 or newer" usually means an older
cl.exe (e.g. 14.44) is first on PATH while INCLUDE points at a newer
toolset (e.g. 14.52). Build-Tuskdesk prefers the newest Hostx64\x64 bin.

Immediate check:
  where link
  where cl
  # first lines must be the SAME newest ...\MSVC\<ver>\bin\Hostx64\x64\...
  # NOT ...\Git\usr\bin\link.exe
  # NOT an older MSVC\<older-ver>\... while headers are newer

Fix:
1. Install Visual Studio Build Tools with "Desktop development with C++"
2. Open "x64 Native Tools Command Prompt for VS" (or "Developer PowerShell for VS")
3. Re-run Build-Tuskdesk.ps1 from that prompt so vcvars is already loaded
4. Interim: put ...\MSVC\<newest>\bin\HostX64\x64 ahead of older toolsets on PATH
'@
    if ($firstLink) {
        throw ("First link.exe on PATH is not MSVC:`n  {0}`n`n{1}" -f $firstLink, $hint)
    }
    if (-not $toolset) {
        throw ("MSVC Hostx64\x64 toolset not found via vswhere.`n`n{0}" -f $hint)
    }
    throw ("MSVC link exists at {0} but is not first on PATH.`n`n{1}" -f $toolset.LinkPath, $hint)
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
  # new shell, then (README minimum):
  %VCPKG_ROOT%\vcpkg install libvpx:x64-windows-static libyuv:x64-windows-static opus:x64-windows-static aom:x64-windows-static
  # Or from the rustdesk checkout (matches CI / vcpkg.json, includes ffmpeg for --hwcodec):
  #   %VCPKG_ROOT%\vcpkg install --triplet x64-windows-static --x-install-root=%VCPKG_ROOT%\installed

Then re-run Build-Tuskdesk.ps1 from a shell where VCPKG_ROOT is set.
'@
    }
    $vcpkgExe = Join-Path $root 'vcpkg.exe'
    if (-not (Test-Path -LiteralPath $vcpkgExe)) {
        throw ("VCPKG_ROOT={0} but vcpkg.exe not found. Point VCPKG_ROOT at a bootstrapped vcpkg tree." -f $root)
    }
    Write-Host ('Using VCPKG_ROOT: {0}' -f $root)

    # Soft check: classic static libs (README). Missing → clear early error instead of late linker fail.
    $libDir = Join-Path $root 'installed\x64-windows-static\lib'
    $need = @('vpx.lib', 'yuv.lib', 'opus.lib', 'aom.lib')
    $missing = @()
    if (Test-Path -LiteralPath $libDir) {
        foreach ($n in $need) {
            $hit = Get-ChildItem -LiteralPath $libDir -Filter $n -ErrorAction SilentlyContinue |
                Select-Object -First 1
            if (-not $hit) {
                # some ports use lib-prefixed names
                $alt = Get-ChildItem -LiteralPath $libDir -Filter ("lib" + $n) -ErrorAction SilentlyContinue |
                    Select-Object -First 1
                if (-not $alt) { $missing += $n }
            }
        }
    } else {
        $missing = $need
    }
    if ($missing.Count -gt 0) {
        throw ("VCPKG static libs missing under {0}: {1}`nInstall:`n  {2} install libvpx:x64-windows-static libyuv:x64-windows-static opus:x64-windows-static aom:x64-windows-static" -f $libDir, ($missing -join ', '), $vcpkgExe)
    }
    Write-Host ('VCPKG x64-windows-static libs OK: {0}' -f $libDir)
}

function Assert-RustCargoReady {
    Ensure-CargoBinOnPath
    $rustc = Get-Command rustc -ErrorAction SilentlyContinue | Select-Object -First 1
    $cargo = Get-Command cargo -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $rustc -or -not $cargo) {
        throw @'
Rust toolchain not found (need rustc + cargo on PATH).

Install from https://rustup.rs (MSVC host: x86_64-pc-windows-msvc).
RustDesk 1.5.4 Windows CI uses rustc 1.75; Flutter path often works on newer stable.
Then open a new shell and re-run Build-Tuskdesk.ps1.
'@
    }
    $ver = (& rustc --version 2>&1 | Out-String).Trim()
    Write-Host ('Using Rust: {0}' -f $ver)
}

function Assert-PythonReady {
    # Windows Python often installs `python.exe` only; build.py is invoked as python3 in CI.
    $script:PythonCmd = $null
    foreach ($name in @('python3', 'python', 'py')) {
        $cmd = Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $cmd) { continue }
        try {
            if ($name -eq 'py') {
                $out = & $name -3 --version 2>&1 | Out-String
                if ($LASTEXITCODE -eq 0 -or $out -match 'Python 3') {
                    $script:PythonCmd = @($name, '-3')
                    Write-Host ('Using Python: {0} -3 ({1})' -f $name, $out.Trim())
                    return
                }
            } else {
                $out = & $name --version 2>&1 | Out-String
                if ($out -match 'Python 3') {
                    $script:PythonCmd = @($name)
                    Write-Host ('Using Python: {0} ({1})' -f $name, $out.Trim())
                    return
                }
            }
        } catch { }
    }
    throw @'
Python 3 not found on PATH (required for build.py and portable packer).

Install Python 3 from https://www.python.org/downloads/ (tick "Add python.exe to PATH")
or `winget install Python.Python.3.12`, then confirm:
  python --version
  # or: python3 --version
Also needed later: pip install brotli (libs/portable/requirements.txt).
'@
}

function Invoke-RepoPython {
    param([Parameter(ValueFromRemainingArguments = $true)][string[]]$PythonArgs)
    if (-not $script:PythonCmd -or $script:PythonCmd.Count -lt 1) {
        Assert-PythonReady
    }
    & $script:PythonCmd[0] @($script:PythonCmd | Select-Object -Skip 1) @PythonArgs
    return $LASTEXITCODE
}

function Clear-ForcedClangClCompilerEnv {
    # Previous Build-Tuskdesk runs forced CC/CXX=clang-cl for webm-sys; that also compiled
    # dylib_virtual_display IddController.c with clang-cl and failed on format-security.
    # Prefer MSVC cl.exe globally; webm-sys is patched instead (Ensure-WebmSysMsvcPatch).
    if (Test-Path Env:CC_PREFER_CLANG_CL_OVER_MSVC) {
        Remove-Item Env:CC_PREFER_CLANG_CL_OVER_MSVC -ErrorAction SilentlyContinue
        Write-Host 'Cleared CC_PREFER_CLANG_CL_OVER_MSVC (use MSVC cl.exe).'
    }
    foreach ($n in @(
            'CC', 'CXX',
            'CC_x86_64_pc_windows_msvc', 'CXX_x86_64_pc_windows_msvc',
            'HOST_CC', 'HOST_CXX'
        )) {
        $val = [Environment]::GetEnvironmentVariable($n)
        if ($val -and (Test-IsClangCl $val)) {
            Remove-Item -Path ('Env:' + $n) -ErrorAction SilentlyContinue
            Write-Host ('Cleared {0} (was clang-cl); MSVC cl.exe will be used.' -f $n)
        }
    }
}

function Assert-LibClangReady {
    # bindgen (scrap and others) needs libclang on Windows. Official RustDesk CI installs LLVM.
    # Do NOT force CC/CXX=clang-cl: that breaks dylib_virtual_display (IddController.c).
    Clear-ForcedClangClCompilerEnv

    $clangCl = Find-ClangCl
    if ($clangCl) {
        $llvmBin = Split-Path -Parent $clangCl
        if ($env:Path -notlike ("*{0}*" -f $llvmBin)) {
            $env:Path = $llvmBin + ';' + $env:Path
        }
        Write-Host ('LLVM on PATH (bindgen discovery): {0}' -f $llvmBin)
    }

    $libclangDir = Find-LibClangDir $clangCl
    if (-not $libclangDir) {
        throw @'
LIBCLANG_PATH / libclang.dll not found (required for RustDesk bindgen on Windows).

Install LLVM (same as rustdesk/rustdesk Windows CI), then:
  setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"
Open a new shell and confirm:
  dir "$env:LIBCLANG_PATH\libclang.dll"

Installer: https://github.com/llvm/llvm-project/releases (LLVM-*-win64.exe)
Or VS Installer -> Individual components -> "C++ Clang Compiler for Windows".

Note: Tuskdesk does not force CC/CXX=clang-cl. MSVC cl.exe builds C/C++ crates;
webm-sys GCC flags are stripped via an overlay patch (see patches/webm-sys-build.rs).
'@
    }
    $env:LIBCLANG_PATH = $libclangDir
    Write-Host ('LIBCLANG_PATH: {0}' -f $env:LIBCLANG_PATH)

    # flutter_rust_bridge → ffigen looks for bin\libclang.dll under llvm-path / LLVM_PATH
    # (defaults include C:\Program Files\LLVM). Point LLVM_PATH at the LLVM root.
    $llvmRoot = $libclangDir
    if ((Split-Path -Leaf $libclangDir) -eq 'bin') {
        $llvmRoot = Split-Path -Parent $libclangDir
    }
    if (-not $env:LLVM_PATH) {
        $env:LLVM_PATH = $llvmRoot
    }
    if ($env:Path -notlike ("*{0}*" -f $libclangDir)) {
        $env:Path = $libclangDir + ';' + $env:Path
    }
    Write-Host ('LLVM_PATH: {0}' -f $env:LLVM_PATH)
    Write-Host 'C/C++ compiler: MSVC cl.exe (CC/CXX not forced to clang-cl)'
}

function Get-CargoHomePath {
    if (-not [string]::IsNullOrWhiteSpace($env:CARGO_HOME)) {
        return $env:CARGO_HOME.TrimEnd('\')
    }
    return (Join-Path $env:USERPROFILE '.cargo')
}

function Test-WebmSysBuildNeedsMsvcPatch([string]$BuildRsPath) {
    if (-not (Test-Path -LiteralPath $BuildRsPath)) { return $false }
    $text = [System.IO.File]::ReadAllText($BuildRsPath)
    # Unpatched upstream always uses unconditional c.flag("-fno-rtti").
    return $text.Contains('c.flag("-fno-rtti")')
}

function Ensure-WebmSysMsvcPatch([string]$RustDeskRoot, [hashtable]$Pin) {
    # rustdesk-org/rust-webm build.rs always passes -fno-rtti/-std=gnu++11/-fno-exceptions.
    # Patch the Cargo git checkout in place so MSVC cl.exe can build webm-sys while
    # build.py's `cargo build --locked` keeps working (no Cargo.toml [patch] / lock churn).
    # Global CC=clang-cl is intentionally NOT used (breaks dylib_virtual_display).
    $patchFile = Join-Path $OverlayRoot 'patches\webm-sys-build.rs'
    if (-not (Test-Path -LiteralPath $patchFile)) {
        throw ("Missing webm-sys MSVC patch: {0}" -f $patchFile)
    }

    $commit = $Pin['rust_webm_commit']
    if ([string]::IsNullOrWhiteSpace($commit)) { $commit = 'd2c4d3ac133c7b0e4c0f656da710b48391981e64' }

    Push-Location $RustDeskRoot
    try {
        Write-Host 'cargo fetch --locked (populate rust-webm git checkout for MSVC patch)...'
        cargo fetch --locked
        if ($LASTEXITCODE -ne 0) {
            throw ("cargo fetch --locked failed with code {0}" -f $LASTEXITCODE)
        }
    } finally {
        Pop-Location
    }

    $cargoHome = Get-CargoHomePath
    $checkouts = Join-Path $cargoHome 'git\checkouts'
    if (-not (Test-Path -LiteralPath $checkouts)) {
        throw ("Cargo git checkouts not found at {0}. Is Rust/cargo installed?" -f $checkouts)
    }

    $patched = 0
    $candidates = Get-ChildItem -LiteralPath $checkouts -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -like 'rust-webm-*' }

    foreach ($checkout in $candidates) {
        $buildRsFiles = Get-ChildItem -LiteralPath $checkout.FullName -Recurse -Filter 'build.rs' -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '[\\/]src[\\/]sys[\\/]build\.rs$' }
        foreach ($buildRs in $buildRsFiles) {
            if (-not (Test-WebmSysBuildNeedsMsvcPatch $buildRs.FullName)) {
                Write-Host ('webm-sys build.rs already patched: {0}' -f $buildRs.FullName)
                $patched++
                continue
            }
            # Prefer checkouts that look like the locked rev when .git HEAD is readable.
            $gitDir = Join-Path $buildRs.Directory.Parent.Parent.FullName '.git'
            Copy-Item -LiteralPath $patchFile -Destination $buildRs.FullName -Force
            Write-Host ('Patched webm-sys build.rs for MSVC cl: {0}' -f $buildRs.FullName)
            $patched++
            if (Test-Path -LiteralPath $gitDir) {
                try {
                    $head = (git -C (Split-Path -Parent $gitDir) rev-parse HEAD 2>$null).Trim()
                    if ($head -and ($head -eq $commit)) {
                        Write-Host ('  (matches pinned rust_webm_commit {0})' -f $commit)
                    }
                } catch { }
            }
        }
    }

    if ($patched -lt 1) {
        throw @"
webm-sys build.rs not found under $checkouts\rust-webm-*.

Expected Cargo to fetch git+https://github.com/rustdesk-org/rust-webm#$commit
from RustDesk Cargo.lock. Check network access to GitHub, then re-run.
"@
    }
    Write-Host ('webm-sys MSVC patch applied to {0} build.rs file(s); using MSVC cl.exe (not clang-cl).' -f $patched)
}

function Ensure-CargoBinOnPath {
    $cargoBin = Join-Path (Get-CargoHomePath) 'bin'
    if (Test-Path -LiteralPath $cargoBin) {
        if ($env:Path -notlike ("*{0}*" -f $cargoBin)) {
            $env:Path = $cargoBin + ';' + $env:Path
        }
    }
}

function Ensure-WindowsGitOnPath {
    # Prefer official Git for Windows over Hermes/portable git. Pub's local
    # `git clone` of cached packages needs git-upload-pack on PATH; some
    # alternate Git installs break that (exit 128 / "command not found").
    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd')
    }
    if ($env:SystemDrive -and (Test-Path -LiteralPath $env:SystemDrive)) {
        $candidates += @(
            'C:\Program Files\Git\cmd',
            'C:\Program Files (x86)\Git\cmd'
        )
    }
    $gitCmd = $null
    foreach ($dir in $candidates) {
        $gitExe = Join-Path $dir 'git.exe'
        if ((Test-Path -LiteralPath $dir) -and (Test-Path -LiteralPath $gitExe)) {
            $gitCmd = $dir
            break
        }
    }
    if (-not $gitCmd) {
        Write-Host 'Git for Windows not found under LocalAppData/Program Files; using PATH git as-is.'
        return
    }

    $root = Split-Path -Parent $gitCmd
    $prepend = @($gitCmd)
    foreach ($extra in @('bin', 'mingw64\bin', 'usr\bin')) {
        $p = Join-Path $root $extra
        if (Test-Path -LiteralPath $p) { $prepend += $p }
    }

    $parts = @($env:Path -split ';' | Where-Object { $_ -and ($_ -notmatch '(?i)[\\/]Git[\\/](cmd|bin|mingw64|usr)') -and ($_ -notmatch '(?i)hermes[\\/]git') })
    $env:Path = ($prepend + $parts) -join ';'
    $git = Get-Command git -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($git) {
        Write-Host ('Using Git: {0}' -f $git.Source)
    }
}

function Ensure-AsciiPubCache([string]$WorkRoot) {
    # Default Pub cache lives under %LOCALAPPDATA%\Pub\Cache. On profiles with
    # non-ASCII usernames, flutter pub get can fail cloning cached git deps
    # (mojibake path / git-upload-pack). Prefer an ASCII cache under the build root.
    $desired = $env:PUB_CACHE
    if ([string]::IsNullOrWhiteSpace($desired) -or -not (Test-SafeBuildPath $desired)) {
        if (-not [string]::IsNullOrWhiteSpace($WorkRoot) -and (Test-SafeBuildPath $WorkRoot)) {
            $desired = Join-Path $WorkRoot 'pub-cache'
        } else {
            $desired = 'C:\tuskdesk-build\pub-cache'
        }
    }
    if (-not (Test-SafeBuildPath $desired)) {
        throw ("PUB_CACHE must be an ASCII path without spaces (got '{0}'). Set `$env:PUB_CACHE=C:\tuskdesk-build\pub-cache" -f $desired)
    }
    New-Item -ItemType Directory -Force -Path $desired | Out-Null
    $env:PUB_CACHE = $desired
    Write-Host ('PUB_CACHE: {0}' -f $env:PUB_CACHE)
}

function Test-CommandVersionContains([string]$Command, [string]$Expected) {
    $cmd = Get-Command $Command -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { return $false }
    try {
        $out = & $Command --version 2>&1 | Out-String
    } catch {
        return $false
    }
    return ($out -match [regex]::Escape($Expected))
}

function Install-PinnedCargoTool([string]$Package, [string]$Version, [string]$Features = '') {
    # Match rustdesk 1.5.4 bridge.yml: cargo install ... --version X --locked [--features ...]
    $args = @('install', $Package, '--version', $Version, '--locked', '--force')
    if (-not [string]::IsNullOrWhiteSpace($Features)) {
        $args += @('--features', $Features)
    }
    Write-Host ('cargo install {0} --version {1} --locked{2}' -f $Package, $Version, $(if ($Features) { " --features $Features" } else { '' }))
    & cargo @args
    if ($LASTEXITCODE -ne 0) {
        throw ("cargo install {0}@{1} failed with code {2}" -f $Package, $Version, $LASTEXITCODE)
    }
}

function Ensure-FlutterRustBridgeGenerated([string]$RustDeskRoot, [hashtable]$Pin) {
    # Official RustDesk Windows CI restores bridge_generated*.rs from the generate-bridge job
    # (bridge.yml). Those files are gitignored — a plain clone + build.py fails with E0583
    # "file not found for module bridge_generated" and cascading IntoIntoDart errors.
    # Local builds must run flutter_rust_bridge_codegen at the pinned 1.80.1 (crate =1.80).
    $frbVer = $Pin['flutter_rust_bridge_codegen_version']
    if ([string]::IsNullOrWhiteSpace($frbVer)) { $frbVer = '1.80.1' }
    $expandVer = $Pin['cargo_expand_version']
    if ([string]::IsNullOrWhiteSpace($expandVer)) { $expandVer = '1.0.95' }

    $bridgeRs = Join-Path $RustDeskRoot 'src\bridge_generated.rs'
    $bridgeIo = Join-Path $RustDeskRoot 'src\bridge_generated.io.rs'
    $dartOut = Join-Path $RustDeskRoot 'flutter\lib\generated_bridge.dart'
    $ffiIn = Join-Path $RustDeskRoot 'src\flutter_ffi.rs'
    if (-not (Test-Path -LiteralPath $ffiIn)) {
        throw ("Missing flutter FFI input (needed for bridge codegen): {0}" -f $ffiIn)
    }

    Ensure-CargoBinOnPath

    $flutter = Get-Command flutter -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $flutter) {
        throw @'
flutter not found on PATH (required for flutter pub get + Windows Flutter build).

Install Flutter (RustDesk 1.5.4 CI uses ~3.24.5 for Windows x64) and ensure
`flutter` is on PATH, then re-run Build-Tuskdesk.ps1.
'@
    }
    Write-Host ('Using Flutter: {0}' -f $flutter.Source)

    # rustfmt is required by flutter_rust_bridge_codegen.
    # rustup writes "info:" to stderr; with $ErrorActionPreference=Stop that becomes terminating.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & rustup component add rustfmt 2>&1 | Out-Null
    } finally {
        $ErrorActionPreference = $prevEap
    }

    if (-not (Test-CommandVersionContains 'cargo-expand' $expandVer)) {
        Install-PinnedCargoTool -Package 'cargo-expand' -Version $expandVer
    } else {
        Write-Host ("cargo-expand {0} already present" -f $expandVer)
    }

    if (-not (Test-CommandVersionContains 'flutter_rust_bridge_codegen' $frbVer)) {
        # bridge.yml: --features "uuid" --locked --version 1.80.1
        Install-PinnedCargoTool -Package 'flutter_rust_bridge_codegen' -Version $frbVer -Features 'uuid'
    } else {
        Write-Host ("flutter_rust_bridge_codegen {0} already present" -f $frbVer)
    }

    $codegen = Get-Command flutter_rust_bridge_codegen -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $codegen) {
        throw 'flutter_rust_bridge_codegen not found on PATH after install (check %USERPROFILE%\.cargo\bin).'
    }

    $flutterDir = Join-Path $RustDeskRoot 'flutter'
    Push-Location $flutterDir
    try {
        Write-Host 'flutter pub get (bridge deps)...'
        flutter pub get
        if ($LASTEXITCODE -ne 0) {
            throw ("flutter pub get failed with code {0}" -f $LASTEXITCODE)
        }
    } finally {
        Pop-Location
    }

    # Same argv as rustdesk/.github/workflows/bridge.yml "Run flutter rust bridge".
    $cHeader = Join-Path $RustDeskRoot 'flutter\macos\Runner\bridge_generated.h'
    $cHeaderDir = Split-Path -Parent $cHeader
    if (-not (Test-Path -LiteralPath $cHeaderDir)) {
        New-Item -ItemType Directory -Force -Path $cHeaderDir | Out-Null
    }

    Write-Host ('Running flutter_rust_bridge_codegen {0} (official RustDesk 1.5.4 bridge.yml)...' -f $frbVer)
    Push-Location $RustDeskRoot
    try {
        & flutter_rust_bridge_codegen `
            --rust-input ./src/flutter_ffi.rs `
            --dart-output ./flutter/lib/generated_bridge.dart `
            --c-output ./flutter/macos/Runner/bridge_generated.h
        if ($LASTEXITCODE -ne 0) {
            throw ("flutter_rust_bridge_codegen failed with code {0}" -f $LASTEXITCODE)
        }
        $iosHeaderDir = Join-Path $RustDeskRoot 'flutter\ios\Runner'
        if ((Test-Path -LiteralPath $cHeader) -and (Test-Path -LiteralPath $iosHeaderDir)) {
            Copy-Item -LiteralPath $cHeader -Destination (Join-Path $iosHeaderDir 'bridge_generated.h') -Force
        }
    } finally {
        Pop-Location
    }

    foreach ($f in @($bridgeRs, $bridgeIo, $dartOut)) {
        if (-not (Test-Path -LiteralPath $f)) {
            throw ("Bridge codegen finished but missing expected file: {0}" -f $f)
        }
    }
    Write-Host ('Flutter Rust bridge ready: {0}' -f $bridgeRs)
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

# Real Git for Windows + ASCII PUB_CACHE before any git/flutter pub work.
Ensure-WindowsGitOnPath
Ensure-AsciiPubCache -WorkRoot $WorkRoot

# Portable CMake (>= 4.2) for Flutter Windows / VS 2026 when the VS "C++ CMake
# tools" component is missing (installer needs UAC). Prefer VS 18 generator.
$portableCmake = 'C:\tuskdesk-build\cmake\bin\cmake.exe'
if ($env:SystemDrive -and (Test-Path -LiteralPath $env:SystemDrive) -and (Test-Path -LiteralPath $portableCmake)) {
    $cmakeBin = Split-Path -Parent $portableCmake
    if ($env:Path -notlike ("*{0}*" -f $cmakeBin)) {
        $env:Path = $cmakeBin + ';' + $env:Path
    }
    if (-not $env:CMAKE) { $env:CMAKE = $portableCmake }
    if (-not $env:TUSKDESK_CMAKE_GENERATOR) {
        $env:TUSKDESK_CMAKE_GENERATOR = 'Visual Studio 18 2026'
    }
    Write-Host ('Portable CMake: {0} (generator={1})' -f $portableCmake, $env:TUSKDESK_CMAKE_GENERATOR)
}

function Format-GitNetworkFailure([string]$Operation, [int]$ExitCode, [string]$Detail = '') {
    $hint = @'
Git could not reach the upstream RustDesk repository (often a transient
schannel / SSL/TLS handshake failure on Windows).

Checks:
  git ls-remote https://github.com/rustdesk/rustdesk.git HEAD
  # or retry later / from a network that can reach github.com

If you only need the site EXE (AGPL zip can wait):
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 ... -SkipAgplArchive

Reuse an existing ASCII checkout instead of recloning:
  # default tree: %SystemDrive%\tuskdesk-build\rustdesk-<tag>\rustdesk
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\overlay\Build-Tuskdesk.ps1 -SkipClone
  # or set -WorkRoot / $env:TUSKDESK_BUILD_ROOT to that tree's parent
'@
    $detailLine = if ([string]::IsNullOrWhiteSpace($Detail)) { '' } else { "`nDetail: $Detail" }
    return ("git {0} failed (exit {1}).{2}`n`n{3}" -f $Operation, $ExitCode, $detailLine, $hint)
}

function Invoke-GitRetry {
    param(
        [Parameter(Mandatory = $true)][string]$Label,
        [Parameter(Mandatory = $true)][scriptblock]$Action,
        [int]$MaxAttempts = 3,
        [int]$DelaySeconds = 5
    )
    $attempt = 0
    $lastCode = -1
    $lastOut = ''
    while ($attempt -lt $MaxAttempts) {
        $attempt++
        $prevEap = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            # Capture exit code before formatting output — piping can clear LASTEXITCODE.
            $raw = & $Action 2>&1
            $lastCode = $LASTEXITCODE
            if ($null -eq $lastCode) { $lastCode = 0 }
            $lastOut = ($raw | Out-String)
        } catch {
            $lastOut = $_.Exception.Message
            $lastCode = 1
        } finally {
            $ErrorActionPreference = $prevEap
        }
        if ($lastCode -eq 0) {
            if ($lastOut.Trim()) { Write-Host $lastOut.Trim() }
            return
        }
        $preview = ($lastOut -replace '\s+', ' ').Trim()
        if ($preview.Length -gt 240) { $preview = $preview.Substring(0, 240) + '...' }
        if ($attempt -ge $MaxAttempts) {
            throw (Format-GitNetworkFailure $Label $lastCode $preview)
        }
        Write-Warning ("git {0} failed (exit {1}), attempt {2}/{3}: {4}" -f $Label, $lastCode, $attempt, $MaxAttempts, $preview)
        Write-Warning ("Retrying in {0}s..." -f $DelaySeconds)
        Start-Sleep -Seconds $DelaySeconds
    }
}

if (-not $SkipClone) {
    $gitDir = Join-Path $repo '.git'
    if (Test-Path -LiteralPath $gitDir) {
        Write-Host ("Updating existing checkout: {0}" -f $repo)
        Invoke-GitRetry -Label 'fetch --tags' -Action { git -C $repo fetch --tags origin }
        Invoke-GitRetry -Label 'checkout tag' -Action { git -C $repo checkout --force $pin.upstream_tag }
        Invoke-GitRetry -Label 'submodule update' -Action { git -C $repo submodule update --init --recursive }
        Invoke-GitRetry -Label 'reset --hard pin' -Action { git -C $repo reset --hard $pin.upstream_commit }
        Invoke-GitRetry -Label 'submodule update (post-reset)' -Action { git -C $repo submodule update --init --recursive }
    } else {
        if (Test-Path -LiteralPath $repo) {
            Write-Warning ("Removing incomplete checkout (no .git): {0}" -f $repo)
            Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
        }
        Write-Host ("Cloning {0} @ {1} -> {2}" -f $pin.upstream_repo, $pin.upstream_tag, $repo)
        Invoke-GitRetry -Label 'clone' -Action {
            if (Test-Path -LiteralPath $repo) {
                Remove-Item -LiteralPath $repo -Recurse -Force -ErrorAction SilentlyContinue
            }
            git clone --depth 1 --branch $pin.upstream_tag $pin.upstream_repo $repo
        }
        if (-not (Test-Path -LiteralPath $gitDir)) {
            throw (Format-GitNetworkFailure 'clone' 128 ("checkout missing after clone: {0}" -f $repo))
        }
        Invoke-GitRetry -Label 'fetch pin commit' -Action { git -C $repo fetch --depth 1 origin $pin.upstream_commit }
        Invoke-GitRetry -Label 'checkout pin' -Action { git -C $repo checkout --force $pin.upstream_commit }
        Invoke-GitRetry -Label 'submodule update' -Action { git -C $repo submodule update --init --recursive }
    }
    $head = (git -C $repo rev-parse HEAD).Trim()
    if ($head -ne $pin.upstream_commit) {
        throw "Pinned commit mismatch: HEAD=$head expected=$($pin.upstream_commit)"
    }
} else {
    if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) {
        throw ("-SkipClone set but no git checkout at {0}. Clone once, or omit -SkipClone." -f $repo)
    }
    Write-Host ("SkipClone: reusing existing tree {0}" -f $repo)
}

$psExe = 'powershell.exe'
if (-not (Get-Command $psExe -ErrorAction SilentlyContinue)) {
    $pwshCmd = Get-Command pwsh -ErrorAction SilentlyContinue
    if (-not $pwshCmd) { throw 'Neither powershell.exe nor pwsh is available to apply the overlay.' }
    $psExe = [string]$pwshCmd.Source
}
& $psExe -NoProfile -ExecutionPolicy Bypass -File $Apply -RustDeskRoot $repo
if ($LASTEXITCODE -ne 0) { throw "Apply-Overlay failed: $LASTEXITCODE" }

# Upstream build.py copies target/release/deps/dylib_virtual_display.dll, but cargo
# emits the DLL at target/release/dylib_virtual_display.dll (no deps\).
# Also point portable packer at Tuskdesk.exe after Flutter BINARY_NAME rename.
$buildPy = Join-Path $repo 'build.py'
if (Test-Path -LiteralPath $buildPy) {
    $bpText = [System.IO.File]::ReadAllText($buildPy)
    $bpFixed = $bpText.Replace(
        "target/release/deps/dylib_virtual_display.dll",
        "target/release/dylib_virtual_display.dll")
    $bpFixed = $bpFixed.Replace(
        "flutter_build_dir_2}/rustdesk.exe",
        "flutter_build_dir_2}/Tuskdesk.exe")
    if ($bpFixed -ne $bpText) {
        [System.IO.File]::WriteAllText($buildPy, $bpFixed)
        Write-Host 'Patched build.py dylib path + portable -e Tuskdesk.exe.'
    }
}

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
Assert-RustCargoReady
Assert-PythonReady
Assert-VcpkgRootReady
# LLVM libclang for bindgen only — do not force CC/CXX=clang-cl.
Assert-LibClangReady
# Patch webm-sys so MSVC cl.exe accepts the build (no global clang-cl).
Ensure-WebmSysMsvcPatch -RustDeskRoot $repo -Pin $pin
# bridge_generated.rs is gitignored; CI uploads it as an artifact. Generate locally first.
Ensure-FlutterRustBridgeGenerated -RustDeskRoot $repo -Pin $pin

Push-Location $repo
try {
    # Official Windows flutter build entry used by RustDesk CI / docs.
    $code = Invoke-RepoPython build.py --flutter --portable
    if ($code -ne 0) {
        throw ('rustdesk build.py failed with code {0}' -f $code)
    }
} finally {
    Pop-Location
}

$vendor = Join-Path $ClientRoot 'vendor'
New-Item -ItemType Directory -Force -Path $vendor | Out-Null
$outName = 'tuskdesk-{0}-x86_64.exe' -f $pin.product_version
$out = Join-Path $vendor $outName

$candidates = @(
    (Join-Path $repo ('rustdesk-{0}-install.exe' -f $pin.upstream_version)),
    (Join-Path $repo ('rustdesk-{0}-x86_64.exe' -f $pin.upstream_version)),
    (Join-Path $repo 'flutter\build\windows\x64\runner\Release\Tuskdesk.exe'),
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
