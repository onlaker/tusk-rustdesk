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
$BrandRoot = Join-Path $OverlayRoot 'brand'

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

function Get-Newline([string]$Text) {
    if ($Text.Contains("`r`n")) { return "`r`n" }
    return "`n"
}

function Convert-Newlines([string]$Text, [string]$Newline) {
    return $Text.Replace("`r`n", "`n").Replace("`n", $Newline)
}

function Replace-Once([string]$Path, [string]$Old, [string]$New, [string]$Label) {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $text = [System.IO.File]::ReadAllText($Path, $utf8)
    $nl = Get-Newline $text
    $oldN = Convert-Newlines $Old $nl
    $newN = Convert-Newlines $New $nl
    if ($text.Contains($newN) -and -not $text.Contains($oldN)) {
        Write-Host ("skip already applied: {0}" -f $Label)
        return
    }
    $idx = $text.IndexOf($oldN)
    if ($idx -lt 0) { throw "Overlay replace failed ($Label): pattern not found in $Path" }
    $next = $text.IndexOf($oldN, $idx + $oldN.Length)
    if ($next -ge 0) { throw "Overlay replace failed ($Label): pattern not unique in $Path" }
    $text = $text.Remove($idx, $oldN.Length).Insert($idx, $newN)
    [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

function Ensure-InsertAfter([string]$Path, [string]$Marker, [string]$Insert, [string]$Already, [string]$Label) {
    $utf8 = New-Object System.Text.UTF8Encoding $false
    $text = [System.IO.File]::ReadAllText($Path, $utf8)
    if ($text.Contains($Already)) {
        Write-Host ("skip already present: {0}" -f $Label)
        return
    }
    $nl = Get-Newline $text
    $markerN = Convert-Newlines $Marker $nl
    $insertN = Convert-Newlines $Insert $nl
    $idx = $text.IndexOf($markerN)
    if ($idx -lt 0) { throw "Overlay insert failed ($Label): marker not found in $Path" }
    $text = $text.Insert($idx + $markerN.Length, $insertN)
    [System.IO.File]::WriteAllText($Path, $text, $utf8)
}

function Copy-BrandFile([string]$Name, [string]$Dest) {
    $src = Join-Path $BrandRoot $Name
    if (-not (Test-Path -LiteralPath $src)) { throw "Missing brand asset: $src" }
    $destDir = Split-Path -Parent $Dest
    if (-not (Test-Path -LiteralPath $destDir)) {
        New-Item -ItemType Directory -Force -Path $destDir | Out-Null
    }
    Copy-Item -LiteralPath $src -Destination $Dest -Force
}

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Missing $PinFile" }
if (-not (Test-Path -LiteralPath $BrandRoot)) { throw "Missing brand assets: $BrandRoot" }
$pin = Get-PinMap $PinFile
$root = (Resolve-Path -LiteralPath $RustDeskRoot).Path
$cargo = Join-Path $root 'Cargo.toml'
$configRs = Join-Path $root 'libs\hbb_common\src\config.rs'
$libRs = Join-Path $root 'src\lib.rs'
$commonRs = Join-Path $root 'src\common.rs'
$windowsRs = Join-Path $root 'src\platform\windows.rs'
$aboutDart = Join-Path $root 'flutter\lib\desktop\pages\desktop_setting_page.dart'
$themeDart = Join-Path $root 'flutter\lib\common.dart'
$buildRs = Join-Path $root 'build.rs'
$lockSrc = Join-Path $OverlayRoot 'src\tuskdesk_lock.rs'
$utf8 = New-Object System.Text.UTF8Encoding $false

foreach ($p in @($cargo, $configRs, $libRs, $commonRs, $windowsRs, $aboutDart, $themeDart, $buildRs, $lockSrc)) {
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

# Flutter Windows on-disk EXE must match APP_NAME (install shortcuts/registry use Tuskdesk.exe).
$flutterWinCmake = Join-Path $root 'flutter\windows\CMakeLists.txt'
if (-not (Test-Path -LiteralPath $flutterWinCmake)) { throw "Expected file missing: $flutterWinCmake" }
Replace-Once $flutterWinCmake 'set(BINARY_NAME "rustdesk")' 'set(BINARY_NAME "Tuskdesk")' 'Flutter BINARY_NAME'

# Flutter runner FileVersionInfo (install.ps1 product detect) comes from Runner.rc, not Cargo winres.
$flutterRunnerRc = Join-Path $root 'flutter\windows\runner\Runner.rc'
if (-not (Test-Path -LiteralPath $flutterRunnerRc)) { throw "Expected file missing: $flutterRunnerRc" }
Replace-Once $flutterRunnerRc `
    'VALUE "FileDescription", "RustDesk Remote Desktop" "\0"' `
    'VALUE "FileDescription", "Tuskdesk Remote Desktop" "\0"' `
    'Flutter Runner.rc FileDescription'
Replace-Once $flutterRunnerRc `
    'VALUE "InternalName", "rustdesk" "\0"' `
    'VALUE "InternalName", "Tuskdesk" "\0"' `
    'Flutter Runner.rc InternalName'
Replace-Once $flutterRunnerRc `
    'VALUE "OriginalFilename", "rustdesk.exe" "\0"' `
    'VALUE "OriginalFilename", "Tuskdesk.exe" "\0"' `
    'Flutter Runner.rc OriginalFilename'
Replace-Once $flutterRunnerRc `
    'VALUE "ProductName", "RustDesk" "\0"' `
    'VALUE "ProductName", "Tuskdesk" "\0"' `
    'Flutter Runner.rc ProductName'
# Pin product FileVersion/ProductVersion strings to 0.2.0 (FLUTTER_VERSION stays upstream for protocol).
$rcText = [System.IO.File]::ReadAllText($flutterRunnerRc, $utf8)
if ($rcText -notmatch 'VALUE "FileVersion", "0\.2\.0"') {
    $rcOldFv = 'VALUE "FileVersion", VERSION_AS_STRING "\0"'
    $rcNewFv = 'VALUE "FileVersion", "0.2.0" "\0"'
    if (-not $rcText.Contains($rcOldFv)) { throw 'Flutter Runner.rc FileVersion VERSION_AS_STRING not found' }
    $rcText = $rcText.Replace($rcOldFv, $rcNewFv)
}
if ($rcText -notmatch 'VALUE "ProductVersion", "0\.2\.0"') {
    $rcOldPv = 'VALUE "ProductVersion", VERSION_AS_STRING "\0"'
    $rcNewPv = 'VALUE "ProductVersion", "0.2.0" "\0"'
    if (-not $rcText.Contains($rcOldPv)) { throw 'Flutter Runner.rc ProductVersion VERSION_AS_STRING not found' }
    $rcText = $rcText.Replace($rcOldPv, $rcNewPv)
}
[System.IO.File]::WriteAllText($flutterRunnerRc, $rcText, $utf8)
Write-Host 'Flutter Runner.rc product identity set to Tuskdesk 0.2.0'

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

# Marker is EOL-agnostic via Ensure-InsertAfter (Windows git often checks out CRLF).
$libInsert = @"

#[allow(dead_code)]
mod tuskdesk_lock;
pub use tuskdesk_lock::{about_line, TUSKDESK_PRODUCT_VERSION};
"@
Ensure-InsertAfter $libRs "mod version;`npub use version::*;" $libInsert 'mod tuskdesk_lock' 'lib.rs mod'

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
# Debug-only early return also needs the lock (EOL-agnostic).
$commonText = [System.IO.File]::ReadAllText($commonRs, $utf8)
$nlCommon = Get-Newline $commonText
$dbgOld = Convert-Newlines "read_custom_client(data.trim());`n        return;" $nlCommon
$dbgNew = Convert-Newlines "read_custom_client(data.trim());`n        crate::tuskdesk_lock::load_tuskdesk_lock();`n        return;" $nlCommon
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

# install_me must rename the Flutter runner (rustdesk.exe / Tuskdesk.exe mismatch) after XCOPY,
# same as update_me. Without this, Program Files\Tuskdesk has rustdesk.exe but shortcuts
# and UninstallString point at Tuskdesk.exe.
$winText = [System.IO.File]::ReadAllText($windowsRs, $utf8)
if ($winText -notmatch '\{copy_exe\}\r?\n\{rename_exe\}\r?\nreg add \{subkey\} /f\r?\nreg add \{subkey\} /f /v DisplayIcon') {
    $winOld = @'
{copy_exe}
reg add {subkey} /f
reg add {subkey} /f /v DisplayIcon /t REG_SZ /d \"{display_icon}\"
'@
    $winNew = @'
{copy_exe}
{rename_exe}
reg add {subkey} /f
reg add {subkey} /f /v DisplayIcon /t REG_SZ /d \"{display_icon}\"
'@
    Replace-Once $windowsRs $winOld $winNew 'install_me rename_exe after copy'
    $winOld2 = @'
        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,
        import_config = get_import_config(&exe),
    );
    run_cmds(
        InstallCommands {
            script: cmds,
            files: vec![mk_shortcut_file, uninstall_shortcut_file, tray_shortcut_file],
        },
        debug,
        "install",
    )?;
'@
    $winNew2 = @'
        copy_exe = copy_exe_cmd(&src_exe, &exe, &path)?,
        rename_exe = rename_exe_cmd(&src_exe, &path)?,
        import_config = get_import_config(&exe),
    );
    run_cmds(
        InstallCommands {
            script: cmds,
            files: vec![mk_shortcut_file, uninstall_shortcut_file, tray_shortcut_file],
        },
        debug,
        "install",
    )?;
'@
    Replace-Once $windowsRs $winOld2 $winNew2 'install_me rename_exe_cmd arg'
} else {
    Write-Host 'skip already applied: install_me rename_exe'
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

# --- Visual polish: icons (app / tray / Flutter Windows runner) ---
$res = Join-Path $root 'res'
Copy-BrandFile 'icon.ico' (Join-Path $res 'icon.ico')
Copy-BrandFile 'icon.png' (Join-Path $res 'icon.png')
Copy-BrandFile 'tray-icon.ico' (Join-Path $res 'tray-icon.ico')
Copy-BrandFile '32x32.png' (Join-Path $res '32x32.png')
Copy-BrandFile '64x64.png' (Join-Path $res '64x64.png')
Copy-BrandFile '128x128.png' (Join-Path $res '128x128.png')
Copy-BrandFile '128x128@2x.png' (Join-Path $res '128x128@2x.png')
Copy-BrandFile 'icon.svg' (Join-Path $root 'flutter\assets\icon.svg')
# In-app chrome (loadIcon prefers PNG, falls back to SVG).
Copy-BrandFile 'icon.png' (Join-Path $root 'flutter\assets\icon.png')
# Win32 LoadCustomIcon() prefers data\flutter_assets\assets\icon.ico when present.
Copy-BrandFile 'icon.ico' (Join-Path $root 'flutter\assets\icon.ico')
# Flutter Windows taskbar/window icon (Runner.rc IDI_APP_ICON).
Copy-BrandFile 'icon.ico' (Join-Path $root 'flutter\windows\runner\resources\app_icon.ico')
Write-Host 'brand icons copied into res/, flutter/assets/ (png/svg/ico), and flutter/windows/runner/resources/app_icon.ico'

# --- Visual polish: Flutter theme navy ---
Replace-Once $themeDart `
    'static const Color accent = Color(0xFF0071FF);' `
    'static const Color accent = Color(0xFF033988);' `
    'MyTheme.accent'
Replace-Once $themeDart `
    'static const Color accent50 = Color(0x770071FF);' `
    'static const Color accent50 = Color(0x77033988);' `
    'MyTheme.accent50'
Replace-Once $themeDart `
    'static const Color accent80 = Color(0xAA0071FF);' `
    'static const Color accent80 = Color(0xAA033988);' `
    'MyTheme.accent80'
Replace-Once $themeDart `
    'static const Color idColor = Color(0xFF00B6F0);' `
    'static const Color idColor = Color(0xFF1A6BB5);' `
    'MyTheme.idColor'
Replace-Once $themeDart `
    'static const Color button = Color(0xFF2C8CFF);' `
    'static const Color button = Color(0xFF033988);' `
    'MyTheme.button'
Replace-Once $themeDart `
    '  return Color(0xFF2C8CFF);' `
    '  return Color(0xFF033988);' `
    'msgbox default color'

# --- About: dual-version + AGPL + navy banner ---
$about = [System.IO.File]::ReadAllText($aboutDart, $utf8)
$about = $about.Replace(
    "title: translate('About RustDesk')",
    "title: 'О Tuskdesk'")
$lit = @'
              SelectionArea(
                  child: Text('${translate('Version')}: $version')
                      .marginSymmetric(vertical: 4.0)),
'@
$aboutNew = @'
              SelectionArea(
                  child: Text('Tuskdesk 0.2.0 - на базе RustDesk 1.5.4')
                      .marginSymmetric(vertical: 4.0)),
              SelectionArea(
                  child: Text('На базе RustDesk (AGPL-3.0). Архив исходников поставляется рядом с установщиком.')
                      .marginSymmetric(vertical: 4.0)),
              SelectionArea(
                  child: Text('Если архив недоступен - свяжитесь с ТАСК.')
                      .marginSymmetric(vertical: 4.0)),
'@
if ($about.Contains($lit)) {
    $about = $about.Replace($lit, $aboutNew)
} elseif ($about.Contains($lit.Replace("`n", "`r`n"))) {
    $about = $about.Replace($lit.Replace("`n", "`r`n"), $aboutNew.Replace("`n", "`r`n"))
} elseif ($about.Contains('Tuskdesk 0.2.0 - на базе RustDesk 1.5.4') -or
           $about.Contains('Tuskdesk 0.2.0 · на базе RustDesk 1.5.4')) {
    Write-Host 'About dual-version already present'
} else {
    throw 'About Version block not found for dual-version patch'
}
# Prefer Russian AGPL lines if an older English overlay was applied.
$about = $about.Replace(
    'Based on RustDesk (AGPL-3.0). Source archive ships next to this installer.',
    'На базе RustDesk (AGPL-3.0). Архив исходников поставляется рядом с установщиком.')
# Banner: RustDesk blue -> Tuskdesk navy.
$about = $about.Replace('Color(0xFF2c8cff)', 'Color(0xFF033988)')
$about = $about.Replace('Color(0xFF2C8CFF)', 'Color(0xFF033988)')
[System.IO.File]::WriteAllText($aboutDart, $about, $utf8)

Write-Host ("Tuskdesk overlay applied to {0} (upstream {1}, product {2})" -f $root, $pin.upstream_tag, $pin.product_version)
