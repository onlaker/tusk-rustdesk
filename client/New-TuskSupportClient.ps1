# Builds one Windows file a site or engineer can double-click (Tuskdesk 0.3.0 overlay client).
# Packages: branded Tuskdesk setup EXE + lock file + install.ps1 into the offline
# IExpress/Tauri wrapper. Also writes the AGPL source archive next to the EXE.
#
# Roles:
#   customer (default) — whitelist + desktop ID/password card; requires -EngineerId
#   engineer — locked rendezvous only; no whitelist, no ID/password card; no -EngineerId
#
# Output names:
#   customer + ru -> client\dist\Tuskdesk.exe (+ legacy Tusk-Support.exe)
#   customer + en -> client\dist\Tuskdesk-en.exe
#   engineer + ru -> client\dist\Tuskdesk-engineer.exe
#   engineer + en -> client\dist\Tuskdesk-engineer-en.exe
#Requires -Version 5.1
param(
    [string]$ServerIp,
    [string]$PublicKey,
    [string]$EngineerId,
    [string]$Language = '',
    [string]$Role = '',
    [string]$ActivationUrl = '',
    [string]$ActivationFingerprint = '',
    [switch]$SkipAgplArchive
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile = Join-Path $Root 'tusk-support.client.json'
$PinFile = Join-Path $Root 'overlay\upstream.pin'
if (Test-Path -LiteralPath $ConfigFile) {
    $cfg = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $ServerIp) { $ServerIp = [string]$cfg.serverIp }
    if (-not $PublicKey) { $PublicKey = [string]$cfg.publicKey }
    if (-not $EngineerId) { $EngineerId = [string]$cfg.engineerId }
    if (-not $Language -and $cfg.PSObject.Properties.Name -contains 'language') {
        $Language = [string]$cfg.language
    }
    if (-not $Role -and $cfg.PSObject.Properties.Name -contains 'role') {
        $Role = [string]$cfg.role
    }
}
if (-not $Language) { $Language = 'ru' }
$Language = ([string]$Language).Trim().ToLowerInvariant()
if ($Language -notin @('ru', 'en')) {
    throw "Language must be 'ru' or 'en' (got '$Language'). Default is ru for the Russian customer pack."
}
if (-not $Role) { $Role = 'customer' }
$Role = ([string]$Role).Trim().ToLowerInvariant()
if ($Role -notin @('customer', 'engineer')) {
    throw "Role must be 'customer' or 'engineer' (got '$Role'). Default is customer."
}
$IsEngineer = ($Role -eq 'engineer')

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

if (-not (Test-Path -LiteralPath $PinFile)) { throw "Нет $PinFile - сначала нужен pin upstream." }
$pin = Get-PinMap $PinFile

$ServerIp = ([string]$ServerIp).Trim()
$PublicKey = ([string]$PublicKey).Trim()
$EngineerId = ([string]$EngineerId).Trim()

