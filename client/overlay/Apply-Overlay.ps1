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
# Pin product FileVersion/ProductVersion strings to 0.3.1 (FLUTTER_VERSION stays upstream for protocol).
$rcText = [System.IO.File]::ReadAllText($flutterRunnerRc, $utf8)
$rcText = $rcText.Replace('VALUE "FileVersion", "0.3.0" "\0"', 'VALUE "FileVersion", "0.3.1" "\0"')
$rcText = $rcText.Replace('VALUE "ProductVersion", "0.3.0" "\0"', 'VALUE "ProductVersion", "0.3.1" "\0"')
if ($rcText -notmatch 'VALUE "FileVersion", "0\.3\.1"') {
    $rcOldFv = 'VALUE "FileVersion", VERSION_AS_STRING "\0"'
    $rcNewFv = 'VALUE "FileVersion", "0.3.1" "\0"'
    if (-not $rcText.Contains($rcOldFv)) { throw 'Flutter Runner.rc FileVersion VERSION_AS_STRING not found' }
    $rcText = $rcText.Replace($rcOldFv, $rcNewFv)
}
if ($rcText -notmatch 'VALUE "ProductVersion", "0\.3\.1"') {
    $rcOldPv = 'VALUE "ProductVersion", VERSION_AS_STRING "\0"'
    $rcNewPv = 'VALUE "ProductVersion", "0.3.1" "\0"'
    if (-not $rcText.Contains($rcOldPv)) { throw 'Flutter Runner.rc ProductVersion VERSION_AS_STRING not found' }
    $rcText = $rcText.Replace($rcOldPv, $rcNewPv)
}
[System.IO.File]::WriteAllText($flutterRunnerRc, $rcText, $utf8)
Write-Host 'Flutter Runner.rc product identity set to Tuskdesk 0.3.1'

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

# Registry DisplayVersion / Version use product version 0.3.0; protocol crate::VERSION stays 1.5.4.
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
            .set("ProductVersion", "0.3.1")
            .set("FileVersion", "0.3.1.0")
'@
    $buildText = $buildText.Replace($needle, $inject)
    [System.IO.File]::WriteAllText($buildRs, $buildText, $utf8)
}
$buildText = [System.IO.File]::ReadAllText($buildRs, $utf8)
$buildText = $buildText.Replace('.set("ProductVersion", "0.3.0")', '.set("ProductVersion", "0.3.1")')
$buildText = $buildText.Replace('.set("FileVersion", "0.3.0.0")', '.set("FileVersion", "0.3.1.0")')
[System.IO.File]::WriteAllText($buildRs, $buildText, $utf8)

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
                  child: Text('Tuskdesk 0.3.1 - на базе RustDesk 1.5.4')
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
} elseif ($about.Contains('Tuskdesk 0.3.1 - на базе RustDesk 1.5.4') -or
           $about.Contains('Tuskdesk 0.3.1 · на базе RustDesk 1.5.4') -or
           $about.Contains('Tuskdesk 0.3.0 - на базе RustDesk 1.5.4') -or
           $about.Contains('Tuskdesk 0.3.0 · на базе RustDesk 1.5.4')) {
    Write-Host 'About dual-version already present'
    $about = $about.Replace('Tuskdesk 0.3.0 - на базе RustDesk 1.5.4', 'Tuskdesk 0.3.1 - на базе RustDesk 1.5.4')
    $about = $about.Replace('Tuskdesk 0.3.0 · на базе RustDesk 1.5.4', 'Tuskdesk 0.3.1 · на базе RustDesk 1.5.4')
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

# --- Tuskdesk 0.3.0 admission protocol ---
$authSrc = Join-Path $OverlayRoot 'src\tuskdesk_auth.rs'
if (-not (Test-Path -LiteralPath $authSrc)) { throw "Missing $authSrc" }
Copy-Item -LiteralPath $authSrc -Destination (Join-Path $root 'src\tuskdesk_auth.rs') -Force
$libAuth = @"

#[allow(dead_code)]
mod tuskdesk_auth;
"@
Ensure-InsertAfter $libRs "mod tuskdesk_lock;" $libAuth 'mod tuskdesk_auth' 'lib.rs auth mod'

$udpRs = Join-Path $root 'libs\hbb_common\src\udp.rs'
$udpText = [System.IO.File]::ReadAllText($udpRs, $utf8)
if ($udpText -notmatch 'pub async fn send_bytes') {
    $udpNeedle = '    /// Sends a serialized message through the selected UDP transport.'
    if (-not $udpText.Contains($udpNeedle)) {
        $udpNeedle = '    pub async fn send('
    }
    $udpInsert = @'
    pub async fn send_bytes(&mut self, data: Bytes, addr: SocketAddr) -> ResultType<()> {
        match self {
            Self::Direct(f) => {
                f.get_ref().send_to(&data, addr).await?;
            }
            Self::ProxySocks(f) => {
                f.send((data, addr.into_target_addr()?.to_owned())).await?;
            }
        }
        Ok(())
    }

'@
    $idx = $udpText.IndexOf($udpNeedle)
    if ($idx -lt 0) { throw 'udp.rs send marker not found' }
    $udpText = $udpText.Insert($idx, $udpInsert)
    [System.IO.File]::WriteAllText($udpRs, $udpText, $utf8)
}

$coreRs = Join-Path $root 'src\core_main.rs'
Ensure-InsertAfter $coreRs @'
        } else if args[0] == "--build-date" {
            println!("{}", crate::BUILD_DATE);
            return None;
        }
