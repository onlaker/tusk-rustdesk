# Builds the TUSK support installer window and copies the exe to client\dist.
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'
$UiRoot = Split-Path -Parent $PSScriptRoot
Set-Location -LiteralPath $UiRoot
$env:CARGO_TARGET_DIR = Join-Path $UiRoot 'src-tauri\target'

function Find-MsvcLink {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return $null }
    $install = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $install) { return $null }
    $link = Get-ChildItem -Path (Join-Path $install 'VC\Tools\MSVC') -Filter link.exe -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\Hostx64\\x64\\link.exe$' } |
        Select-Object -First 1
    if ($link) { return $link.FullName }
    return $null
}

function Find-LldLink {
    $candidates = @(
        (Join-Path $env:LOCALAPPDATA 'tusk-build\llvm\bin\lld-link.exe')
    )
    $toolchain = Join-Path $env:USERPROFILE '.rustup\toolchains'
    if (Test-Path -LiteralPath $toolchain) {
        $candidates += @(Get-ChildItem -Path $toolchain -Filter lld-link.exe -Recurse -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\gcc-ld\\lld-link.exe$' } |
            Select-Object -ExpandProperty FullName)
    }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate)) { return $candidate }
    }
    return $null
}

function Get-ShortPath([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $Path }
    $fso = New-Object -ComObject Scripting.FileSystemObject
    if ((Get-Item -LiteralPath $Path).PSIsContainer) {
        return $fso.GetFolder($Path).ShortPath
    }
    return $fso.GetFile($Path).ShortPath
}

function Use-UserSpaceLinker {
    $root = Join-Path $env:LOCALAPPDATA 'tusk-build'
    $lld = Find-LldLink
    $crt = Join-Path $root 'xwin\crt\lib\x86_64'
    $um = Join-Path $root 'xwin\sdk\lib\um\x86_64'
    $ucrt = Join-Path $root 'xwin\sdk\lib\ucrt\x86_64'
    if (-not $lld) { return $false }
    if (-not (Test-Path -LiteralPath $crt) -or -not (Test-Path -LiteralPath $um) -or -not (Test-Path -LiteralPath $ucrt)) {
        return $false
    }
    $rc = Get-ChildItem -Path (Join-Path $root 'sdk-buildtools\bin') -Filter rc.exe -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -match '\\x64\\rc\.exe$' } |
        Select-Object -First 1
    if ($rc) {
        $rcShort = Get-ShortPath $rc.FullName
        $env:Path = "$(Split-Path -Parent $rcShort);$env:Path"
        $env:RC = $rcShort
    }
    $include = @(
        (Join-Path $root 'xwin\sdk\include\um'),
        (Join-Path $root 'xwin\sdk\include\shared'),
        (Join-Path $root 'xwin\sdk\include\ucrt'),
        (Join-Path $root 'xwin\crt\include')
    ) | Where-Object { Test-Path -LiteralPath $_ } | ForEach-Object { Get-ShortPath $_ }
    if ($include) {
        $env:INCLUDE = ($include -join ';')
    }
    $env:CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER = Get-ShortPath $lld
    $crtShort = Get-ShortPath $crt
    $umShort = Get-ShortPath $um
    $ucrtShort = Get-ShortPath $ucrt
    $env:RUSTFLAGS = "-Lnative=$crtShort -Lnative=$umShort -Lnative=$ucrtShort"
    return $true
}

if (-not (Get-Command npm -ErrorAction SilentlyContinue)) {
    throw 'Node.js 20 or newer is required.'
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    $cargo = Join-Path $env:USERPROFILE '.cargo\bin\cargo.exe'
    if (Test-Path -LiteralPath $cargo) {
        $env:Path = "$(Split-Path -Parent $cargo);$env:Path"
    }
}
if (-not (Get-Command cargo -ErrorAction SilentlyContinue)) {
    throw 'Rust stable is required (rustup). Node is not enough to build the window.'
}

$msvc = Find-MsvcLink
if ($msvc) {
    $env:Path = "$(Split-Path -Parent $msvc);$env:Path"
} elseif (-not (Use-UserSpaceLinker)) {
    throw 'The MSVC linker is missing, and no user-space lld/xwin toolchain was found. Install Visual Studio Build Tools with the C++ workload, or place lld-link and the Windows SDK libs under %LOCALAPPDATA%\tusk-build.'
}

npm install
if ($LASTEXITCODE -ne 0) { throw "npm install failed with exit code $LASTEXITCODE" }

npx tauri build --no-bundle
if ($LASTEXITCODE -ne 0) { throw "tauri build failed with exit code $LASTEXITCODE" }

$built = Join-Path $UiRoot 'src-tauri\target\release\tusk-support-setup.exe'
if (-not (Test-Path -LiteralPath $built)) {
    throw "Build did not produce $built"
}

$clientRoot = Split-Path -Parent $UiRoot
$dist = Join-Path $clientRoot 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$out = Join-Path $dist 'Tusk-Support-Setup.exe'
if ((Split-Path -Leaf $out) -ne 'Tusk-Support-Setup.exe') {
    throw 'Refusing to write a file other than Tusk-Support-Setup.exe'
}
Copy-Item -LiteralPath $built -Destination $out -Force
Get-Item -LiteralPath $out | Select-Object FullName, Length | Format-List | Out-String | Write-Output