function Normalize-EngineerIdList([string]$Raw) {
    if ($null -eq $Raw) { return '' }
    $text = ([string]$Raw).Trim()
    if (-not $text) { return '' }
    $ids = New-Object System.Collections.Generic.List[string]
    $seen = @{}
    foreach ($part in $text.Split(',')) {
        $id = ([string]$part).Trim()
        if (-not $id) { continue }
        if ($id -notmatch '^[0-9A-Za-z]{6,32}$') {
            throw ("-EngineerId: each ID must be 6-32 alphanumeric chars, no '*'. Bad token: '{0}'." -f $id)
        }
        if ($seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        [void]$ids.Add($id)
    }
    if ($ids.Count -eq 0) {
        throw ("-EngineerId: no IDs after comma-split. Raw: '{0}'." -f $text)
    }
    return ($ids -join ',')
}

$usage = @'
Обязательные параметры упаковки Tuskdesk (args или client\tusk-support.client.json):
  -ServerIp   публичный IPv4 VPS (не 127.0.0.1 / 0.0.0.0)
  -PublicKey  одна строка из data\id_ed25519.pub (не приватный id_ed25519)
  -EngineerId один или несколько RustDesk ID через запятую (только Role=customer; белый список)
  -Language   ru (по умолчанию) или en (China / English pack)
  -Role       customer (по умолчанию) или engineer (без whitelist и без ID/password card)
  -SkipAgplArchive  только EXE (пропуск AGPL zip; при TLS/clone сбое к github.com)

Примеры:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "ваш-id"
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "id1,id2"
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "your-id" -Language en
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -Role engineer
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -Role engineer -Language en
  # Только EXE, если AGPL clone к github.com падает (schannel/TLS):
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
    -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "ваш-id" -SkipAgplArchive
'@

$missing = @()
if (-not $ServerIp) { $missing += '-ServerIp' }
if (-not $PublicKey) { $missing += '-PublicKey' }
if (-not $IsEngineer -and -not $EngineerId) { $missing += '-EngineerId' }
if ($missing.Count -gt 0) {
    throw ("Не задано: {0}. Без аргументов скрипт не упаковывает клиент.`n{1}" -f ($missing -join ', '), $usage)
}
if ($IsEngineer -and $EngineerId) {
    Write-Host 'Role=engineer: -EngineerId ignored (no id-whitelist in engineer pack).'
    $EngineerId = ''
}

if ($ServerIp -notmatch '^(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)$') {
    throw ("-ServerIp должен быть публичным IPv4 VPS. Сейчас: '{0}'.`n{1}" -f $ServerIp, $usage)
}
if ($ServerIp -eq '127.0.0.1' -or $ServerIp -eq '0.0.0.0') {
    throw ("В клиент кладётся публичный IP VPS, не localhost. Сейчас: '{0}'.`n{1}" -f $ServerIp, $usage)
}
try {
    $keyBytes = [Convert]::FromBase64String($PublicKey)
} catch {
    throw ("-PublicKey должен быть одной строкой из data\id_ed25519.pub (Base64). Приватный id_ed25519 передавать нельзя.`n{0}" -f $usage)
}
if ($keyBytes.Length -ne 32) {
    throw ("-PublicKey должен декодироваться в 32 байта (файл id_ed25519.pub, не id_ed25519).`n{0}" -f $usage)
}
if (-not $IsEngineer) {
    try {
        $EngineerId = Normalize-EngineerIdList $EngineerId
    } catch {
        throw ("{0}`n{1}" -f $_.Exception.Message, $usage)
    }
}

$templatePath = Join-Path $Root 'install.ps1'
if (-not (Test-Path -LiteralPath $templatePath)) { throw "Нет $templatePath" }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $templatePath -SelfTest
if ($LASTEXITCODE -ne 0) { throw 'Проверка install.ps1 не прошла.' }

$VendorDir = Join-Path $Root 'vendor'
$Vendor = Join-Path $VendorDir ('tuskdesk-{0}-x86_64.exe' -f $pin.product_version)
New-Item -ItemType Directory -Force -Path $VendorDir | Out-Null
if (-not (Test-Path -LiteralPath $Vendor)) {
    $build = Join-Path $Root 'overlay\Build-Tuskdesk.ps1'
    if (-not (Test-Path -LiteralPath $build)) { throw "Нет $build и нет готового $Vendor" }
    Write-Host "Нет $Vendor - собираю overlay (Flutter/Rust/VS). Это долго."
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $build
    if ($LASTEXITCODE -ne 0) { throw "Build-Tuskdesk.ps1 не прошёл (код $LASTEXITCODE)" }
}
if (-not (Test-Path -LiteralPath $Vendor)) {
    throw "После сборки нет $Vendor. Соберите вручную: powershell -File .\client\overlay\Build-Tuskdesk.ps1"
}

$utf8 = New-Object System.Text.UTF8Encoding $false
$install = [System.IO.File]::ReadAllText($templatePath, $utf8)
$bakeEngineerId = if ($IsEngineer) { '' } else { $EngineerId }
$install = $install.
    Replace('__SERVER_IP__', $ServerIp).
    Replace('__PUBLIC_KEY__', $PublicKey).
    Replace('__ENGINEER_ID__', $bakeEngineerId).
    Replace('__LANGUAGE__', $Language).
    Replace('__CLIENT_ROLE__', $Role)
if ($install.Contains('__SERVER_IP__') -or $install.Contains('__PUBLIC_KEY__') -or $install.Contains('__ENGINEER_ID__') -or $install.Contains('__LANGUAGE__') -or $install.Contains('__CLIENT_ROLE__')) {
    throw 'В установщике остались пустые поля.'
}
foreach ($banned in @('debug-24e71b', 'password-recovered', 'Get-Content -LiteralPath $desktop')) {
    if ($install.Contains($banned)) { throw "В установщике осталось лишнее: $banned" }
}
if (-not $IsEngineer) {
    $passwordMarker = if ($Language -eq 'en') { 'Password: {2}' } else { 'Пароль: {2}' }
    if (-not $install.Contains($passwordMarker)) { throw "В установщике нет текста с паролем для Language=$Language." }
}
if ($install -notlike "*`$ProductName = 'Tuskdesk'*") {
    throw 'В установщике нет ProductName Tuskdesk.'
}

if (-not $ActivationUrl) { $ActivationUrl = ('https://{0}:8443' -f $ServerIp) }
$ActivationUrl = $ActivationUrl.Trim().TrimEnd('/')
$ActivationFingerprint = ([string]$ActivationFingerprint).Trim().ToLowerInvariant()
if ($ActivationFingerprint -and $ActivationFingerprint -notmatch '^[0-9a-f]{64}$') {
    throw '-ActivationFingerprint must be the SHA-256 hex of the activation certificate, or empty for a public CA certificate.'
}
$lockObj = @{
    server = $ServerIp
    key = $PublicKey
    activationUrl = $ActivationUrl
    activationFingerprint = $ActivationFingerprint
}
$lockJson = ($lockObj | ConvertTo-Json -Compress)

$stage = 'C:\TuskdeskBuild\worker'
$sedPath = 'C:\TuskdeskBuild\worker.sed'
# Sibling name expected by client/ui (find_installer).
$worker = 'C:\TuskdeskBuild\Tusk-Support.exe'
if (Test-Path -LiteralPath 'C:\TuskdeskBuild') {
    Remove-Item -LiteralPath 'C:\TuskdeskBuild' -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -LiteralPath $Vendor -Destination (Join-Path $stage 'tuskdesk-setup.exe')
$utf8bom = New-Object System.Text.UTF8Encoding $true
[System.IO.File]::WriteAllText((Join-Path $stage 'install.ps1'), $install, $utf8bom)
[System.IO.File]::WriteAllText((Join-Path $stage 'tuskdesk-lock.json'), $lockJson, $utf8)
$vbs = @"
Set shell = CreateObject("Wscript.Shell")
folder = Left(WScript.ScriptFullName, InStrRev(WScript.ScriptFullName, "\"))
cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File """ & folder & "install.ps1"""
shell.Run cmd, 0, True
"@
[System.IO.File]::WriteAllText((Join-Path $stage 'launch.vbs'), $vbs, [System.Text.Encoding]::ASCII)

function Find-UiSetupExe {
    $candidates = @(
        (Join-Path $Root 'dist\Tusk-Support-Setup.exe'),
        (Join-Path $Root 'ui\src-tauri\target\release\tusk-support-setup.exe')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return $null
}

function Test-UiSetupExeStale([string]$ExePath) {
    if (-not $ExePath -or -not (Test-Path -LiteralPath $ExePath)) { return $true }
    $exeTime = (Get-Item -LiteralPath $ExePath).LastWriteTimeUtc
    $sourceRoots = @(
        (Join-Path $Root 'ui\src'),
        (Join-Path $Root 'ui\src-tauri\src'),
        (Join-Path $Root 'ui\src-tauri\tauri.conf.json'),
        (Join-Path $Root 'ui\package.json'),
        (Join-Path $Root 'ui\index.html')
    )
    foreach ($src in $sourceRoots) {
        if (-not (Test-Path -LiteralPath $src)) { continue }
        $item = Get-Item -LiteralPath $src
        if ($item.PSIsContainer) {
            $newer = Get-ChildItem -LiteralPath $src -Recurse -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTimeUtc -gt $exeTime } |
                Select-Object -First 1
            if ($newer) {
                Write-Host ("UI source newer than setup EXE: {0}" -f $newer.FullName)
                return $true
            }
        } elseif ($item.LastWriteTimeUtc -gt $exeTime) {
            Write-Host ("UI source newer than setup EXE: {0}" -f $item.FullName)
            return $true
        }
    }
    # EN/role packs need a binary that understands sidecars / --lang --role.
    # Rust may strip invoke handler symbol names; check stable string literals instead.
    try {
        $bytes = [System.IO.File]::ReadAllBytes($ExePath)
        $ascii = [System.Text.Encoding]::ASCII.GetString($bytes)
        if ($ascii -notlike '*tuskdesk-lang.txt*' -or $ascii -notlike '*--lang*' -or $ascii -notlike '*Support Access*') {
            Write-Host 'Setup EXE is missing EN lang markers (tuskdesk-lang.txt / --lang / Support Access) — rebuild required.'
            return $true
        }
        if ($ascii -notlike '*C:\Users\Public\Tuskdesk\ui*') {
            Write-Host 'Setup EXE is missing Public UI bridge path — rebuild required.'
            return $true
        }
    } catch {
        return $true
    }
    return $false
}

function Invoke-UiSetupBuild {
    $uiBuild = Join-Path $Root 'ui\scripts\Build-TuskSupport.ps1'
    if (-not (Test-Path -LiteralPath $uiBuild)) {
        throw "Нет исходников окна установщика: ожидался $uiBuild (ветка ui/installer должна быть в checkout)."
    }
    Write-Host 'Собираю client\ui\scripts\Build-TuskSupport.ps1 (нужны Node.js, Rust и MSVC/lld).'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uiBuild
    if ($LASTEXITCODE -ne 0) {
        throw "Сборка окна установщика не прошла (код $LASTEXITCODE). Соберите вручную: powershell -NoProfile -ExecutionPolicy Bypass -File .\client\ui\scripts\Build-TuskSupport.ps1"
    }
}

$uiExe = Find-UiSetupExe
if (-not $uiExe -or (Test-UiSetupExeStale $uiExe)) {
    Invoke-UiSetupBuild
    $uiExe = Find-UiSetupExe
}
if (-not $uiExe) {
    throw 'После сборки нет client\dist\Tusk-Support-Setup.exe. Проверьте вывод Build-TuskSupport.ps1.'
}
if (Test-UiSetupExeStale $uiExe) {
    throw "Setup EXE всё ещё устарел после сборки: $uiExe"
}

function Publish-IExpress([string]$StageDir, [string]$SedFile, [string]$Target, [string]$Launch, [string]$ShowWindow, [string[]]$Files) {
    $lines = @(
        '[Version]',
        'Class=IEXPRESS',
        'SEDVersion=3',
        '[Options]',
        'PackagePurpose=InstallApp',
        "ShowInstallProgramWindow=$ShowWindow",
        'HideExtractAnimation=1',
        'UseLongFileName=1',
        'InsideCompressed=0',
        'CAB_FixedSize=0',
        'CAB_ResvCodeSigning=0',
        'RebootMode=N',
        'InstallPrompt=',
        'DisplayLicense=',
        'FinishMessage=',
        "TargetName=$Target",
        'FriendlyName=Tuskdesk',
        "AppLaunched=$Launch",
        'PostInstallCmd=<None>',
        'AdminQuietInstCmd=',
        'UserQuietInstCmd=',
        'SourceFiles=SourceFiles',
        '[SourceFiles]',
        "SourceFiles0=$StageDir",
        '[SourceFiles0]'
    )
    for ($i = 0; $i -lt $Files.Count; $i++) {
        $lines += ('%FILE{0}%=' -f $i)
    }
    $lines += '[Strings]'
    for ($i = 0; $i -lt $Files.Count; $i++) {
        $lines += ('FILE{0}="{1}"' -f $i, $Files[$i])
    }
    [System.IO.File]::WriteAllLines($SedFile, $lines, [System.Text.Encoding]::ASCII)
    $iexpress = Join-Path $env:SystemRoot 'System32\iexpress.exe'
    & $iexpress /N /Q $SedFile | Out-Null
}

function Find-MtExe {
    $kits = Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin'
    if (Test-Path -LiteralPath $kits) {
        $hit = Get-ChildItem -LiteralPath $kits -Recurse -Filter mt.exe -ErrorAction SilentlyContinue |
            Where-Object { $_.FullName -match '\\x64\\mt\.exe$' } |
            Sort-Object FullName -Descending |
            Select-Object -First 1
        if ($hit) { return $hit.FullName }
    }
    $cmd = Get-Command mt.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { return $cmd.Source }
    return $null
}

function Set-InstallerRequireAdministrator([string]$ExePath) {
    # Double-click of the outer pack must raise UAC before IExpress extracts or
    # the setup window opens. The installed Tuskdesk.exe is not stamped.
    $manifest = Join-Path $Root 'installer-require-admin.manifest'
    if (-not (Test-Path -LiteralPath $manifest)) {
        throw "Missing $manifest"
    }
    $mt = Find-MtExe
    if (-not $mt) {
        throw 'mt.exe not found. Install the Windows SDK so the installer can request requireAdministrator.'
    }
    & $mt -nologo -manifest $manifest "-outputresource:$ExePath;#1"
    if ($LASTEXITCODE -ne 0) {
        throw "mt.exe failed to stamp requireAdministrator on $ExePath (exit $LASTEXITCODE)"
    }
    $ascii = [System.Text.Encoding]::ASCII.GetString([System.IO.File]::ReadAllBytes($ExePath))
    if ($ascii -notlike '*requireAdministrator*') {
        throw "Packed EXE is missing requireAdministrator: $ExePath"
    }
}

Publish-IExpress $stage $sedPath $worker 'wscript.exe //B //Nologo launch.vbs' '0' @('launch.vbs', 'install.ps1', 'tuskdesk-setup.exe', 'tuskdesk-lock.json')
$workerItem = Get-Item -LiteralPath $worker -ErrorAction SilentlyContinue
if (-not $workerItem -or $workerItem.Length -lt 5MB) {
    throw "IExpress не собрал $worker"
}

$outerStage = 'C:\TuskdeskBuild\outer'
$outerSed = 'C:\TuskdeskBuild\outer.sed'
if ($IsEngineer) {
    $packedName = if ($Language -eq 'en') { 'Tuskdesk-engineer-en.exe' } else { 'Tuskdesk-engineer.exe' }
} else {
    $packedName = if ($Language -eq 'en') { 'Tuskdesk-en.exe' } else { 'Tuskdesk.exe' }
}
$packed = Join-Path 'C:\TuskdeskBuild' $packedName
New-Item -ItemType Directory -Force -Path $outerStage | Out-Null
Copy-Item -LiteralPath $uiExe -Destination (Join-Path $outerStage 'Tusk-Support-Setup.exe') -Force
Copy-Item -LiteralPath $worker -Destination (Join-Path $outerStage 'Tusk-Support.exe') -Force
# Sidecars read by the Tauri setup window. Missing lang => ru; missing role => customer.
[System.IO.File]::WriteAllText((Join-Path $outerStage 'tuskdesk-lang.txt'), $Language, [System.Text.Encoding]::ASCII)
[System.IO.File]::WriteAllText((Join-Path $outerStage 'tuskdesk-role.txt'), $Role, [System.Text.Encoding]::ASCII)
# Also pass --lang/--role on the IExpress launch line so EN packs do not depend only on
# discovering sidecars next to current_exe() after extraction.
$outerLaunch = 'Tusk-Support-Setup.exe --lang {0} --role {1}' -f $Language, $Role
Publish-IExpress $outerStage $outerSed $packed $outerLaunch '1' @('Tusk-Support-Setup.exe', 'Tusk-Support.exe', 'tuskdesk-lang.txt', 'tuskdesk-role.txt')
$built = Get-Item -LiteralPath $packed -ErrorAction SilentlyContinue
if (-not $built -or $built.Length -lt 8MB) {
    throw "IExpress не собрал окно и установщик в $packed"
}

$dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$out = Join-Path $dist $packedName
Copy-Item -LiteralPath $packed -Destination $out -Force
Set-InstallerRequireAdministrator $out
if (-not $IsEngineer -and $Language -eq 'ru') {
    # Keep legacy filename for existing runbooks during the 0.3.0 cutover.
    Copy-Item -LiteralPath $out -Destination (Join-Path $dist 'Tusk-Support.exe') -Force
}
Remove-Item -LiteralPath 'C:\TuskdeskBuild' -Recurse -Force

if (-not $SkipAgplArchive) {
    $agpl = Join-Path $Root 'scripts\New-AgplArchive.ps1'
    # Soft-fail: site EXE is already in $out. Transient GitHub TLS/schannel clone
    # failures must not abort a successful pack (AGPL zip can be rebuilt later).
    $agplCode = 0
    $agplErr = ''
    try {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $agpl -OutDir $dist
        $agplCode = $LASTEXITCODE
        if ($null -eq $agplCode) { $agplCode = 0 }
    } catch {
        $agplCode = 1
        $agplErr = $_.Exception.Message
    }
    if ($agplCode -ne 0) {
        Write-Warning @"
AGPL source archive failed (exit $agplCode)$(if ($agplErr) { ": $agplErr" } else { '' }).
Packed EXE is still ready: $out
Re-run later:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\client\scripts\New-AgplArchive.ps1
Or pack EXE-only next time with -SkipAgplArchive (skips this step entirely).
"@
    }
} else {
    Write-Host 'SkipAgplArchive: packed EXE only (no Tuskdesk-*-source.zip).'
}

Write-Host ("Packed Role={0} Language={1} -> {2}" -f $Role, $Language, $out)
Write-Output $out