'@ @'

        else if args[0] == "--tuskdesk-activate" {
            crate::tuskdesk_lock::load_tuskdesk_lock();
            match crate::tuskdesk_auth::cli_activate(&args) {
                Ok(()) => {}
                Err(err) => {
                    eprintln!("{err}");
                    std::process::exit(1);
                }
            }
            return None;
        }
'@ 'tuskdesk-activate' 'core_main activate'

$med = Join-Path $root 'src\rendezvous_mediator.rs'
Replace-Once $med @'
        let (mut socket, mut addr) = new_udp_for(&host, CONNECT_TIMEOUT).await?;
'@ @'
        let (mut socket, mut addr) = new_udp_for(&host, CONNECT_TIMEOUT).await?;
        crate::tuskdesk_auth::udp_handshake(&mut socket, match &addr {
            hbb_common::TargetAddr::Ip(a) => *a,
            _ => bail!("Tuskdesk UDP admission needs an IP rendezvous address"),
        }).await?;
'@ 'udp handshake'
Replace-Once $med @'
                            if let Ok(msg) = Message::parse_from_bytes(&bytes) {
                                rz.handle_resp(msg.union, Sink::Framed(&mut socket, &addr), &server, &mut update_latency).await?;
'@ @'
                            let inner = crate::tuskdesk_auth::unwrap_server_frame(&bytes)?;
                            if let Ok(msg) = Message::parse_from_bytes(&inner) {
                                rz.handle_resp(msg.union, Sink::Framed(&mut socket, &addr), &server, &mut update_latency).await?;
'@ 'udp unwrap'
Replace-Once $med @'
        let mut conn = connect_tcp(host.clone(), CONNECT_TIMEOUT).await?;
        let key = crate::get_key(true).await;
        crate::secure_tcp(&mut conn, &key).await?;
'@ @'
        let mut conn = connect_tcp(host.clone(), CONNECT_TIMEOUT).await?;
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut conn).await?;
        crate::tuskdesk_auth::set_mediator_nonce(td_nonce);
'@ 'tcp handshake mediator'
Replace-Once $med @'
                    let msg = Message::parse_from_bytes(&bytes)?;
                    rz.handle_resp(msg.union, Sink::Stream(&mut conn), &server, &mut update_latency).await?
'@ @'
                    let inner = crate::tuskdesk_auth::unwrap_server_frame(&bytes)?;
                    let msg = Message::parse_from_bytes(&inner)?;
                    rz.handle_resp(msg.union, Sink::Stream(&mut conn), &server, &mut update_latency).await?
'@ 'tcp unwrap mediator'
Replace-Once $med @'
            Sink::Framed(socket, addr) => socket.send(msg, addr.to_owned()).await,
            Sink::Stream(stream) => stream.send(msg).await,
'@ @'
            Sink::Framed(socket, addr) => {
                let ip = match addr.to_owned().to_owned() {
                    hbb_common::TargetAddr::Ip(a) => a,
                    _ => bail!("Tuskdesk UDP send needs IP"),
                };
                let inner = msg.write_to_bytes()?;
                let framed = crate::tuskdesk_auth::wrap_udp(&ip, &inner)?;
                socket.send_bytes(framed.into(), ip).await
            }
            Sink::Stream(stream) => {
                let inner = msg.write_to_bytes()?;
                let nonce = crate::tuskdesk_auth::mediator_nonce()?;
                let framed = crate::tuskdesk_auth::wrap_tcp(&nonce, &inner)?;
                stream.send_bytes(framed.into()).await
            }
'@ 'sink wrap'
Replace-Once $med @'
        let data = msg_out.write_to_bytes()?;
        socket.send_to(&data, addr).await?;
'@ @'
        crate::tuskdesk_auth::udp_handshake_raw(socket.as_ref(), addr).await?;
        let data = crate::tuskdesk_auth::wrap_udp(&addr, &msg_out.write_to_bytes()?)?;
        socket.send_to(&data, addr).await?;
'@ 'udp punch wrap'
Replace-Once $med @'
        socket.send(&msg_out).await?;
        crate::create_relay_connection(
'@ @'
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
        crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await?;
        // Forced relay: this peer invents the UUID, so the grant is not in the
        // PunchHole. hbbs returns it on this same TCP session. Do not open hbbr
        // until that grant is stored.
        if !crate::tuskdesk_auth::has_relay_grant(&uuid) {
            let reply = crate::get_next_nonkeyexchange_msg(&mut socket, Some(CONNECT_TIMEOUT))
                .await
                .ok_or_else(|| anyhow::anyhow!("relay grant reply timeout"))?;
            if reply.union.is_none() {
                bail!("relay grant reply was empty");
            }
        }
        if !crate::tuskdesk_auth::has_relay_grant(&uuid) {
            bail!("no relay grant for this session");
        }
        crate::create_relay_connection(
'@ 'relay response to hbbs'
Replace-Once $med @'
                .ok_or_else(|| anyhow!("relay grant reply timeout"))?;
'@ @'
                .ok_or_else(|| anyhow::anyhow!("relay grant reply timeout"))?;
'@ 'relay grant timeout macro'
Replace-Once $med @'
        let bytes = msg_out.write_to_bytes()?;
        socket.send_raw(bytes).await?;
        crate::accept_connection(server.clone(), socket, peer_addr, true, meta, slot).await;
'@ @'
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
        let framed = crate::tuskdesk_auth::wrap_tcp(&td_nonce, &msg_out.write_to_bytes()?)?;
        socket.send_raw(framed).await?;
        crate::accept_connection(server.clone(), socket, peer_addr, true, meta, slot).await;
'@ 'local addr wrap'
Replace-Once $med @'
            crate::secure_tcp_required(&mut socket, &crate::get_key(true).await).await?;
            socket.send(&msg_out).await?;
            return Ok(());
'@ @'
            let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
            crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await?;
            return Ok(());
'@ 'webrtc punch reply wrap'
Replace-Once $med @'
        let bytes = msg_out.write_to_bytes()?;
        socket.send_raw(bytes).await?;
        let local_addr = socket.local_addr();
'@ @'
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
        let bytes = crate::tuskdesk_auth::wrap_tcp(&td_nonce, &msg_out.write_to_bytes()?)?;
        socket.send_raw(bytes).await?;
        let local_addr = socket.local_addr();
'@ 'tcp punch sent wrap'

$clientRs = Join-Path $root 'src\client.rs'
Replace-Once $clientRs @'
            socket.send(&msg_out).await?;
            // below timeout should not bigger than hbbs's connection timeout.
'@ @'
            crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await?;
            // below timeout should not bigger than hbbs's connection timeout.
'@ 'punch request wrap'
Replace-Once $clientRs @'
            socket.send(&msg_out).await?;

            if let Some(msg_in) =
                crate::get_next_nonkeyexchange_msg(&mut socket, Some(CONNECT_TIMEOUT)).await
'@ @'
            let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
            crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await?;

            if let Some(msg_in) =
                crate::get_next_nonkeyexchange_msg(&mut socket, Some(CONNECT_TIMEOUT)).await
'@ 'relay request to hbbs wrap'
Replace-Once $clientRs @'
            uuid,
            conn_type: conn_type.into(),
            ..Default::default()
        });
        conn.send(&msg_out).await?;
        Ok(conn)
'@ @'
            uuid: uuid.clone(),
            conn_type: conn_type.into(),
            ..Default::default()
        });
        let inner = msg_out.write_to_bytes()?;
        let framed = crate::tuskdesk_auth::encode_relay_frame(&uuid, &inner)?;
        conn.send_bytes(framed.into()).await?;
        Ok(conn)
