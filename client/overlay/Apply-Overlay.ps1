# Apply the Tuskdesk overlay onto a checkout of the pinned RustDesk tag.
#Requires -Version 5.1
param(
    [Parameter(Mandatory = $true)]
    [string]$RustDeskRoot,
    [switch]$SkipFetchCheck
)

$ErrorActionPreference = 'Stop'
$OverlayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$PinFile = Join-Path $OverlayRoot 'upstream.pin'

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

function Replace-Once([string]$Path, [string]$Old, [string]$New, [string]$Label) {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $text = [System.IO.File]::ReadAllText($Path, $utf8)
    if ($text.Contains($New) -and -not $text.Contains($Old)) {
        Write-Host ("skip already applied: {0}" -f $Label)
        return
    }
    $idx = $text.IndexOf($Old)
    if ($idx -lt 0) { throw "Overlay replace failed ($Label): pattern not found in $Path" }
    $next = $text.IndexOf($Old, $idx + $Old.Length)
    if ($next -ge 0) { throw "Overlay replace failed ($Label): pattern not unique in $Path" }
    $text = $text.Remove($idx, $Old.Length).Insert($idx, $New)
    [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

function Ensure-InsertAfter([string]$Path, [string]$Marker, [string]$Insert, [string]$Already, [string]$Label) {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $text = [System.IO.File]::ReadAllText($Path, $utf8)
    if ($text.Contains($Already)) {
        Write-Host ("skip already present: {0}" -f $Label)
        return
    }
    $idx = $text.IndexOf($Marker)
    if ($idx -lt 0) { throw "Overlay insert failed ($Label): marker not found in $Path" }
    $text = $text.Insert($idx + $Marker.Length, $Insert)
    [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
$pin = Get-PinMap $PinFile
$root = (Resolve-Path -LiteralPath $RustDeskRoot).Path
$cargo = Join-Path $root 'Cargo.toml'
$configRs = Join-Path $root 'libs\hbb_common\src\config.rs'
$libRs = Join-Path $root 'src\lib.rs'
$commonRs = Join-Path $root 'src\common.rs'
$windowsRs = Join-Path $root 'src\platform\windows.rs'
$aboutDart = Join-Path $root 'flutter\lib\desktop\pages\desktop_setting_page.dart'
$buildRs = Join-Path $root 'build.rs'
$lockSrc = Join-Path $OverlayRoot 'src\tuskdesk_lock.rs'
$utf8 = New-Object System.Text.UTF8Encoding $false

foreach ($p in @($cargo, $configRs, $libRs, $commonRs, $windowsRs, $aboutDart, $buildRs, $lockSrc)) {
    if (-not (Test-Path -LiteralPath $p)) { throw "Expected file missing: $p" }
}

if (-not $SkipFetchCheck) {
    $cargoText = [System.IO.File]::ReadAllText($cargo)
    $need = 'version = "' + $pin.upstream_version + '"'
    if (-not $cargoText.Contains($need)) {
        throw "Cargo.toml does not declare upstream version $($pin.upstream_version)"
    }
}

Replace-Once $cargo 'ProductName = "RustDesk"' 'ProductName = "Tuskdesk"' 'winres ProductName'
Replace-Once $cargo 'FileDescription = "RustDesk Remote Desktop"' 'FileDescription = "Tuskdesk Remote Desktop"' 'winres FileDescription'
Replace-Once $cargo 'name = "RustDesk"' 'name = "Tuskdesk"' 'bundle name'

Replace-Once $configRs `
    'pub static ref APP_NAME: RwLock<String> = RwLock::new("RustDesk".to_owned());' `
    'pub static ref APP_NAME: RwLock<String> = RwLock::new("Tuskdesk".to_owned());' `
    'APP_NAME'
Replace-Once $configRs `
    'pub const RENDEZVOUS_SERVERS: &[&str] = &["rs-ny.rustdesk.com"];' `
    'pub const RENDEZVOUS_SERVERS: &[&str] = &[];' `
    'RENDEZVOUS_SERVERS empty'

$lockDst = Join-Path $root 'src\tuskdesk_lock.rs'
Copy-Item -LiteralPath $lockSrc -Destination $lockDst -Force

$libInsert = @"

#[allow(dead_code)]
mod tuskdesk_lock;
pub use tuskdesk_lock::{about_line, TUSKDESK_PRODUCT_VERSION};
"@
Ensure-InsertAfter $libRs "mod version;`npub use version::*;" $libInsert 'mod tuskdesk_lock' 'lib.rs mod (lf)'
if (-not ([System.IO.File]::ReadAllText($libRs).Contains('mod tuskdesk_lock'))) {
    Ensure-InsertAfter $libRs "mod version;`r`npub use version::*;" $libInsert.Replace("`n", "`r`n") 'mod tuskdesk_lock' 'lib.rs mod (crlf)'
}

# End of load_custom_client(): always apply Tuskdesk lock (both call sites).
$commonOld = @'
        read_custom_client(&data.trim());
    }
}

fn read_custom_client_advanced_settings
'@
$commonNew = @'
        read_custom_client(&data.trim());
    }
    crate::tuskdesk_lock::load_tuskdesk_lock();
}

