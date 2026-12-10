# Builds one Windows file a site can double-click.
# The file installs or updates RustDesk to 1.5.4, points it at this VPS,
# sets the engineer whitelist and a permanent password, then shows the ID and password.
#Requires -Version 5.1
param(
    [string]$ServerIp,
    [string]$PublicKey,
    [string]$EngineerId
)

$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $MyInvocation.MyCommand.Path
$ConfigFile = Join-Path $Root 'tusk-support.client.json'
if (Test-Path -LiteralPath $ConfigFile) {
    $cfg = Get-Content -LiteralPath $ConfigFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if (-not $ServerIp) { $ServerIp = [string]$cfg.serverIp }
    if (-not $PublicKey) { $PublicKey = [string]$cfg.publicKey }
    if (-not $EngineerId) { $EngineerId = [string]$cfg.engineerId }
}

$ServerIp = ([string]$ServerIp).Trim()
$PublicKey = ([string]$PublicKey).Trim()
$EngineerId = ([string]$EngineerId).Trim()

if ($ServerIp -notmatch '^(?:(?:25[0-5]|2[0-4]\d|[01]?\d\d?)\.){3}(?:25[0-5]|2[0-4]\d|[01]?\d\d?)$') {
    throw 'Нужен публичный IPv4 этого VPS. 127.0.0.1 и 0.0.0.0 в клиент не кладём.'
}
if ($ServerIp -eq '127.0.0.1' -or $ServerIp -eq '0.0.0.0') {
    throw 'В клиент кладётся публичный IP VPS, не адрес localhost.'
}
try {
    $keyBytes = [Convert]::FromBase64String($PublicKey)
} catch {
    throw 'PublicKey должен быть одной строкой из data/id_ed25519.pub. Приватный id_ed25519 передавать нельзя.'
}
if ($keyBytes.Length -ne 32) {
    throw 'PublicKey должен декодироваться в 32 байта. Это файл id_ed25519.pub, не id_ed25519.'
}
if ($EngineerId -notmatch '^[0-9A-Za-z]{6,32}$') {
    throw 'Нужен один RustDesk ID инженера: буквы и цифры, без запятых и без звёздочек.'
}

$templatePath = Join-Path $Root 'install.ps1'
if (-not (Test-Path -LiteralPath $templatePath)) { throw "Нет $templatePath" }
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $templatePath -SelfTest
if ($LASTEXITCODE -ne 0) { throw 'Проверка install.ps1 не прошла.' }

$VendorDir = Join-Path $Root 'vendor'
$Vendor = Join-Path $VendorDir 'rustdesk-1.5.4-x86_64.exe'
$ExpectedHash = '9661A978CF138453DFFFD6DB3140FD5A8775A66C98BC676D247DB576388673E0'
New-Item -ItemType Directory -Force -Path $VendorDir | Out-Null
if (-not (Test-Path -LiteralPath $Vendor)) {
    $url = 'https://github.com/rustdesk/rustdesk/releases/download/1.5.4/rustdesk-1.5.4-x86_64.exe'
    & curl.exe -fL --retry 3 -o $Vendor $url
    if ($LASTEXITCODE -ne 0) { throw "Не удалось скачать $url" }
}
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Vendor).Hash
if ($hash -ne $ExpectedHash) {
    throw "Контрольная сумма установщика не совпала с релизом 1.5.4: $hash"
}

$utf8 = New-Object System.Text.UTF8Encoding $false
$install = [System.IO.File]::ReadAllText($templatePath, $utf8)
$install = $install.Replace('__SERVER_IP__', $ServerIp).Replace('__PUBLIC_KEY__', $PublicKey).Replace('__ENGINEER_ID__', $EngineerId)
if ($install.Contains('__SERVER_IP__') -or $install.Contains('__PUBLIC_KEY__') -or $install.Contains('__ENGINEER_ID__')) {
    throw 'В установщике остались пустые поля.'
}
foreach ($banned in @('debug-24e71b', 'password-recovered', 'Get-Content -LiteralPath $desktop')) {
    if ($install.Contains($banned)) { throw "В установщике осталось лишнее: $banned" }
}
if (-not $install.Contains("Пароль: `$password")) { throw 'В установщике нет текста с паролем.' }

$stage = 'C:\TuskSupportBuild\worker'
$sedPath = 'C:\TuskSupportBuild\worker.sed'
$worker = 'C:\TuskSupportBuild\Tusk-Support-Worker.exe'
if (Test-Path -LiteralPath 'C:\TuskSupportBuild') {
    Remove-Item -LiteralPath 'C:\TuskSupportBuild' -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -LiteralPath $Vendor -Destination (Join-Path $stage 'rustdesk-setup.exe')
$utf8bom = New-Object System.Text.UTF8Encoding $true
[System.IO.File]::WriteAllText((Join-Path $stage 'install.ps1'), $install, $utf8bom)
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

$uiExe = Find-UiSetupExe
if (-not $uiExe) {
    $uiBuild = Join-Path $Root 'ui\scripts\Build-TuskSupport.ps1'
    if (-not (Test-Path -LiteralPath $uiBuild)) {
        throw "Нет исходников окна установщика: ожидался $uiBuild (ветка ui/installer должна быть в checkout)."
    }
    Write-Host 'Окно Tusk-Support-Setup.exe ещё не собрано. Запускаю client\ui\scripts\Build-TuskSupport.ps1 (нужны Node.js, Rust и MSVC/lld).'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $uiBuild
    if ($LASTEXITCODE -ne 0) {
        throw "Сборка окна установщика не прошла (код $LASTEXITCODE). Соберите вручную: powershell -NoProfile -ExecutionPolicy Bypass -File .\client\ui\scripts\Build-TuskSupport.ps1"
    }
    $uiExe = Find-UiSetupExe
}
if (-not $uiExe) {
    throw 'После сборки нет client\dist\Tusk-Support-Setup.exe. Проверьте вывод Build-TuskSupport.ps1.'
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
        'FriendlyName=Tusk Support',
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

Publish-IExpress $stage $sedPath $worker 'wscript.exe //B //Nologo launch.vbs' '0' @('launch.vbs', 'install.ps1', 'rustdesk-setup.exe')
$workerItem = Get-Item -LiteralPath $worker -ErrorAction SilentlyContinue
if (-not $workerItem -or $workerItem.Length -lt 20MB) {
    throw "IExpress не собрал $worker"
}

$outerStage = 'C:\TuskSupportBuild\outer'
$outerSed = 'C:\TuskSupportBuild\outer.sed'
$packed = 'C:\TuskSupportBuild\Tusk-Support.exe'
New-Item -ItemType Directory -Force -Path $outerStage | Out-Null
Copy-Item -LiteralPath $uiExe -Destination (Join-Path $outerStage 'Tusk-Support-Setup.exe') -Force
Copy-Item -LiteralPath $worker -Destination (Join-Path $outerStage 'Tusk-Support.exe') -Force
Publish-IExpress $outerStage $outerSed $packed 'Tusk-Support-Setup.exe' '1' @('Tusk-Support-Setup.exe', 'Tusk-Support.exe')
$built = Get-Item -LiteralPath $packed -ErrorAction SilentlyContinue
if (-not $built -or $built.Length -lt 24MB) {
    throw "IExpress не собрал окно и установщик в $packed"
}

$dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$out = Join-Path $dist 'Tusk-Support.exe'
Copy-Item -LiteralPath $packed -Destination $out -Force
Remove-Item -LiteralPath 'C:\TuskSupportBuild' -Recurse -Force
Write-Output $out