'@ 'hbbr grant frame'
Replace-Once $clientRs @'
                    Ok(Some(Ok(bytes))) => {
                        if let Ok(msg_in) = RendezvousMessage::parse_from_bytes(&bytes) {
'@ @'
                    Ok(Some(Ok(bytes))) => {
                        let bytes = if bytes.len() >= 4 && &bytes[..4] == b"TD03" {
                            match crate::tuskdesk_auth::unwrap_server_frame(&bytes) {
                                Ok(inner) => hbb_common::bytes::BytesMut::from(&inner[..]),
                                Err(err) => {
                                    log::warn!("Tuskdesk ICE frame rejected: {err}");
                                    break;
                                }
                            }
                        } else {
                            bytes
                        };
                        if let Ok(msg_in) = RendezvousMessage::parse_from_bytes(&bytes) {
'@ 'unwrap ice candidates'

$commonAuth = Join-Path $root 'src\common.rs'
Replace-Once $commonAuth @'
        if let Some(Ok(bytes)) = conn.next_timeout(timeout).await {
            if let Ok(msg_in) = RendezvousMessage::parse_from_bytes(&bytes) {
'@ @'
        if let Some(Ok(bytes)) = conn.next_timeout(timeout).await {
            let bytes = if bytes.len() >= 4 && &bytes[..4] == b"TD03" {
                match crate::tuskdesk_auth::unwrap_server_frame(&bytes) {
                    Ok(inner) => hbb_common::bytes::BytesMut::from(&inner[..]),
                    Err(_) => return None,
                }
            } else {
                bytes
            };
            if let Ok(msg_in) = RendezvousMessage::parse_from_bytes(&bytes) {
'@ 'unwrap rendezvous replies'
Replace-Once $commonAuth @'
        socket.send(&msg_out).await?;
        if let Some(msg_in) = get_next_nonkeyexchange_msg(&mut socket, None).await {
'@ @'
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
        crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await?;
        if let Some(msg_in) = get_next_nonkeyexchange_msg(&mut socket, None).await {
'@ 'nat test wrap'

Replace-Once $clientRs @'
        let mut my_addr = socket.local_addr();
'@ @'
        let mut my_addr = socket.local_addr();
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await?;
'@ 'punch admission'
Replace-Once $clientRs @'
            match secure_tcp_required(&mut socket, &key).await {
                Ok(()) => exchanged = true,
                Err(err) => {
                    log::warn!(
                        "WebRTC signalling to {} cannot be encrypted, punching without WebRTC: {}",
                        rendezvous_server,
                        err
                    );
                    webrtc_offerer = None;
                    socket = connect_tcp(&*rendezvous_server, CONNECT_TIMEOUT).await?;
                    my_addr = socket.local_addr();
                }
            }
        }
        if !exchanged && legacy_secure {
            secure_tcp(&mut socket, &key)
                .await
                .map_err(|e| anyhow!("Failed to secure tcp: {}", e))?;
        }
'@ @'
            // Protected hbbs never sends the stock key exchange. Admission above already
            // checked the server key, so the offer stays on this socket.
            exchanged = true;
        }
        let _ = legacy_secure;
'@ 'punch skips stock key exchange'
Replace-Once $clientRs @'
    fn spawn_webrtc_ice_bridge(
        mut socket: Stream,
        mut local_ice_rx: Option<UnboundedReceiver<String>>,
        webrtc: WebRTCStream,
        peer: String,
        session_key: String,
'@ @'
    fn spawn_webrtc_ice_bridge(
        mut socket: Stream,
        td_nonce: [u8; 32],
        mut local_ice_rx: Option<UnboundedReceiver<String>>,
        webrtc: WebRTCStream,
        peer: String,
        session_key: String,
'@ 'ice bridge nonce'
Replace-Once $clientRs @'
                                match timeout(3000, socket.send(&msg)).await {
'@ @'
                                let framed = crate::tuskdesk_auth::wrap_tcp(&td_nonce, &msg.write_to_bytes().unwrap_or_default()).unwrap_or_default();
                                match timeout(3000, socket.send_bytes(framed.into())).await {
'@ 'ice candidate wrap'
Replace-Once $clientRs @'
                        match timeout(3000, socket.send(&msg)).await {
'@ @'
                        let framed = crate::tuskdesk_auth::wrap_tcp(&td_nonce, &msg.write_to_bytes().unwrap_or_default()).unwrap_or_default();
                        match timeout(3000, socket.send_bytes(framed.into())).await {
'@ 'ice candidate resend wrap'
Replace-Once $clientRs @'
                                    webrtc_bridge_stop = Some(Self::spawn_webrtc_ice_bridge(
                                        socket,
                                        local_ice_rx,
                                        webrtc.clone(),
                                        peer.clone(),
                                        session_key,
                                    ));
'@ @'
                                    webrtc_bridge_stop = Some(Self::spawn_webrtc_ice_bridge(
                                        socket,
                                        td_nonce,
                                        local_ice_rx,
                                        webrtc.clone(),
                                        peer.clone(),
                                        session_key,
                                    ));
'@ 'relay ice bridge nonce'
Replace-Once $clientRs @'
                    webrtc_bridge_stop = Some(Self::spawn_webrtc_ice_bridge(
                        socket,
                        local_ice_rx,
                        webrtc.clone(),
                        peer.clone(),
                        session_key,
                    ));
'@ @'
                    webrtc_bridge_stop = Some(Self::spawn_webrtc_ice_bridge(
                        socket,
                        td_nonce,
                        local_ice_rx,
                        webrtc.clone(),
                        peer.clone(),
                        session_key,
                    ));
'@ 'punch ice bridge nonce'
Replace-Once $clientRs @'
            if !key.is_empty() && (!token.is_empty() || !switch_code.is_empty()) {
                secure_tcp(&mut socket, key).await?;
            }
'@ @'
            // Protected hbbs admits this socket in the Tuskdesk handshake below.
'@ 'relay request skips stock key exchange'
Replace-Once $clientRs @'
    crate::secure_tcp(&mut conn, &key).await?;
    let mut msg_out = RendezvousMessage::new();
    msg_out.set_hc(HealthCheck {
'@ @'
    let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut conn).await?;
    let mut msg_out = RendezvousMessage::new();
    msg_out.set_hc(HealthCheck {
'@ 'health check admission'
Replace-Once $clientRs @'
    conn.send(&msg_out).await?;
    loop {
        tokio::select! {
            res = rx.recv() => {
                if res.is_none() {
                    log::debug!("HC connection is closed as controlling connection exits");
'@ @'
    crate::tuskdesk_auth::send_tcp_msg(&mut conn, &td_nonce, &msg_out).await?;
    loop {
        tokio::select! {
            res = rx.recv() => {
                if res.is_none() {
                    log::debug!("HC connection is closed as controlling connection exits");
'@ 'health check wrap'
Replace-Once $clientRs @'
                let bytes = res.ok_or_else(|| anyhow!("Rendezvous connection is reset by the peer"))??;
                if bytes.is_empty() {
                    conn.send_bytes(bytes::Bytes::new()).await?;
                    continue; // heartbeat
                }
                let msg = RendezvousMessage::parse_from_bytes(&bytes)?;
'@ @'
                let bytes = res.ok_or_else(|| anyhow!("Rendezvous connection is reset by the peer"))??;
                if bytes.is_empty() {
                    conn.send_bytes(bytes::Bytes::new()).await?;
                    continue; // heartbeat
                }
                let bytes = crate::tuskdesk_auth::unwrap_server_frame(&bytes)?;
                let msg = RendezvousMessage::parse_from_bytes(&bytes)?;
'@ 'health check unwrap'
Replace-Once $clientRs @'
        if let Err(e) = socket.send(&msg_out).await {
            log::debug!("Failed to send peers online states query, {e}");
'@ @'
        let td_nonce = match crate::tuskdesk_auth::tcp_handshake(&mut socket).await {
            Ok(nonce) => nonce,
            Err(e) => {
                log::debug!("Failed to admit peers online stream, {e}");
                return Ok((vec![], ids.clone()));
            }
        };
        if let Err(e) = crate::tuskdesk_auth::send_tcp_msg(&mut socket, &td_nonce, &msg_out).await {
            log::debug!("Failed to send peers online states query, {e}");
'@ 'online query wrap'
Replace-Once $clientRs @'
    let data = msg_out.write_to_bytes()?;
    for _ in 0..2 {
        if let Err(e) = udp_socket.send_to(&data, server_addr).await {
'@ @'
    if let Err(e) = crate::tuskdesk_auth::udp_handshake_raw(udp_socket.as_ref(), server_addr).await {
        log::warn!("UDP NAT test admission failed: {}", e);
        return Ok(());
    }
    let data = crate::tuskdesk_auth::wrap_udp(&server_addr, &msg_out.write_to_bytes()?)?;
    for _ in 0..2 {
        if let Err(e) = udp_socket.send_to(&data, server_addr).await {
'@ 'udp nat admission'
Replace-Once $clientRs @'
                        match RendezvousMessage::parse_from_bytes(&buf[0..n]) {
'@ @'
                        let inner = match crate::tuskdesk_auth::unwrap_server_frame(&buf[0..n]) {
                            Ok(inner) => inner,
                            Err(e) => {
                                log::warn!("UDP NAT test frame rejected: {}", e);
                                continue;
                            }
                        };
                        match RendezvousMessage::parse_from_bytes(&inner) {
'@ 'udp nat unwrap'

$uiRs = Join-Path $root 'src\ui_interface.rs'
Replace-Once $uiRs @'
        let mut ok = false;
        if socket.send(&msg_out).await.is_ok() {
'@ @'
        let mut ok = false;
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut socket).await.ok();
        let sent = if let Some(nonce) = td_nonce.as_ref() {
            crate::tuskdesk_auth::send_tcp_msg(&mut socket, nonce, &msg_out).await.is_ok()
        } else {
            false
        };
        if sent {
'@ 'id check wrap'

$serverRs = Join-Path $root 'src\server.rs'
Replace-Once $serverRs @'
        uuid,
        ..Default::default()
    });
    stream.send(&msg_out).await?;
    create_tcp_connection(server, stream, peer_addr, secure, meta).await?;
'@ @'
        uuid: uuid.clone(),
        ..Default::default()
    });
    let inner = msg_out.write_to_bytes()?;
    let framed = crate::tuskdesk_auth::encode_relay_frame(&uuid, &inner)?;
    stream.send_bytes(framed.into()).await?;
    create_tcp_connection(server, stream, peer_addr, secure, meta).await?;
'@ 'controlled relay grant'

Replace-Once $med @'
        if !webrtc_sdp_answer.is_empty() {
            let key = crate::get_key(true).await;
            if let Err(err) = crate::secure_tcp_required(&mut socket, &key).await {
                log::warn!("relaying without the WebRTC answer, it cannot be encrypted: {err}");
                webrtc_sdp_answer = String::new();
                socket = connect_tcp(&*self.host, CONNECT_TIMEOUT).await?;
            }
        }
'@ @'
        // Protected hbbs admits the relay response on the Tuskdesk handshake below.
'@ 'relay response skips stock key exchange'
Replace-Once $med @'
                let mut conn = None;
                let key = crate::get_key(true).await;
                while let Some(candidate) = local_ice_rx.recv().await {
'@ @'
                let mut conn = None;
                let mut ice_nonce = None;
                let key = crate::get_key(true).await;
                while let Some(candidate) = local_ice_rx.recv().await {
'@ 'ice nonce slot'
Replace-Once $med @'
                                    if let Err(err) = crate::secure_tcp_required(&mut s, &key).await
                                    {
                                        log::warn!(
                                            "failed to secure the WebRTC ICE candidate connection: {}",
                                            err
                                        );
                                        break;
                                    }
                                    conn = Some(s);
'@ @'
                                    match crate::tuskdesk_auth::tcp_handshake(&mut s).await {
                                        Ok(nonce) => {
                                            ice_nonce = Some(nonce);
                                            conn = Some(s);
                                        }
                                        Err(err) => {
                                            log::warn!("failed to admit the WebRTC ICE candidate connection: {}", err);
                                            break;
                                        }
                                    }
'@ 'ice candidate admission'
Replace-Once $med @'
                            match s.send(&msg).await {
'@ @'
                            let sent = match ice_nonce {
                                Some(nonce) => match crate::tuskdesk_auth::wrap_tcp(&nonce, &msg.write_to_bytes().unwrap_or_default()) {
                                    Ok(framed) => s.send_bytes(framed.into()).await,
                                    Err(err) => Err(err),
                                },
                                None => Err(anyhow::anyhow!("ICE candidate connection is not admitted")),
                            };
                            match sent {
'@ 'ice candidate wrap'

Replace-Once $commonAuth @'
        let key = crate::get_key(true).await;
        secure_tcp_silent(&mut conn, &key).await?;
'@ @'
        let td_nonce = crate::tuskdesk_auth::tcp_handshake(&mut conn).await?;
'@ 'proxy admission'
Replace-Once $commonAuth @'
        conn.send(&msg_out).await?;

        match conn.next().await {
            Some(Ok(bytes)) => {
                let msg_in = RendezvousMessage::parse_from_bytes(&bytes)?;
'@ @'
        crate::tuskdesk_auth::send_tcp_msg(&mut conn, &td_nonce, &msg_out).await?;

        match conn.next().await {
            Some(Ok(bytes)) => {
                let bytes = crate::tuskdesk_auth::unwrap_server_frame(&bytes)?;
                let msg_in = RendezvousMessage::parse_from_bytes(&bytes)?;
'@ 'proxy wrap'

Write-Host ("Tuskdesk overlay applied to {0} (upstream {1}, product {2})" -f $root, $pin.upstream_tag, $pin.product_version)