fn read_custom_client_advanced_settings
'@
Replace-Once $commonRs $commonOld $commonNew 'load_tuskdesk_lock at end of load_custom_client'
# Debug-only early return also needs the lock.
$commonText = [System.IO.File]::ReadAllText($commonRs, $utf8)
$dbgOld = "read_custom_client(data.trim());`n        return;"
$dbgNew = "read_custom_client(data.trim());`n        crate::tuskdesk_lock::load_tuskdesk_lock();`n        return;"
if ($commonText.Contains($dbgOld) -and -not $commonText.Contains($dbgNew)) {
    $commonText = $commonText.Replace($dbgOld, $dbgNew)
    [System.IO.File]::WriteAllText($commonRs, $commonText, $utf8)
}

# Registry DisplayVersion / Version use product version 0.2.0; protocol crate::VERSION stays 1.5.4.
$winText = [System.IO.File]::ReadAllText($windowsRs, $utf8)
if ($winText -notmatch 'TUSKDESK_PRODUCT_VERSION') {
    $winText2 = $winText.Replace(
        'crate::VERSION.replace("-", ".")',
        'crate::TUSKDESK_PRODUCT_VERSION.replace("-", ".")')
    if ($winText2 -eq $winText) { throw 'DisplayVersion VERSION.replace sites not found in windows.rs' }
    [System.IO.File]::WriteAllText($windowsRs, $winText2, $utf8)
}

$buildText = [System.IO.File]::ReadAllText($buildRs, $utf8)
if ($buildText -notmatch 'Tuskdesk product version') {
    $needle = 'res.set_icon("res/icon.ico")'
    if (-not $buildText.Contains($needle)) { throw 'build.rs icon setter not found' }
    $inject = @'
res.set_icon("res/icon.ico")
            // Tuskdesk product version (protocol crate::VERSION stays upstream).
            .set("ProductName", "Tuskdesk")
            .set("ProductVersion", "0.2.0")
            .set("FileVersion", "0.2.0.0")
'@
    $buildText = $buildText.Replace($needle, $inject)
    [System.IO.File]::WriteAllText($buildRs, $buildText, $utf8)
}

$about = [System.IO.File]::ReadAllText($aboutDart, $utf8)
$about = $about.Replace(
    "title: translate('About RustDesk')",
    "title: 'About Tuskdesk'")
$lit = @'
              SelectionArea(
                  child: Text('${translate('Version')}: $version')
                      .marginSymmetric(vertical: 4.0)),
'@
$aboutNew = @'
              SelectionArea(
                  child: Text('Tuskdesk 0.2.0 · на базе RustDesk 1.5.4')
                      .marginSymmetric(vertical: 4.0)),
              SelectionArea(
                  child: Text('Based on RustDesk (AGPL-3.0). Source archive ships next to this installer.')
                      .marginSymmetric(vertical: 4.0)),
              SelectionArea(
                  child: Text('Если архив недоступен — свяжитесь с ТАСК.')
                      .marginSymmetric(vertical: 4.0)),
'@
if ($about.Contains('на базе RustDesk')) {
    Write-Host 'About dual-version already present'
} elseif ($about.Contains($lit)) {
    $about = $about.Replace($lit, $aboutNew)
} else {
    $litCrlf = $lit.Replace("`n", "`r`n")
    $aboutNewCrlf = $aboutNew.Replace("`n", "`r`n")
    if ($about.Contains($litCrlf)) {
        $about = $about.Replace($litCrlf, $aboutNewCrlf)
    } else {
        throw 'About Version block not found for dual-version patch'
    }
}
[System.IO.File]::WriteAllText($aboutDart, $about, $utf8)

Write-Host ("Tuskdesk overlay applied to {0} (upstream {1}, product {2})" -f $root, $pin.upstream_tag, $pin.product_version)
