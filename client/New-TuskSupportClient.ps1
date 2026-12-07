# Builds one Windows file a client can double-click.
# The file installs RustDesk 1.5.4, points it at this VPS, sets the ID whitelist
# and a permanent password, then shows the ID and password.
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

$Vendor = Join-Path $Root 'vendor\rustdesk-1.5.4-x86_64.exe'
$ExpectedHash = '9661A978CF138453DFFFD6DB3140FD5A8775A66C98BC676D247DB576388673E0'
if (-not (Test-Path -LiteralPath $Vendor)) {
    $url = 'https://github.com/rustdesk/rustdesk/releases/download/1.5.4/rustdesk-1.5.4-x86_64.exe'
    & curl.exe -fL --retry 3 -o $Vendor $url
    if ($LASTEXITCODE -ne 0) { throw "Не удалось скачать $url" }
}
$hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Vendor).Hash
if ($hash -ne $ExpectedHash) {
    throw "Контрольная сумма установщика не совпала с релизом 1.5.4: $hash"
}

$template = @'
$ErrorActionPreference = 'Stop'
$ServerIp = '__SERVER_IP__'
$PublicKey = '__PUBLIC_KEY__'
$EngineerId = '__ENGINEER_ID__'
$LogDir = Join-Path $env:LOCALAPPDATA 'TuskSupport'
New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$Log = Join-Path $LogDir 'install.log'
Unblock-File -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue
Get-ChildItem -LiteralPath $PSScriptRoot -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue

function Write-Log([string]$Message) {
    $line = '{0} {1}' -f (Get-Date -Format 's'), $Message
    Add-Content -LiteralPath $Log -Value $line -Encoding UTF8
}

function Write-Debug([string]$Hypothesis, [string]$Location, [string]$Message, [string]$DataJson) {
    # #region agent log
    if (-not $DataJson) { $DataJson = '{}' }
    $safeMsg = ($Message -replace '\\','\\' -replace '"','')
    $ms = [DateTimeOffset]::Now.ToUnixTimeMilliseconds()
    $payload = '{"sessionId":"24e71b","runId":"other-pc","hypothesisId":"' + $Hypothesis + '","location":"' + $Location + '","message":"' + $safeMsg + '","data":' + $DataJson + ',"timestamp":' + $ms + '}'
    foreach ($p in @('C:\Users\Public\TuskSupport\debug-24e71b.log','C:\Users\Кирилл Ли\.cursor\debug-24e71b.log')) {
        try {
            $dir = Split-Path -Parent $p
            if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
            Add-Content -LiteralPath $p -Value $payload -Encoding ASCII
        } catch {}
    }
    # #endregion
}

function Show-Note([string]$Text, [int]$Seconds = 30) {
    try {
        Add-Type -AssemblyName System.Windows.Forms
        $form = New-Object System.Windows.Forms.Form
        $form.Text = 'Доступ для ТАСК'
        $form.StartPosition = 'CenterScreen'
        $form.TopMost = $true
        $form.Width = 520
        $form.Height = 320
        $form.FormBorderStyle = 'FixedDialog'
        $form.MaximizeBox = $false
        $form.MinimizeBox = $false
        $box = New-Object System.Windows.Forms.TextBox
        $box.Multiline = $true
        $box.ReadOnly = $true
        $box.WordWrap = $true
        $box.ScrollBars = 'Vertical'
        $box.SetBounds(12, 12, 480, 210)
        $box.Text = $Text
        $ok = New-Object System.Windows.Forms.Button
        $ok.Text = 'OK'
        $ok.SetBounds(200, 232, 100, 32)
        $ok.Add_Click({ $form.Close() })
        $form.Controls.Add($box)
        $form.Controls.Add($ok)
        $form.AcceptButton = $ok
        $timer = New-Object System.Windows.Forms.Timer
        $timer.Interval = [Math]::Max(1, $Seconds) * 1000
        $timer.Add_Tick({ $form.Close() })
        $form.Add_Shown({ $timer.Start(); $form.Activate() })
        [void]$form.ShowDialog()
        $timer.Stop()
        $timer.Dispose()
        $form.Dispose()
    } catch {
        Write-Log ('note-failed ' + $_.Exception.Message)
        # #region agent log
        $noteErr = ($_.Exception.Message -replace '"','')
        Write-Debug 'B' 'install.ps1:note-fail' 'note failed' ('{"error":"' + $noteErr + '"}')
        # #endregion
    }
}

$PasswordAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'

function Write-ProgressFile([string]$Json) {
    $path = Join-Path $LogDir 'progress.json'
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $Json, $utf8)
}

function Write-Stage([int]$Index, [string]$Id, [string]$Label) {
    $json = '{"index":' + $Index + ',"total":6,"id":"' + $Id + '","label":"' + $Label + '"}'
    Write-ProgressFile $json
    Write-Log ('progress ' + $Id)
}

function Write-StageError([int]$Index, [string]$Detail) {
    $safe = ([string]$Detail).Replace('\', '\\').Replace('"', '').Replace("`r", ' ').Replace("`n", ' ')
    $json = '{"index":' + $Index + ',"total":6,"id":"error","label":"Не вышло","detail":"' + $safe + '"}'
    Write-ProgressFile $json
    Write-Log ('progress error ' + $Detail)
}

function Write-ResultFile([string]$IdValue, [string]$PasswordValue) {
    $safeId = ([string]$IdValue).Replace('\', '\\').Replace('"', '')
    $safePw = ([string]$PasswordValue).Replace('\', '\\').Replace('"', '')
    $json = '{"id":"' + $safeId + '","password":"' + $safePw + '"}'
    $path = Join-Path $LogDir 'result.json'
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $json, $utf8)
}

function Get-SavedPassword {
    $resultPath = Join-Path $LogDir 'result.json'
    $desktopPath = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Доступ для ТАСК.txt'
    foreach ($candidate in @($resultPath, $desktopPath)) {
        if (-not (Test-Path -LiteralPath $candidate)) { continue }
        try {
            $raw = [System.IO.File]::ReadAllText($candidate)
        } catch {
            continue
        }
        $match = [regex]::Match($raw, '"password"\s*:\s*"([' + $PasswordAlphabet + ']{16})"')
        if (-not $match.Success) {
            $match = [regex]::Match($raw, 'Пароль:\s*([' + $PasswordAlphabet + ']{16})')
        }
        if ($match.Success) { return $match.Groups[1].Value }
    }
    return ''
}

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
# #region agent log
Write-Debug 'E' 'install.ps1:admin' 'admin check' ('{"isAdmin":' + $(if ($isAdmin) { 'true' } else { 'false' }) + '}')
# #endregion
if (-not $isAdmin) {
    Write-Stage 1 'rights' 'Права администратора'
    $runDir = 'C:\Users\Public\TuskSupport\run'
    New-Item -ItemType Directory -Force -Path $runDir | Out-Null
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $runDir 'install.ps1') -Force
    $setupSrc = Join-Path $PSScriptRoot 'rustdesk-setup.exe'
    if (-not (Test-Path -LiteralPath $setupSrc)) {
        Write-StageError 1 'Не найден установщик рядом со скриптом.'
        Show-Note 'Не найден установщик рядом со скриптом.'
        exit 1
    }
    Copy-Item -LiteralPath $setupSrc -Destination (Join-Path $runDir 'rustdesk-setup.exe') -Force
    $go = Join-Path $runDir 'go.cmd'
    # Public path has no spaces. RunAs does not quote arguments, so elevation starts from go.cmd.
    Set-Content -LiteralPath $go -Encoding ASCII -Value "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File `"%~dp0install.ps1`"`r`n"
    Unblock-File -LiteralPath (Join-Path $runDir 'install.ps1') -ErrorAction SilentlyContinue
    Unblock-File -LiteralPath (Join-Path $runDir 'rustdesk-setup.exe') -ErrorAction SilentlyContinue
    Unblock-File -LiteralPath $go -ErrorAction SilentlyContinue
    Write-Log 'relaunch'
    try {
        Start-Process -FilePath $go -Verb RunAs | Out-Null
    } catch {
        Write-Log ('relaunch-failed ' + $_.Exception.Message)
        # #region agent log
        $relaunchErr = ($_.Exception.Message -replace '"','')
        Write-Debug 'E' 'install.ps1:relaunch' 'relaunch failed' ('{"error":"' + $relaunchErr + '"}')
        # #endregion
        Write-StageError 1 'Запрос администратора отменён. Установка не началась.'
        Show-Note 'Запрос администратора отменён. Установка не началась.'
        exit 1
    }
    # #region agent log
    Write-Debug 'E' 'install.ps1:relaunch' 'relaunch started' '{}'
    # #endregion
    exit 0
}

try { $Host.UI.RawUI.WindowTitle = 'Доступ для ТАСК' } catch {}
Write-Log 'start'
Write-Host 'Установка удалённого доступа для ТАСК. Не закрывайте это окно.'
$svcAtStart = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
$svcAtStartText = if ($svcAtStart) { [string]$svcAtStart.Status } else { 'missing' }
# #region agent log
Write-Debug 'B' 'install.ps1:start' 'elevated start' ('{"target":' + $(if (Test-Path -LiteralPath (Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe')) { 'true' } else { 'false' }) + ',"service":"' + $svcAtStartText + '"}')
# #endregion
Write-Stage 1 'rights' 'Права администратора'
# Старое окно «Установка началась» блокировало скрипт до нажатия OK. Дальше идём сразу.
# #region agent log
Write-Debug 'B' 'install.ps1:note' 'start note returned' '{}'
# #endregion
Write-Stage 2 'install' 'Установка RustDesk'
$setup = Join-Path $PSScriptRoot 'rustdesk-setup.exe'
$target = Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe'
if (-not (Test-Path -LiteralPath $setup)) {
    Write-StageError 2 "Не найден установщик. Лог: $Log"
    Show-Note "Не найден установщик. Лог: $Log"
    exit 1
}
if (-not (Test-Path -LiteralPath $target)) {
    Write-Log 'silent-install'
    $proc = Start-Process -FilePath $setup -ArgumentList '--silent-install' -Wait -PassThru
    Write-Log ("silent-install exit " + $proc.ExitCode)
    $deadline = (Get-Date).AddSeconds(90)
    while (-not (Test-Path -LiteralPath $target) -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 1
    }
}
if (-not (Test-Path -LiteralPath $target)) {
    Write-StageError 2 "RustDesk не установился. Лог: $Log"
    Show-Note "RustDesk не установился. Лог: $Log"
    exit 1
}

Write-Stage 3 'service' 'Служба'
Write-Log 'install-service'
$svcBefore = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
$svcBeforeText = if ($svcBefore) { [string]$svcBefore.Status } else { 'missing' }
# #region agent log
Write-Debug 'A' 'install.ps1:svc-before' 'before install-service' ('{"service":"' + $svcBeforeText + '"}')
# #endregion
$installServiceWatch = [Diagnostics.Stopwatch]::StartNew()
if ($svcBefore -and $svcBefore.Status -eq 'Running') {
    # Служба уже работает: --install-service на свежей установке может не вернуться никогда.
    Write-Log 'service-already-running'
} else {
    $proc = Start-Process -FilePath $target -ArgumentList '--install-service' -PassThru
    $deadline = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $deadline) {
        try { $proc.Refresh() } catch {}
        if ($proc.HasExited) { break }
        Start-Sleep -Milliseconds 400
    }
    try { $proc.Refresh() } catch {}
    if (-not $proc.HasExited) {
        Write-Log 'install-service-timeout'
        try { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue } catch {}
    } else {
        Write-Log ("install-service exit " + $proc.ExitCode)
    }
}
$installServiceWatch.Stop()
# #region agent log
Write-Debug 'A' 'install.ps1:svc-after' 'install-service returned' ('{"elapsedMs":' + [int]$installServiceWatch.ElapsedMilliseconds + '}')
# #endregion
$svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
if (-not $svc -or $svc.Status -ne 'Running') {
    Write-Log 'start-service'
    $deadline = (Get-Date).AddSeconds(40)
    do {
        $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') { break }
        if ($svc) { Start-Service -Name RustDesk -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 1
    } while ((Get-Date) -lt $deadline)
}
$svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
if (-not $svc -or $svc.Status -ne 'Running') {
    Write-StageError 3 "Служба RustDesk не запустилась. Лог: $Log"
    Show-Note "Служба RustDesk не запустилась. Лог: $Log"
    exit 1
}
Write-Log ("service " + $svc.Status)
# #region agent log
Write-Debug 'C' 'install.ps1:svc-state' 'service loop done' ('{"service":"' + [string]$svc.Status + '"}')
# #endregion

function Invoke-Rd([string[]]$ArgList) {
    $shown = @($ArgList)
    if ($shown.Count -ge 2 -and $shown[0] -eq '--password') { $shown[1] = '***' }
    $out = (& $target @ArgList 2>&1 | Out-String).Trim()
    Write-Log ('rd ' + ($shown -join ' ') + ' => ' + $out)
    return $out
}

function Set-RdOption([string]$Name, [string]$Value) {
    for ($i = 0; $i -lt 15; $i++) {
        Invoke-Rd @('--option', $Name, $Value) | Out-Null
        Start-Sleep -Milliseconds 400
        $got = (Invoke-Rd @('--option', $Name)).Trim()
        if ($got -eq $Value) { return }
    }
    throw "Не удалось записать настройку $Name"
}

Write-Stage 4 'options' 'Сервер и белый список'
try {
    Set-RdOption 'custom-rendezvous-server' $ServerIp
    Set-RdOption 'relay-server' $ServerIp
    Set-RdOption 'key' $PublicKey
    Set-RdOption 'id-whitelist' $EngineerId
    Set-RdOption 'approve-mode' 'password'
    Set-RdOption 'verification-method' 'use-permanent-password'
} catch {
    Write-Log $_.Exception.Message
    Write-StageError 4 ("Настройка не завершилась. " + $_.Exception.Message)
    Show-Note ("Настройка не завершилась. " + $_.Exception.Message + " Лог: $Log")
    exit 1
}

Write-Stage 5 'password' 'Пароль'
$marker = Join-Path $LogDir 'password-set'
$password = ''
$passwordLine = 'Пароль не менялся. Используйте тот, что уже отправляли в ТАСК.'
if (-not (Test-Path -LiteralPath $marker)) {
    $alphabet = $PasswordAlphabet.ToCharArray()
    $draw = New-Object byte[] 16
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    $rng.GetBytes($draw)
    $chars = foreach ($b in $draw) { $alphabet[$b % $alphabet.Length] }
    $password = -join $chars
    $pwOut = Invoke-Rd @('--password', $password)
    if ($pwOut -notmatch 'Done') {
        Write-StageError 5 "Постоянный пароль не установился: $pwOut"
        Show-Note "Постоянный пароль не установился: $pwOut. Лог: $Log"
        exit 1
    }
    Set-Content -LiteralPath $marker -Value 'set' -Encoding ASCII
    $passwordLine = "Пароль: $password"
    Write-ResultFile '' $password
    Write-Log 'password-generated'
} else {
    $password = Get-SavedPassword
    if ($password -match ('^[' + $PasswordAlphabet + ']{16}$')) {
        $passwordLine = "Пароль: $password"
        Write-ResultFile '' $password
        Write-Log 'password-recovered'
    } else {
        $password = ''
        Write-Log 'password-unknown'
    }
}

$id = ''
for ($i = 0; $i -lt 15; $i++) {
    $id = (Invoke-Rd @('--get-id')).Trim()
    if ($id -match '^[0-9A-Za-z]+$') { break }
    Start-Sleep -Seconds 1
}
if ($id -notmatch '^[0-9A-Za-z]+$') {
    Write-StageError 5 "ID не получен. Лог: $Log"
    Show-Note "ID не получен. Лог: $Log"
    exit 1
}

$expect = @{
    'custom-rendezvous-server' = $ServerIp
    'relay-server' = $ServerIp
    'key' = $PublicKey
    'id-whitelist' = $EngineerId
    'approve-mode' = 'password'
    'verification-method' = 'use-permanent-password'
}
try {
    foreach ($name in @('custom-rendezvous-server','relay-server','key','id-whitelist','approve-mode','verification-method')) {
        $val = (Invoke-Rd @('--option', $name)).Trim()
        if ($val -ne $expect[$name]) {
            throw "Проверка $name вернула [$val]"
        }
    }
} catch {
    Write-Log $_.Exception.Message
    Write-StageError 4 ("Настройка не завершилась. " + $_.Exception.Message)
    Show-Note ("Настройка не завершилась. " + $_.Exception.Message + " Лог: $Log")
    exit 1
}

$text = @"
Удалённый доступ для ТАСК включён.

ID: $id
$passwordLine

Отправьте эти данные нам. Другие настройки не нужны.
"@
$desktop = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Доступ для ТАСК.txt'
Set-Content -LiteralPath $desktop -Value $text -Encoding UTF8
Write-ResultFile $id $password
Write-Stage 6 'done' 'Готово'
Write-Log 'ok'
$passwordFresh = $passwordLine.StartsWith('Пароль:')
# #region agent log
Write-Debug 'D' 'install.ps1:result' 'reached result window' ('{"idOk":' + $(if ($id -match '^[0-9A-Za-z]+$') { 'true' } else { 'false' }) + ',"passwordFresh":' + $(if ($passwordFresh) { 'true' } else { 'false' }) + '}')
# #endregion
Show-Note $text 60
'@

$install = $template.Replace('__SERVER_IP__', $ServerIp).Replace('__PUBLIC_KEY__', $PublicKey).Replace('__ENGINEER_ID__', $EngineerId)
if ($install.Contains('__SERVER_IP__') -or $install.Contains('__PUBLIC_KEY__') -or $install.Contains('__ENGINEER_ID__')) {
    throw 'В установщике остались пустые поля.'
}

$stage = 'C:\TuskSupportBuild\stage'
$sedPath = 'C:\TuskSupportBuild\tusk.sed'
$packed = 'C:\TuskSupportBuild\Tusk-Support.exe'
if (Test-Path -LiteralPath 'C:\TuskSupportBuild') {
    Remove-Item -LiteralPath 'C:\TuskSupportBuild' -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $stage | Out-Null
Copy-Item -LiteralPath $Vendor -Destination (Join-Path $stage 'rustdesk-setup.exe')
$utf8bom = New-Object System.Text.UTF8Encoding $true
[System.IO.File]::WriteAllText((Join-Path $stage 'install.ps1'), $install, $utf8bom)
$cmd = "@echo off`r`ncd /d `"%~dp0`"`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File `"%~dp0install.ps1`"`r`n"
[System.IO.File]::WriteAllText((Join-Path $stage 'install.cmd'), $cmd, [System.Text.Encoding]::ASCII)

$sed = @"
[Version]
Class=IEXPRESS
SEDVersion=3
[Options]
PackagePurpose=InstallApp
ShowInstallProgramWindow=1
HideExtractAnimation=1
UseLongFileName=1
InsideCompressed=0
CAB_FixedSize=0
CAB_ResvCodeSigning=0
RebootMode=N
InstallPrompt=
DisplayLicense=
FinishMessage=
TargetName=$packed
FriendlyName=Tusk Support
AppLaunched=cmd.exe /c install.cmd
PostInstallCmd=<None>
AdminQuietInstCmd=
UserQuietInstCmd=
SourceFiles=SourceFiles
[SourceFiles]
SourceFiles0=$stage
[SourceFiles0]
%FILE0%=
%FILE1%=
%FILE2%=
[Strings]
FILE0="install.cmd"
FILE1="install.ps1"
FILE2="rustdesk-setup.exe"
"@
[System.IO.File]::WriteAllText($sedPath, $sed, [System.Text.Encoding]::ASCII)

$iexpress = Join-Path $env:SystemRoot 'System32\iexpress.exe'
# IExpress often returns a non-zero code after a successful build.
& $iexpress /N /Q $sedPath | Out-Null
$built = Get-Item -LiteralPath $packed -ErrorAction SilentlyContinue
if (-not $built -or $built.Length -lt 20MB) {
    throw "IExpress не собрал $packed"
}

$dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $dist | Out-Null
$out = Join-Path $dist 'Tusk-Support.exe'
Copy-Item -LiteralPath $packed -Destination $out -Force
Remove-Item -LiteralPath 'C:\TuskSupportBuild' -Recurse -Force
Write-Output $out
