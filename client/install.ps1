# Runs from Tuskdesk.exe / Tuskdesk-engineer.exe (offline IExpress wrapper).
# Server, key, role, language, and (customer) engineer ID are filled in at pack time.
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

$ServerIp = '__SERVER_IP__'
$PublicKey = '__PUBLIC_KEY__'
$EngineerId = '__ENGINEER_ID__'
$ProductName = 'Tuskdesk'
$ProductVersion = [version]'0.3.1'
$UpstreamVersion = [version]'1.5.4'
$ServiceName = 'Tuskdesk'
$DataDir = 'C:\ProgramData\Tuskdesk'
$PasswordAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'
$LockFileName = 'tuskdesk-lock.json'
$UiLanguage = '__LANGUAGE__'
$ClientRole = '__CLIENT_ROLE__'

function Resolve-UiLanguage([string]$Raw) {
    $v = ([string]$Raw).Trim().ToLowerInvariant()
    if ($v -eq 'en') { return 'en' }
    return 'ru'
}

function Resolve-ClientRole([string]$Raw) {
    $v = ([string]$Raw).Trim().ToLowerInvariant()
    if ($v -eq 'engineer') { return 'engineer' }
    return 'customer'
}
# RustDesk id-whitelist: one or more IDs, comma-separated (spaces around commas OK).
# Returns canonical "id1,id2" (no spaces). Empty raw -> ''. Invalid token throws.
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
            throw ("EngineerId: each ID must be 6-32 alphanumeric chars, no '*'. Bad token: '{0}' (raw: '{1}')." -f $id, $text)
        }
        if ($seen.ContainsKey($id)) { continue }
        $seen[$id] = $true
        [void]$ids.Add($id)
    }
    if ($ids.Count -eq 0) {
        throw ("EngineerId: no IDs after comma-split. Raw: '{0}'." -f $text)
    }
    return ($ids -join ',')
}

function Get-UiStrings([string]$Lang) {
    if ($Lang -eq 'en') {
        return @{
            ErrorLabel = 'Failed'
            PasswordCreateFailed = 'Could not create a password.'
            ProductNotFound = 'Tuskdesk was not found.'
            OptionWriteFailed = 'Could not save setting {0}'
            ServiceStarting = 'Starting the {0} service.'
            ServiceStartFailed = 'The {0} service did not start.'
            LockMissing = 'Missing {0} next to the script.'
            LockNoExe = 'Tuskdesk.exe was not found after install - nowhere to place the lock file.'
            Installing = 'Installing {0} {1}.'
            MsiConflict = 'An MSI install was detected. This package installs Tuskdesk from EXE and does not replace MSI.'
            InstallFailedDetail = 'Tuskdesk {0} did not install. {1}'
            InstallFailed = 'Tuskdesk {0} did not install.'
            IdRestoreFailed = 'After the update the ID changed and could not be restored.'
            SettingsMissing = 'Tuskdesk settings file was not found.'
            PasswordFieldMissing = 'Tuskdesk settings have no password field.'
            PasswordNotStored = 'The service did not keep the permanent password.'
            OptionAssertFailed = 'Check for {0} did not match.'
            StageRights = 'Administrator rights'
            StageInstall = 'Installing Tuskdesk'
            StageService = 'Service'
            StageOptions = 'Server and allow list'
            StageOptionsEngineer = 'Server'
            StagePassword = 'Password'
            StageActivation = 'Activation'
            StageDone = 'Done'
            ActivationMissing = 'Enter the one-time activation code from Tusk Support. The code is not stored in this installer.'
            ActivationFailed = 'Activation failed. The installation is on disk, but this computer is not admitted to the server yet.'
            ResultEngineerAlready = "Tuskdesk {0} is already installed - this is the current version.`r`n`r`nServer lock was updated. No site ID/password card and no allow list."
            ResultEngineerFresh = "Tuskdesk {0} is ready for the engineer.`r`n`r`nRendezvous is locked to the Tusk Support server. No site ID/password card and no allow list."
            SetupMissing = 'Tuskdesk setup EXE is missing next to the script.'
            CheckingProduct = 'Checking the installed product.'
            StockRustDeskBeside = 'Stock RustDesk is already installed. Leaving it in place and installing Tuskdesk beside it.'
            UnexpectedProduct = 'Unexpected product in the Tuskdesk folder: {0}'
            RegistryOrphan = 'Registry lists Tuskdesk, but the program file is missing. Remove leftovers and run the installer again.'
            VersionUnreadable = 'Tuskdesk is installed, but the version could not be read. Install stopped with no changes.'
            NewerInstalled = 'Tuskdesk {0} is already installed, but this package is {1}. This file will not downgrade.'
            AlreadyCurrent = 'Tuskdesk {0} is already current. Program files are not reinstalled.'
            UnexpectedDecision = 'Unexpected version decision: {0}'
            WritingOptions = 'Writing server and allow list.'
            WritingOptionsEngineer = 'Writing locked server settings.'
            RequestingId = 'Requesting ID.'
            IdNotReceived = 'ID was not received.'
            IdentityMismatch = 'The live Tuskdesk ID did not match the ID shown after install.'
            WritingPassword = 'Writing the permanent password into the service.'
            ResultAlready = "Tuskdesk {0} is already installed - this is the current version.`r`n`r`nID: {1}`r`nPassword: {2}`r`n`r`nServer and allow list were updated. The program did not need reinstalling."
            ResultFresh = "Remote access for Tusk Support is enabled (Tuskdesk {0}).`r`n`r`nID: {1}`r`nPassword: {2}`r`n`r`nSend these details to us. No other settings are required."
            DesktopFile = 'Tusk Support Access.txt'
            WindowTitle = 'Tusk Support Access'
            WindowTitleEngineer = 'Tuskdesk engineer'
            Preparing = 'Preparing'
            InstallFailedUi = "Install did not finish.`r`n`r`n{0}`r`n`r`nThe desktop file was not updated. Run the installer again."
            SetupNotBeside = 'Setup EXE was not found next to the script.'
            LockNotBeside = '{0} was not found next to the script.'
            AdminCancelled = 'Administrator approval was cancelled. Install did not start.'
        }
    }
    return @{
        ErrorLabel = 'Не вышло'
        PasswordCreateFailed = 'Не удалось создать пароль.'
        ProductNotFound = 'Tuskdesk не найден.'
        OptionWriteFailed = 'Не удалось записать настройку {0}'
        ServiceStarting = 'Запускается служба {0}.'
        ServiceStartFailed = 'Служба {0} не запустилась.'
        LockMissing = 'Рядом со скриптом нет {0}'
        LockNoExe = 'После установки не найден Tuskdesk.exe - lock-файл некуда положить.'
        Installing = 'Устанавливается {0} {1}.'
        MsiConflict = 'Обнаружена MSI-установка. Этот файл ставит Tuskdesk из EXE и не заменяет MSI.'
        InstallFailedDetail = 'Tuskdesk {0} не установился. {1}'
        InstallFailed = 'Tuskdesk {0} не установился.'
        IdRestoreFailed = 'После обновления ID изменился, вернуть прежний не удалось.'
        SettingsMissing = 'Файл настроек Tuskdesk не найден.'
        PasswordFieldMissing = 'В настройках Tuskdesk нет поля пароля.'
        PasswordNotStored = 'Служба не сохранила постоянный пароль.'
        OptionAssertFailed = 'Проверка {0} не совпала.'
        StageRights = 'Права администратора'
        StageInstall = 'Установка Tuskdesk'
        StageService = 'Служба'
        StageOptions = 'Сервер и белый список'
        StageOptionsEngineer = 'Сервер'
        StagePassword = 'Пароль'
        StageActivation = 'Активация'
        StageDone = 'Готово'
        ActivationMissing = 'Введите одноразовый код активации от ТАСК. Код не хранится в установщике.'
        ActivationFailed = 'Активация не прошла. Программа установлена, но этот компьютер ещё не допущен к серверу.'
        ResultEngineerAlready = "Tuskdesk {0} уже установлен - это актуальная версия.`r`n`r`nLock сервера обновлён. Без карточки ID/пароля площадки и без белого списка."
        ResultEngineerFresh = "Tuskdesk {0} готов для инженера.`r`n`r`nRendezvous зафиксирован на сервер ТАСК. Без карточки ID/пароля площадки и без белого списка."
        SetupMissing = 'Рядом со скриптом нет установщика Tuskdesk.'
        CheckingProduct = 'Проверяется установленный продукт.'
        StockRustDeskBeside = 'На этом компьютере уже установлен обычный RustDesk. Оставляем его и ставим Tuskdesk рядом.'
        UnexpectedProduct = 'Найден неожиданный продукт в каталоге Tuskdesk: {0}'
        RegistryOrphan = 'В реестре есть Tuskdesk, но файл программы не найден. Удалите остатки установки и запустите установщик снова.'
        VersionUnreadable = 'Установлен Tuskdesk, но версию прочитать нельзя. Установка остановлена без изменений.'
        NewerInstalled = 'Уже установлен Tuskdesk {0}, а в пакете {1}. Откат на более старую версию этим файлом не делается.'
        AlreadyCurrent = 'Уже стоит Tuskdesk {0} - актуальная версия. Файлы программы не переустанавливаем.'
        UnexpectedDecision = 'Неожиданное решение по версии: {0}'
        WritingOptions = 'Записываются сервер и белый список.'
        WritingOptionsEngineer = 'Записывается lock сервера.'
        RequestingId = 'Запрашивается ID.'
        IdNotReceived = 'ID не получен.'
        IdentityMismatch = 'Живой ID Tuskdesk не совпал с ID, показанным после установки.'
        WritingPassword = 'Записывается постоянный пароль в службу.'
        ResultAlready = "Tuskdesk {0} уже установлен - это актуальная версия.`r`n`r`nID: {1}`r`nПароль: {2}`r`n`r`nСервер и белый список обновлены. Переустанавливать программу не пришлось."
        ResultFresh = "Удалённый доступ для ТАСК включён (Tuskdesk {0}).`r`n`r`nID: {1}`r`nПароль: {2}`r`n`r`nОтправьте эти данные нам. Другие настройки не нужны."
        DesktopFile = 'Доступ для ТАСК.txt'
        WindowTitle = 'Доступ для ТАСК'
        WindowTitleEngineer = 'Tuskdesk инженер'
        Preparing = 'Подготовка'
        InstallFailedUi = "Установка не завершилась.`r`n`r`n{0}`r`n`r`nФайл на рабочем столе не обновлён. Запустите установщик ещё раз."
        SetupNotBeside = 'Не найден установщик рядом со скриптом.'
        LockNotBeside = 'Не найден {0} рядом со скриптом.'
        AdminCancelled = 'Запрос администратора отменён. Установка не началась.'
    }
}

$script:UiLang = Resolve-UiLanguage $UiLanguage
$script:ClientRole = Resolve-ClientRole $ClientRole
$script:IsEngineer = ($script:ClientRole -eq 'engineer')
$script:S = Get-UiStrings $script:UiLang
if ($script:IsEngineer) {
    $script:S.StageOptions = $script:S.StageOptionsEngineer
    $script:S.WritingOptions = $script:S.WritingOptionsEngineer
    $script:S.WindowTitle = $script:S.WindowTitleEngineer
}

$script:ProductExe = $null
$script:Form = $null
$script:ResultBox = $null
$script:OkButton = $null
$script:Finished = $false
$script:LogPath = $null
$script:AlreadyCurrent = $false

function Write-Log([string]$Message) {
    if (-not $script:LogPath) { return }
    $line = '{0} {1}' -f (Get-Date -Format 's'), $Message
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}

# Progress bridge path must match client/ui (Tauri) support_dir().
# Public path so elevated install.ps1 and the non-elevated Tauri window share one folder
# even when UAC elevates as a different admin account.
$UiDir = 'C:\Users\Public\Tuskdesk\ui'
$script:UiStage = 1

function Write-UiFile([string]$Name, [string]$Json) {
    New-Item -ItemType Directory -Force -Path $UiDir | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText((Join-Path $UiDir $Name), $Json, $utf8)
}

function Clear-UiResult {
    $path = Join-Path $UiDir 'result.json'
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}

function Publish-DesktopCard([string]$Text) {
    $desktopDir = [Environment]::GetFolderPath('CommonDesktopDirectory')
    if (-not $desktopDir) {
        throw ($script:S.InstallFailedUi -f 'Common desktop folder was not found.')
    }
    $primaryName = $script:S.DesktopFile
    $primary = Join-Path $desktopDir $primaryName
    $utf8bom = New-Object System.Text.UTF8Encoding $true
    [System.IO.File]::WriteAllText($primary, $Text.Trim() + "`r`n", $utf8bom)
    if (-not (Test-Path -LiteralPath $primary)) {
        throw ($script:S.InstallFailedUi -f ("Desktop file missing after write: " + $primaryName))
    }
    # Drop the other-locale leftover so EN/RU packs do not leave a stale card name.
    foreach ($other in @('Tusk Support Access.txt', 'Доступ для ТАСК.txt')) {
        if ($other -eq $primaryName) { continue }
        $leftover = Join-Path $desktopDir $other
        if (Test-Path -LiteralPath $leftover) {
            Remove-Item -LiteralPath $leftover -Force -ErrorAction SilentlyContinue
            Write-Log ('desktop-removed-leftover ' + $other)
        }
    }
    Write-Log ('desktop-card ' + $primaryName)
}

function Get-UiStageTotal {
    if ($script:IsEngineer) { return 6 }
    return 7
}

function Write-UiStage([int]$Index, [string]$Id, [string]$Label) {
    $script:UiStage = $Index
    $total = Get-UiStageTotal
    $json = '{"index":' + $Index + ',"total":' + $total + ',"id":"' + $Id + '","label":"' + $Label + '"}'
    Write-UiFile 'progress.json' $json
    Write-Log ('progress ' + $Id)
}

function Write-UiError([string]$Detail) {
    $safe = ([string]$Detail).Replace('\', '\\').Replace('"', '').Replace("`r", ' ').Replace("`n", ' ')
    $index = $script:UiStage
    if (-not $index) { $index = 1 }
    $total = Get-UiStageTotal
    $json = '{"index":' + $index + ',"total":' + $total + ',"id":"error","label":"' + $script:S.ErrorLabel + '","detail":"' + $safe + '"}'
    try { Write-UiFile 'progress.json' $json } catch {}
    Write-Log ('progress error ' + $Detail)
}

function Write-UiResult([string]$IdValue, [string]$PasswordValue, [string]$RoleValue = 'customer') {
    $safeId = ([string]$IdValue).Replace('\', '\\').Replace('"', '')
    $safePw = ([string]$PasswordValue).Replace('\', '\\').Replace('"', '')
    $safeRole = ([string]$RoleValue).Replace('\', '\\').Replace('"', '')
    if (-not $safeRole) { $safeRole = 'customer' }
    $writtenAt = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
    $json = '{"id":"' + $safeId + '","password":"' + $safePw + '","role":"' + $safeRole + '","written_at_ms":' + $writtenAt + '}'
    Write-UiFile 'result.json' $json
    # Read back so "done" is never published without a result the Tauri window can parse.
    $path = Join-Path $UiDir 'result.json'
    $raw = [System.IO.File]::ReadAllText($path)
    if ($script:IsEngineer) {
        if ($raw -notmatch '"role"\s*:\s*"engineer"') { throw 'result.json missing engineer role after write.' }
    } else {
        if ($raw -notmatch ('"id"\s*:\s*"' + [regex]::Escape($safeId) + '"')) { throw 'result.json missing id after write.' }
        if ($raw -notmatch '"password"\s*:\s*"') { throw 'result.json missing password after write.' }
    }
}

function Pump-Ui {
    if ($script:Form) {
        [System.Windows.Forms.Application]::DoEvents()
    }
}

function Set-Status([string]$Text) {
    Write-Log $Text
    if ($script:Subtitle) { $script:Subtitle.Text = $Text }
    Pump-Ui
}

function Set-Stage([int]$Index) {
    if (-not $script:StageLabels) { return }
    for ($i = 0; $i -lt $script:StageLabels.Count; $i++) {
        $label = $script:StageLabels[$i]
        $mark = $script:StageMarks[$i]
        if ($i -lt $Index) {
            $mark.Text = 'v'
            $mark.ForeColor = [System.Drawing.Color]::FromArgb(27, 122, 78)
            $label.ForeColor = [System.Drawing.Color]::FromArgb(90, 104, 116)
            $label.Font = $script:StageFont
        } elseif ($i -eq $Index) {
            $mark.Text = [string]($i + 1)
            $mark.ForeColor = [System.Drawing.Color]::FromArgb(15, 76, 129)
            $label.ForeColor = [System.Drawing.Color]::FromArgb(18, 38, 58)
            $label.Font = $script:StageFontBold
        } else {
            $mark.Text = [string]($i + 1)
            $mark.ForeColor = [System.Drawing.Color]::FromArgb(176, 184, 192)
            $label.ForeColor = [System.Drawing.Color]::FromArgb(150, 158, 166)
            $label.Font = $script:StageFont
        }
    }
    Pump-Ui
}

function Convert-ProductVersion([string]$Raw) {
    if ($Raw -match '^(\d+)\.(\d+)\.(\d+)') {
        return [version]('{0}.{1}.{2}' -f $Matches[1], $Matches[2], $Matches[3])
    }
    return $null
}

function Get-ExeProductInfo([string]$Path) {
    $info = @{
        Path = $Path
        Exists = $false
        ProductName = ''
        Version = $null
        RawVersion = ''
    }
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $info }
    $info.Exists = $true
    try {
        $fvi = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $info.ProductName = ([string]$fvi.ProductName).Trim()
        $raw = [string]$fvi.ProductVersion
        if (-not $raw) { $raw = [string]$fvi.FileVersion }
        $info.RawVersion = $raw
        $info.Version = Convert-ProductVersion $raw
    } catch {
        return $info
    }
    return $info
}

function Resolve-ProductExe([string]$AppDirName, [string]$ExeName) {
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $root) { continue }
        $candidate = Join-Path $root ($AppDirName + '\' + $ExeName)
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return (Join-Path $env:ProgramFiles ($AppDirName + '\' + $ExeName))
}

function Resolve-TuskdeskExe { return Resolve-ProductExe 'Tuskdesk' 'Tuskdesk.exe' }
function Resolve-StockRustDeskExe {
    # Official installs rename Flutter rustdesk.exe → RustDesk.exe; accept either.
    foreach ($name in @('RustDesk.exe', 'rustdesk.exe')) {
        $candidate = Resolve-ProductExe 'RustDesk' $name
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return Resolve-ProductExe 'RustDesk' 'RustDesk.exe'
}

function Get-UninstallProductName([string]$KeyName) {
    $paths = @(
        "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$KeyName",
        "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\$KeyName"
    )
    foreach ($path in $paths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try {
            $dn = (Get-ItemProperty -LiteralPath $path -ErrorAction Stop).DisplayName
            if ($dn) { return ([string]$dn).Trim() }
        } catch { }
    }
    return ''
}

function Get-UninstallDisplayVersion([string]$KeyName) {
    $paths = @(
        "HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\$KeyName",
        "HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\$KeyName"
    )
    foreach ($path in $paths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        try {
            $raw = (Get-ItemProperty -LiteralPath $path -ErrorAction Stop).DisplayVersion
            $ver = Convert-ProductVersion ([string]$raw)
            if ($ver) { return $ver }
        } catch { }
    }
    return $null
}

function Select-TuskdeskProductVersion([string]$ExeProductName, $ExeVersion, $RegVersion) {
    # Prefer uninstall DisplayVersion when Flutter runner still reports RustDesk/1.5.4.
    $exeLooksTusk = ($ExeProductName -match '(?i)^Tuskdesk$')
    if ($exeLooksTusk -and $ExeVersion -and $ExeVersion -lt [version]'1.5.0') {
        if ($RegVersion) { return $RegVersion }
        return $ExeVersion
    }
    if ($RegVersion) { return $RegVersion }
    return $null
}

function Enrich-TuskdeskExeInfo($Info) {
    # Flutter runner EXE may still report ProductName=RustDesk / upstream FileVersion
    # even when install path + uninstall key are Tuskdesk. Prefer registry identity.
    # Anything under Program Files\Tuskdesk is our product path — never stock RustDesk.
    if (-not $Info -or -not $Info.Exists) { return $Info }
    $regVer = Get-UninstallDisplayVersion 'Tuskdesk'
    $chosen = Select-TuskdeskProductVersion $Info.ProductName $Info.Version $regVer
    $Info.ProductName = 'Tuskdesk'
    $Info.Version = $chosen
    $Info.RawVersion = if ($chosen) { [string]$chosen } else { '' }
    return $Info
}

function Test-TuskdeskBinaryReady($Info) {
    if (-not $Info -or -not $Info.Exists) { return $false }
    $Info = Enrich-TuskdeskExeInfo $Info
    if ($Info.ProductName -notmatch '(?i)^Tuskdesk$') { return $false }
    if (-not $Info.Version -or $Info.Version -lt $ProductVersion) { return $false }
    return $true
}

function Get-InstalledProductKind {
    # Stock RustDesk lives under Program Files\RustDesk\rustdesk.exe.
    # Our product lives under Program Files\Tuskdesk\Tuskdesk.exe.
    # Do NOT treat Flutter FileVersionInfo ProductName=RustDesk in the Tuskdesk
    # folder as stock RustDesk — that false stop blocked LI reinstalls.
    $tusk = Enrich-TuskdeskExeInfo (Get-ExeProductInfo (Resolve-TuskdeskExe))
    if ($tusk.Exists) {
        if ($null -eq $tusk.Version) { return @{ Kind = 'tuskdesk-unknown'; Info = $tusk } }
        return @{ Kind = 'tuskdesk'; Info = $tusk }
    }
    $stock = Get-ExeProductInfo (Resolve-StockRustDeskExe)
    if ($stock.Exists) {
        $name = $stock.ProductName
        if (-not $name) { $name = Get-UninstallProductName 'RustDesk' }
        if ($name -match '(?i)^Tuskdesk$') {
            $stock.ProductName = 'Tuskdesk'
            return @{ Kind = 'tuskdesk'; Info = $stock }
        }
        return @{ Kind = 'rustdesk'; Info = $stock }
    }
    $regTusk = Get-UninstallProductName 'Tuskdesk'
    if ($regTusk -match '(?i)^Tuskdesk$') {
        return @{ Kind = 'tuskdesk-missing-exe'; Info = $null }
    }
    $regStock = Get-UninstallProductName 'RustDesk'
    if ($regStock -match '(?i)RustDesk') {
        return @{ Kind = 'rustdesk'; Info = $null }
    }
    return @{ Kind = 'none'; Info = $null }
}

function Get-TuskdeskVersionDecision($Installed) {
    # Returns: install | upgrade | same | newer | unreadable
    if ($null -eq $Installed) { return 'unreadable' }
    if ($Installed -eq $ProductVersion) { return 'same' }
    if ($Installed -lt $ProductVersion) { return 'upgrade' }
    if ($Installed -gt $ProductVersion) { return 'newer' }
    return 'unreadable'
}

function Test-PasswordShape([string]$Value) {
    return $Value.Length -eq 16 -and $Value -match ('^[' + $PasswordAlphabet + ']+$')
}

function New-Password {
    $alphabet = $PasswordAlphabet.ToCharArray()
    $span = [int]([math]::Floor(256 / $alphabet.Length) * $alphabet.Length)
    $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $chars = New-Object char[] 16
        $got = 0
        $buf = New-Object byte[] 64
        while ($got -lt 16) {
            $rng.GetBytes($buf)
            foreach ($b in $buf) {
                if ($b -ge $span) { continue }
                $chars[$got] = $alphabet[$b % $alphabet.Length]
                $got++
                if ($got -ge 16) { break }
            }
        }
        return -join $chars
    } finally {
        $rng.Dispose()
    }
}

function Set-AdminOnlyAcl([string]$LiteralPath) {
    $item = Get-Item -LiteralPath $LiteralPath
    if ($item.PSIsContainer) {
        $acl = New-Object System.Security.AccessControl.DirectorySecurity
        $inherits = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    } else {
        $acl = New-Object System.Security.AccessControl.FileSecurity
        $inherits = [System.Security.AccessControl.InheritanceFlags]::None
    }
    $propagation = [System.Security.AccessControl.PropagationFlags]::None
    $acl.SetAccessRuleProtection($true, $false)
    foreach ($sid in @('S-1-5-32-544', 'S-1-5-18')) {
        $account = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            $account, 'FullControl', $inherits, $propagation, 'Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $LiteralPath -AclObject $acl
}

function Get-InstallKeyIcaclsGrantArgs {
    # Users may read the install key so an unelevated GUI can complete the
    # handshake. Users must not get write/modify/full. LocalService stays readable
    # for the service. Inheritance stays off so password.txt is not opened up.
    return @(
        '/inheritance:r',
        '/grant:r', '*S-1-5-18:(F)',
        '/grant:r', '*S-1-5-32-544:(F)',
        '/grant:r', '*S-1-5-19:(R)',
        '/grant:r', '*S-1-5-32-545:(R)'
    )
}

function Set-DataDirAcl([string]$LiteralPath) {
    # Directory: SYSTEM/Administrators full; Users and LocalService traverse/list.
    # Inheritance stays off. password.txt keeps a separate admin-only ACL.
    $acl = New-Object System.Security.AccessControl.DirectorySecurity
    $acl.SetAccessRuleProtection($true, $false)
    $inherit = [System.Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit'
    $none = [System.Security.AccessControl.InheritanceFlags]::None
    $propagation = [System.Security.AccessControl.PropagationFlags]::None
    foreach ($sid in @('S-1-5-32-544', 'S-1-5-18')) {
        $account = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            $account, 'FullControl', $inherit, $propagation, 'Allow')
        $acl.AddAccessRule($rule)
    }
    foreach ($sid in @('S-1-5-32-545', 'S-1-5-19')) {
        $account = New-Object System.Security.Principal.SecurityIdentifier $sid
        $rule = New-Object System.Security.AccessControl.FileSystemAccessRule(
            $account, 'ReadAndExecute', $none, $propagation, 'Allow')
        $acl.AddAccessRule($rule)
    }
    Set-Acl -LiteralPath $LiteralPath -AclObject $acl
}

function Protect-UserReadableFileAcl([string]$LiteralPath) {
    if (-not (Test-Path -LiteralPath $LiteralPath)) { return }
    & icacls.exe $LiteralPath /inheritance:r /grant:r '*S-1-5-18:(F)' /grant:r '*S-1-5-32-544:(F)' /grant:r '*S-1-5-32-545:(R)' | Out-Null
}

function Initialize-DataDir {
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    try { Set-DataDirAcl $DataDir } catch { Write-Log ('acl-dir ' + $_.Exception.Message) }
    $script:LogPath = Join-Path $DataDir 'install.log'
}

function Read-Record([string]$Name) {
    $path = Join-Path $DataDir $Name
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    try {
        return ([System.IO.File]::ReadAllText($path)).Trim()
    } catch {
        return ''
    }
}

function Write-Record([string]$Name, [string]$Value) {
    $path = Join-Path $DataDir $Name
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText($path, $Value, $utf8)
    try { Set-AdminOnlyAcl $path } catch { Write-Log ('acl-file ' + $_.Exception.Message) }
}

function Get-SavedPassword {
    $saved = Read-Record 'password.txt'
    if (Test-PasswordShape $saved) {
        Write-Log 'password-reused'
        return $saved
    }
    if ($saved) { Write-Log 'password-record-invalid' }
    $password = New-Password
    if (-not (Test-PasswordShape $password)) { throw $script:S.PasswordCreateFailed }
    Write-Record 'password.txt' $password
    Write-Log 'password-generated'
    return $password
}

function Wait-External([System.Diagnostics.Process]$Process, [string]$StatusText) {
    while (-not $Process.HasExited) {
        Set-Status $StatusText
        Start-Sleep -Milliseconds 400
    }
}

function ConvertTo-NativeArgumentString([string[]]$ArgList) {
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($a in @($ArgList)) {
        $v = [string]$a
        # PowerShell drops '' when calling a native EXE, so `--option id-whitelist ''`
        # becomes a query. Pass an explicit empty argv entry instead.
        if ($v -eq '') {
            [void]$parts.Add('""')
        } elseif ($v -match '[\s"]') {
            [void]$parts.Add(('"{0}"' -f ($v -replace '"', '\"')))
        } else {
            [void]$parts.Add($v)
        }
    }
    return ($parts -join ' ')
}

function Invoke-Rd([string[]]$ArgList) {
    if (-not $script:ProductExe -or -not (Test-Path -LiteralPath $script:ProductExe)) {
        throw $script:S.ProductNotFound
    }
    $shown = @($ArgList)
    if ($shown.Count -ge 2 -and $shown[0] -eq '--password') { $shown[1] = '***' }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $script:ProductExe
    $psi.Arguments = ConvertTo-NativeArgumentString $ArgList
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $proc = [System.Diagnostics.Process]::Start($psi)
    $stdout = $proc.StandardOutput.ReadToEnd()
    $stderr = $proc.StandardError.ReadToEnd()
    $proc.WaitForExit()
    $out = (($stdout + $stderr) | Out-String).Trim()
    $flat = ($out -replace '\s+', ' ')
    if ($flat.Length -gt 300) { $flat = $flat.Substring(0, 300) }
    Write-Log ('rd ' + ($shown -join ' ') + ' => ' + $flat)
    return $out
}

function Test-Done([string]$Output) {
    $lines = @($Output -split '\r?\n' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    return ($lines.Count -ge 1 -and $lines[-1] -eq 'Done!')
}

function Set-RdOption([string]$Name, [string]$Value) {
    $last = ''
    for ($i = 0; $i -lt 15; $i++) {
        Invoke-Rd @('--option', $Name, $Value) | Out-Null
        Start-Sleep -Milliseconds 400
        Pump-Ui
        $last = (Invoke-Rd @('--option', $Name)).Trim()
        if ($last -eq $Value) { return }
    }
    throw ($script:S.OptionWriteFailed -f $Name)
}

function Get-TuskdeskProcessList {
    return @(Get-CimInstance Win32_Process -Filter "Name = 'Tuskdesk.exe'" -ErrorAction SilentlyContinue)
}

function Test-TuskdeskCommandLinesVisible {
    foreach ($proc in Get-TuskdeskProcessList) {
        if ([string]$proc.CommandLine) { return $true }
    }
    return $false
}

function Test-TuskdeskCommandRunning([string]$Needle) {
    $escaped = [regex]::Escape($Needle)
    foreach ($proc in Get-TuskdeskProcessList) {
        $cmd = [string]$proc.CommandLine
        if ($cmd -and $cmd -match $escaped) { return $true }
    }
    return $false
}

function Wait-HostServer {
    # Incoming access is served by the SYSTEM --server process (LocalService config).
    # --get-id without that process can fall back to a different user-session ID.
    $deadline = (Get-Date).AddSeconds(40)
    do {
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -ne 'Running') {
            Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
        }
        if ($svc -and $svc.Status -eq 'Running') {
            if (Test-TuskdeskCommandRunning '--server') {
                Write-Log 'host-server-running'
                return $true
            }
            # SYSTEM --server command lines can be hidden; a running service is the Windows host.
            if ((Test-TuskdeskCommandRunning '--service') -or -not (Test-TuskdeskCommandLinesVisible)) {
                Write-Log 'host-service-running'
                return $true
            }
        }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    Write-Log 'host-server-timeout'
    return $false
}

function Get-RustDeskId {
    [void](Wait-HostServer)
    for ($i = 0; $i -lt 20; $i++) {
        $id = (Invoke-Rd @('--get-id')).Trim()
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        $hostReady = ($svc -and $svc.Status -eq 'Running') -or (Test-TuskdeskCommandRunning '--server')
        if ($hostReady -and $id -match '^[0-9A-Za-z]{6,32}$') { return $id }
        Start-Sleep -Seconds 1
        Pump-Ui
    }
    return ''
}

function Get-ScText([string[]]$ScArgs) {
    $out = & sc.exe @ScArgs 2>&1 | Out-String
    return [string]$out
}

function Test-ScMarkedForDelete([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    return ($Text -match '(?i)FAILED\s+1072' -or $Text -match '(?i)marked for deletion')
}

function Test-ScServiceMissing([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return $true }
    return ($Text -match '(?i)FAILED\s+1060' -or $Text -match '(?i)does not exist')
}

function Test-TuskdeskRealServicePath([string]$BinaryPath) {
    if ([string]::IsNullOrWhiteSpace($BinaryPath)) { return $false }
    if ($BinaryPath -match '(?i)--import-config') { return $false }
    return ($BinaryPath -match '(?i)--service(\s|$)')
}

function Get-TuskdeskServiceCim {
    try {
        return Get-CimInstance -ClassName Win32_Service -Filter ("Name = '{0}'" -f $ServiceName) -ErrorAction SilentlyContinue
    } catch {
        return $null
    }
}

function Get-TuskdeskServiceBinaryPath {
    $cim = Get-TuskdeskServiceCim
    if ($cim -and -not [string]::IsNullOrWhiteSpace([string]$cim.PathName)) {
        return ([string]$cim.PathName).Trim()
    }
    $qc = Get-ScText @('qc', $ServiceName)
    if (Test-ScMarkedForDelete $qc -or (Test-ScServiceMissing $qc)) { return '' }
    if ($qc -match '(?im)^\s*BINARY_PATH_NAME\s*:\s*(.+)$') {
        return $Matches[1].Trim()
    }
    return ''
}

function Test-TuskdeskServiceMarkedForDelete {
    $query = Get-ScText @('query', $ServiceName)
    if (Test-ScMarkedForDelete $query) { return $true }
    $qc = Get-ScText @('qc', $ServiceName)
    return (Test-ScMarkedForDelete $qc)
}

function Wait-TuskdeskServiceDeleteFinished {
    $deadline = (Get-Date).AddSeconds(90)
    $logged = $false
    do {
        if (-not (Test-TuskdeskServiceMarkedForDelete)) { return $true }
        if (-not $logged) {
            Write-Log 'service-delete-pending-1072'
            $logged = $true
        }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    Write-Log 'service-delete-pending-timeout'
    return $false
}

function Test-TuskdeskRealServiceRunning {
    if (Test-TuskdeskServiceMarkedForDelete) { return $false }
    $path = Get-TuskdeskServiceBinaryPath
    if (-not (Test-TuskdeskRealServicePath $path)) { return $false }
    $cim = Get-TuskdeskServiceCim
    if ($cim -and [string]$cim.State -eq 'Running') { return $true }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    return ($svc -and $svc.Status -eq 'Running')
}

function Wait-TuskdeskRealServiceRunning([int]$Seconds) {
    $waitUntil = (Get-Date).AddSeconds($Seconds)
    do {
        if (Test-TuskdeskRealServiceRunning) {
            Write-Log 'service-running'
            return $true
        }
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        $path = Get-TuskdeskServiceBinaryPath
        if ($svc -and (Test-TuskdeskRealServicePath $path) -and $svc.Status -ne 'Running') {
            Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $waitUntil)
    return (Test-TuskdeskRealServiceRunning)
}

function Invoke-TuskdeskInstallService {
    $proc = Start-Process -FilePath $script:ProductExe -ArgumentList '--install-service' -PassThru -WindowStyle Hidden
    Wait-External $proc ($script:S.ServiceStarting -f $ProductName)
}

function Ensure-Service {
    Set-Status ($script:S.ServiceStarting -f $ProductName)
    $deadline = (Get-Date).AddSeconds(180)
    $attempt = 0
    do {
        if (-not (Wait-TuskdeskServiceDeleteFinished)) { break }
        if (Test-TuskdeskRealServiceRunning) {
            Write-Log 'service-running'
            return
        }
        $path = Get-TuskdeskServiceBinaryPath
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        # --install-service taskkills Tuskdesk.exe and opens a new window. Do not
        # repeat it while the real --service binary is already registered.
        if ($svc -and (Test-TuskdeskRealServicePath $path)) {
            if ($svc.Status -ne 'Running') {
                Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
            }
            if (Wait-TuskdeskRealServiceRunning 60) { return }
        } else {
            $attempt++
            Write-Log ('service-install-attempt ' + $attempt)
            Invoke-TuskdeskInstallService
            [void](Wait-TuskdeskServiceDeleteFinished)
            if (Wait-TuskdeskRealServiceRunning 60) { return }
        }
    } while ((Get-Date) -lt $deadline)
    throw ($script:S.ServiceStartFailed -f $ProductName)
}

function Stop-RustDeskWindows {
    $procs = @(Get-CimInstance Win32_Process -Filter "Name = 'Tuskdesk.exe'" -ErrorAction SilentlyContinue)
    foreach ($proc in $procs) {
        $cmd = [string]$proc.CommandLine
        if (-not $cmd) { continue }
        if ($cmd -match '--service' -or $cmd -match '--server') { continue }
        Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
        Write-Log ('closed-ui ' + $proc.ProcessId)
    }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
    }
}

function Get-LocalServiceConfigDir {
    return 'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\Tuskdesk\config'
}

function Get-InteractiveUserConfigDir {
    $userName = $null
    try {
        $explorers = @(Get-CimInstance Win32_Process -Filter "Name = 'explorer.exe'" -ErrorAction SilentlyContinue)
        foreach ($proc in $explorers) {
            try {
                $owner = Invoke-CimMethod -InputObject $proc -MethodName GetOwner -ErrorAction Stop
                if ($owner -and $owner.User -and (@('SYSTEM', 'LOCAL SERVICE', 'NETWORK SERVICE') -notcontains $owner.User)) {
                    $userName = [string]$owner.User
                    break
                }
            } catch { }
        }
    } catch { }
    if ($userName) {
        return (Join-Path $env:SystemDrive ('Users\' + $userName + '\AppData\Roaming\Tuskdesk\config'))
    }
    return (Join-Path $env:APPDATA 'Tuskdesk\config')
}

function Set-TomlOption([string]$Path, [string]$Name, [string]$Value) {
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($line) }
    }
    $inOptions = $false
    $foundOptions = $false
    $wrote = $false
    $pattern = '^\s*' + [regex]::Escape($Name) + '\s*='
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*\[([^\]]+)\]\s*$') {
            $section = $Matches[1].Trim()
            if ($inOptions -and -not $wrote) {
                $lines.Insert($i, ("{0} = '{1}'" -f $Name, $Value))
                $wrote = $true
                $i++
            }
            $inOptions = ($section -eq 'options')
            if ($inOptions) { $foundOptions = $true }
            continue
        }
        if ($inOptions -and ($line -match $pattern)) {
            $lines[$i] = ("{0} = '{1}'" -f $Name, $Value)
            $wrote = $true
        }
    }
    if (-not $foundOptions) {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
        $lines.Add('[options]')
        $lines.Add(("{0} = '{1}'" -f $Name, $Value))
        $wrote = $true
    } elseif (-not $wrote) {
        $lines.Add(("{0} = '{1}'" -f $Name, $Value))
    }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($Path, $lines.ToArray(), $utf8)
}

function Write-HostSupportOptions {
    foreach ($dir in @((Get-LocalServiceConfigDir), (Get-InteractiveUserConfigDir))) {
        if (-not $dir) { continue }
        $path = Join-Path $dir 'Tuskdesk2.toml'
        Set-TomlOption $path 'custom-rendezvous-server' $ServerIp
        Set-TomlOption $path 'relay-server' $ServerIp
        Set-TomlOption $path 'key' $PublicKey
        if ($script:IsEngineer) {
            Set-TomlOption $path 'id-whitelist' ''
        } else {
            Set-TomlOption $path 'id-whitelist' (Normalize-EngineerIdList $EngineerId)
            Set-TomlOption $path 'approve-mode' 'password'
            Set-TomlOption $path 'verification-method' 'use-permanent-password'
        }
        Write-Log ('host-options ' + $path)
    }
}

function Sync-HostIdentityToUser {
    $srcDir = Get-LocalServiceConfigDir
    $dstDir = Get-InteractiveUserConfigDir
    if (-not (Test-Path -LiteralPath $srcDir)) {
        Write-Log 'host-config-missing'
        return
    }
    New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
    foreach ($name in @('Tuskdesk.toml', 'Tuskdesk2.toml')) {
        $src = Join-Path $srcDir $name
        $dst = Join-Path $dstDir $name
        if (-not (Test-Path -LiteralPath $src)) { continue }
        Copy-Item -LiteralPath $src -Destination $dst -Force
        Write-Log ('identity-sync ' + $name + ' -> ' + $dstDir)
    }
}

function Start-TuskdeskClientUi {
    if (-not $script:ProductExe -or -not (Test-Path -LiteralPath $script:ProductExe)) {
        $script:ProductExe = Resolve-TuskdeskExe
    }
    $exe = $script:ProductExe
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
        Write-Log 'client-launch-missing-exe'
        return
    }
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
    }
    $explorer = Join-Path $env:SystemRoot 'explorer.exe'
    try {
        if (-not (Test-TuskdeskCommandRunning '--tray')) {
            $trayLnk = Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Startup\Tuskdesk Tray.lnk'
            if ((Test-Path -LiteralPath $explorer) -and (Test-Path -LiteralPath $trayLnk)) {
                Start-Process -FilePath $explorer -ArgumentList ('"' + $trayLnk + '"') | Out-Null
            } else {
                Start-Process -FilePath $exe -ArgumentList '--tray' -WorkingDirectory (Split-Path -Parent $exe) | Out-Null
            }
            Write-Log 'tray-started'
        } else {
            Write-Log 'tray-already-running'
        }
        $desktopLnk = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Tuskdesk.lnk'
        if ((Test-Path -LiteralPath $explorer) -and (Test-Path -LiteralPath $desktopLnk)) {
            Start-Process -FilePath $explorer -ArgumentList ('"' + $desktopLnk + '"') | Out-Null
        } elseif (Test-Path -LiteralPath $explorer) {
            Start-Process -FilePath $explorer -ArgumentList ('"' + $exe + '"') | Out-Null
        } else {
            Start-Process -FilePath $exe -WorkingDirectory (Split-Path -Parent $exe) | Out-Null
        }
        Write-Log 'client-started'
    } catch {
        Write-Log ('client-launch-failed ' + $_.Exception.Message)
    }
}

function Stop-RustDeskCompletely {
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if ($svc) { Stop-Service -Name $ServiceName -Force -ErrorAction SilentlyContinue }
    Get-Process -Name Tuskdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    Pump-Ui
}

function Restore-InstallFolder([string]$OldDir, [string]$Aside) {
    if (-not $OldDir -or -not $Aside -or -not (Test-Path -LiteralPath $Aside)) { return }
    Stop-RustDeskCompletely
    if (Test-Path -LiteralPath $OldDir) {
        Remove-Item -LiteralPath $OldDir -Recurse -Force -ErrorAction SilentlyContinue
    }
    if (-not (Test-Path -LiteralPath $OldDir)) {
        Move-Item -LiteralPath $Aside -Destination $OldDir
        Write-Log 'restored-old-install'
    }
}

function Install-LockFile {
    $src = Join-Path $PSScriptRoot $LockFileName
    if (-not (Test-Path -LiteralPath $src)) {
        throw ($script:S.LockMissing -f $LockFileName)
    }
    $script:ProductExe = Resolve-TuskdeskExe
    if (-not (Test-Path -LiteralPath $script:ProductExe)) {
        throw $script:S.LockNoExe
    }
    $dst = Join-Path (Split-Path -Parent $script:ProductExe) $LockFileName
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Unblock-File -LiteralPath $dst -ErrorAction SilentlyContinue
    Write-Log ('lock-installed ' + $dst)
}

function Install-BundledTuskdesk([string]$Setup, [string]$IdBefore) {
    Set-Status ($script:S.Installing -f $ProductName, $ProductVersion)
    $oldDir = $null
    $aside = $null
    if ($script:ProductExe -and (Test-Path -LiteralPath $script:ProductExe)) {
        $oldDir = Split-Path -Parent $script:ProductExe
        $aside = $oldDir + '.tusk-prev'
        Stop-RustDeskCompletely
        if (Test-Path -LiteralPath $aside) { Remove-Item -LiteralPath $aside -Recurse -Force }
        Move-Item -LiteralPath $oldDir -Destination $aside
        Write-Log 'moved-old-install'
    }
    $outLog = Join-Path $DataDir 'setup-out.txt'
    $errLog = Join-Path $DataDir 'setup-err.txt'
    try {
        Remove-Item -LiteralPath $outLog -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $errLog -Force -ErrorAction SilentlyContinue
        $proc = Start-Process -FilePath $Setup -ArgumentList @('--silent-install', 'printer=0') -PassThru -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog
        Wait-External $proc ($script:S.Installing -f $ProductName, $ProductVersion)
        Write-Log ('silent-install exit ' + $proc.ExitCode)
        $deadline = (Get-Date).AddSeconds(90)
        do {
            $script:ProductExe = Resolve-TuskdeskExe
            $info = Enrich-TuskdeskExeInfo (Get-ExeProductInfo $script:ProductExe)
            if (Test-TuskdeskBinaryReady $info) { break }
            Start-Sleep -Seconds 1
            Pump-Ui
        } while ((Get-Date) -lt $deadline)
        $script:ProductExe = Resolve-TuskdeskExe
        $info = Enrich-TuskdeskExeInfo (Get-ExeProductInfo $script:ProductExe)
        if (-not (Test-TuskdeskBinaryReady $info)) {
            $detail = ''
            foreach ($path in @($outLog, $errLog)) {
                $text = ''
                for ($attempt = 0; $attempt -lt 5; $attempt++) {
                    try {
                        if (-not (Test-Path -LiteralPath $path)) { break }
                        $text = ([System.IO.File]::ReadAllText($path) -replace '\s+', ' ').Trim()
                        break
                    } catch {
                        Start-Sleep -Milliseconds 200
                    }
                }
                if ($text.Length -gt 240) { $text = $text.Substring($text.Length - 240) }
                if ($text) { $detail = $text }
            }
            $exitPart = 'exit=' + $(if ($null -eq $proc.ExitCode) { 'null' } else { [string]$proc.ExitCode })
            $idPart = 'fvi=[' + $info.ProductName + '/' + $info.RawVersion + ']'
            $regPart = 'reg=[' + (Get-UninstallProductName 'Tuskdesk') + '/' + (Get-UninstallDisplayVersion 'Tuskdesk') + ']'
            $meta = $exitPart + ' ' + $idPart + ' ' + $regPart
            # install_me always prints "executing … Windows version" — that alone is not a failure reason.
            if ($detail -match 'MSI') {
                throw $script:S.MsiConflict
            }
            if ($detail -and $detail -notmatch '(?i)^executing .+Windows version:') {
                throw ($script:S.InstallFailedDetail -f $ProductVersion, ($detail + ' | ' + $meta))
            }
            throw ($script:S.InstallFailedDetail -f $ProductVersion, $meta)
        }
        $ver = $info.Version
    } catch {
        Restore-InstallFolder $oldDir $aside
        throw
    }
    if ($aside -and (Test-Path -LiteralPath $aside)) {
        Remove-Item -LiteralPath $aside -Recurse -Force -ErrorAction SilentlyContinue
    }
    Install-LockFile
    Write-Log ('installed ' + $ver)
    Ensure-Service
    if (-not $IdBefore) { return }
    $idNow = Get-RustDeskId
    if ($idNow -eq $IdBefore) {
        Write-Log 'id-kept'
        return
    }
    $setOut = Invoke-Rd @('--set-id', $IdBefore)
    if (-not (Test-Done $setOut)) { throw $script:S.IdRestoreFailed }
    $idNow = Get-RustDeskId
    if ($idNow -ne $IdBefore) { throw $script:S.IdRestoreFailed }
    Write-Log 'id-restored'
}

function Wait-ServiceRunning {
    $deadline = (Get-Date).AddSeconds(40)
    do {
        if (Test-TuskdeskRealServiceRunning) { return }
        if (Test-TuskdeskServiceMarkedForDelete) {
            [void](Wait-TuskdeskServiceDeleteFinished)
        }
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        $path = Get-TuskdeskServiceBinaryPath
        if ($svc -and (Test-TuskdeskRealServicePath $path) -and $svc.Status -ne 'Running') {
            Start-Service -Name $ServiceName -ErrorAction SilentlyContinue
        }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    throw ($script:S.ServiceStartFailed -f $ProductName)
}

function Read-TomlPassword([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $null }
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) {
        if ($line -match "^\s*password\s*=\s*'([^']*)'" -or $line -match '^\s*password\s*=\s*"([^"]*)"') {
            return $Matches[1]
        }
    }
    return $null
}

function Write-TomlPassword([string]$Path, [string]$Value) {
    if (-not (Test-Path -LiteralPath $Path)) { throw $script:S.SettingsMissing }
    $lines = New-Object System.Collections.Generic.List[string]
    foreach ($line in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($line) }
    $found = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match "^\s*password\s*=\s*'[^']*'" -or $lines[$i] -match '^\s*password\s*=\s*"[^"]*"') {
            $quote = "'"
            if ($lines[$i].Contains('"')) { $quote = '"' }
            $indent = ''
            if ($lines[$i] -match '^(\s*)') { $indent = $Matches[1] }
            $lines[$i] = $indent + 'password = ' + $quote + $Value + $quote
            $found = $true
            break
        }
    }
    if (-not $found) { throw $script:S.PasswordFieldMissing }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($Path, $lines.ToArray(), $utf8)
}

function Publish-PasswordToService([string]$Password) {
    # Upstream 1.5.4 accepts the incoming password from the plain value in these
    # two files. --password stores a blob the running service does not accept.
    $paths = @(
        (Join-Path (Get-InteractiveUserConfigDir) 'Tuskdesk.toml'),
        (Join-Path (Get-LocalServiceConfigDir) 'Tuskdesk.toml')
    )
    foreach ($path in $paths) {
        if ($null -eq (Read-TomlPassword $path)) { throw $script:S.PasswordFieldMissing }
    }
    Stop-RustDeskCompletely
    foreach ($path in $paths) { Write-TomlPassword $path $Password }
    Write-HostSupportOptions
    Sync-HostIdentityToUser
    Start-Service -Name $ServiceName
    Wait-ServiceRunning
    [void](Wait-HostServer)
    $deadline = (Get-Date).AddSeconds(8)
    do {
        $stored = $true
        foreach ($path in $paths) {
            if ((Read-TomlPassword $path) -ne $Password) { $stored = $false }
        }
        if ($stored) {
            Write-Log 'password-stored'
            return
        }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    throw $script:S.PasswordNotStored
}

function Set-LocalConfigLangOption([string]$Path, [string]$Lang) {
    $dir = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
    }
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $Path) {
        foreach ($line in [System.IO.File]::ReadAllLines($Path)) { $lines.Add($line) }
    }
    $inOptions = $false
    $foundOptions = $false
    $wrote = $false
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        if ($line -match '^\s*\[([^\]]+)\]\s*$') {
            $section = $Matches[1].Trim()
            if ($inOptions -and -not $wrote) {
                $lines.Insert($i, ("lang = '{0}'" -f $Lang))
                $wrote = $true
                $i++
            }
            $inOptions = ($section -eq 'options')
            if ($inOptions) { $foundOptions = $true }
            continue
        }
        if ($inOptions -and ($line -match '^\s*lang\s*=')) {
            $lines[$i] = ("lang = '{0}'" -f $Lang)
            $wrote = $true
        }
    }
    if (-not $foundOptions) {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1].Trim() -ne '') { $lines.Add('') }
        $lines.Add('[options]')
        $lines.Add(("lang = '{0}'" -f $Lang))
        $wrote = $true
    } elseif (-not $wrote) {
        $lines.Add(("lang = '{0}'" -f $Lang))
    }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($Path, $lines.ToArray(), $utf8)
}

function Set-RdUiLanguage {
    # RustDesk 1.5.4 reads UI language from LocalConfig option "lang"
    # (Flutter: mainSetLocalOption), not from Config/--option.
    $paths = @(
        (Join-Path (Get-InteractiveUserConfigDir) 'Tuskdesk_local.toml')
    )
    $localService = Join-Path (Get-LocalServiceConfigDir) 'Tuskdesk_local.toml'
    if (Test-Path -LiteralPath (Split-Path -Parent $localService)) {
        $paths += $localService
    }
    foreach ($path in $paths) {
        Set-LocalConfigLangOption $path $script:UiLang
        Write-Log ('ui-lang ' + $script:UiLang + ' ' + $path)
    }
}

function Set-SupportOptions {
    Set-RdOption 'custom-rendezvous-server' $ServerIp
    Set-RdOption 'relay-server' $ServerIp
    Set-RdOption 'key' $PublicKey
    if ($script:IsEngineer) {
        # Engineer pack: locked rendezvous only. Do not set site whitelist / permanent-password flow.
        Set-RdOption 'id-whitelist' ''
    } else {
        $whitelist = Normalize-EngineerIdList $EngineerId
        Set-RdOption 'id-whitelist' $whitelist
        Set-RdOption 'approve-mode' 'password'
        Set-RdOption 'verification-method' 'use-permanent-password'
    }
    Set-RdUiLanguage
}

function Assert-Options {
    $expect = @{
        'custom-rendezvous-server' = $ServerIp
        'relay-server' = $ServerIp
        'key' = $PublicKey
    }
    $names = @('custom-rendezvous-server', 'relay-server', 'key')
    if (-not $script:IsEngineer) {
        $expect['id-whitelist'] = (Normalize-EngineerIdList $EngineerId)
        $expect['approve-mode'] = 'password'
        $expect['verification-method'] = 'use-permanent-password'
        $names += @('id-whitelist', 'approve-mode', 'verification-method')
    }
    foreach ($name in $names) {
        $val = (Invoke-Rd @('--option', $name)).Trim()
        if ($val -ne $expect[$name]) { throw ($script:S.OptionAssertFailed -f $name) }
    }
}

function Read-ActivationCode {
    $path = 'C:\Users\Public\Tuskdesk\ui\activation.code'
    if (-not (Test-Path -LiteralPath $path)) { return '' }
    $code = ([System.IO.File]::ReadAllText($path)).Trim().ToLowerInvariant()
    Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    return $code
}

function Protect-InstallKeyAcl {
    # SYSTEM + Administrators full; LocalService and Users read. No Users write.
    # Re-applied on upgrade so an unelevated daily launch can read the key.
    try { Set-DataDirAcl $DataDir } catch { Write-Log ('acl-dir ' + $_.Exception.Message) }
    $passwordPath = Join-Path $DataDir 'password.txt'
    if (Test-Path -LiteralPath $passwordPath) {
        try { Set-AdminOnlyAcl $passwordPath } catch { Write-Log ('acl-file ' + $_.Exception.Message) }
    }
    $activationPath = Join-Path $DataDir 'activation.json'
    Protect-UserReadableFileAcl $activationPath
    $path = Join-Path $DataDir 'install.sk'
    if (-not (Test-Path -LiteralPath $path)) { return }
    $grantArgs = @(Get-InstallKeyIcaclsGrantArgs)
    & icacls.exe $path @grantArgs | Out-Null
    Write-Log 'install-key-acl'
}

function Invoke-TuskdeskActivateWait([string]$ExePath, [string]$Code, [string]$Role) {
    # Tuskdesk.exe is a GUI-subsystem binary. Windows PowerShell 5.1 does not wait
    # for `& $exe ...`, so LASTEXITCODE is empty and activation.json is checked
    # before HTTPS activation finishes. Start-Process -Wait returns the real exit.
    $proc = Start-Process -FilePath $ExePath -ArgumentList @(
        '--tuskdesk-activate', $Code, '--role', $Role
    ) -Wait -PassThru -WindowStyle Hidden
    if ($null -eq $proc) { return 1 }
    if ($null -eq $proc.ExitCode) { return 1 }
    return [int]$proc.ExitCode
}

function Invoke-TuskdeskActivation {
    $marker = Join-Path $DataDir 'activation.json'
    $code = Read-ActivationCode
    # Already admitted: a reinstall must finish without a new one-time code.
    if (Test-Path -LiteralPath $marker) {
        Write-Log 'activation-already'
        Protect-InstallKeyAcl
        return
    }
    if ($code -notmatch '^[0-9a-f]{128}$') {
        throw $script:S.ActivationMissing
    }
    $exe = $script:ProductExe
    if (-not $exe -or -not (Test-Path -LiteralPath $exe)) {
        $exe = Resolve-TuskdeskExe
    }
    if (-not $exe) { throw $script:S.ProductNotFound }
    $role = if ($script:IsEngineer) { 'engineer' } else { 'customer' }
    $exitCode = Invoke-TuskdeskActivateWait $exe $code $role
    $code = $null
    if ($exitCode -ne 0 -or -not (Test-Path -LiteralPath $marker)) {
        throw $script:S.ActivationFailed
    }
    Protect-InstallKeyAcl
    Write-Log 'activation-ok'
}

function Invoke-Install {
    Initialize-DataDir
    Unblock-File -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $PSScriptRoot -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    Write-Log 'start'
    Clear-UiResult
    Write-UiStage 1 'rights' $script:S.StageRights
    $setup = Join-Path $PSScriptRoot 'tuskdesk-setup.exe'
    if (-not (Test-Path -LiteralPath $setup)) { throw $script:S.SetupMissing }
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $LockFileName))) {
        throw ($script:S.LockMissing -f $LockFileName)
    }

    Write-UiStage 2 'install' $script:S.StageInstall
    Set-Status $script:S.CheckingProduct
    $detected = Get-InstalledProductKind
    Write-Log ('product-kind ' + $detected.Kind)

    if ($detected.Kind -eq 'rustdesk') {
        # Coexistence: APP_NAME=Tuskdesk isolates paths/service/config/IPC from stock RustDesk.
        # Do not uninstall or modify the existing RustDesk install.
        Set-Status $script:S.StockRustDeskBeside
        Write-Log 'stock-rustdesk-beside'
        $detected = @{ Kind = 'none'; Info = $null }
    }
    if ($detected.Kind -eq 'other') {
        throw ($script:S.UnexpectedProduct -f $detected.Name)
    }
    if ($detected.Kind -eq 'tuskdesk-missing-exe') {
        throw $script:S.RegistryOrphan
    }

    $decision = 'install'
    $installed = $null
    if ($detected.Kind -eq 'tuskdesk' -or $detected.Kind -eq 'tuskdesk-unknown') {
        $script:ProductExe = if ($detected.Info) { $detected.Info.Path } else { Resolve-TuskdeskExe }
        $installed = if ($detected.Info) { $detected.Info.Version } else { $null }
        if ($detected.Kind -eq 'tuskdesk-unknown' -or $null -eq $installed) {
            throw $script:S.VersionUnreadable
        }
        $decision = Get-TuskdeskVersionDecision $installed
        if ($decision -eq 'newer') {
            throw ($script:S.NewerInstalled -f $installed, $ProductVersion)
        }
        if ($decision -eq 'unreadable') {
            throw $script:S.VersionUnreadable
        }
    }
    Write-Log ('version-decision ' + $decision + ' ' + $installed)

    $idBefore = Read-Record 'rustdesk-id.txt'
    if ($idBefore -notmatch '^[0-9A-Za-z]{6,32}$') { $idBefore = '' }
    if ($script:ProductExe -and (Test-Path -LiteralPath $script:ProductExe) -and -not $idBefore) {
        try {
            Ensure-Service
            $idBefore = Get-RustDeskId
        } catch {
            Write-Log ('id-before-failed ' + $_.Exception.Message)
            $idBefore = ''
        }
    }
    if ($idBefore) { Write-Record 'rustdesk-id.txt' $idBefore }

    $didBinaryInstall = $false
    if ($decision -eq 'install' -or $decision -eq 'upgrade') {
        Install-BundledTuskdesk $setup $idBefore
        $didBinaryInstall = $true
    } elseif ($decision -eq 'same') {
        $script:AlreadyCurrent = $true
        Set-Status ($script:S.AlreadyCurrent -f $installed)
        Install-LockFile
    } else {
        throw ($script:S.UnexpectedDecision -f $decision)
    }

    Write-UiStage 3 'service' $script:S.StageService
    Ensure-Service
    [void](Wait-HostServer)

    Write-UiStage 4 'activation' $script:S.StageActivation
    Invoke-TuskdeskActivation

    Write-UiStage 5 'options' $script:S.StageOptions
    Set-Status $script:S.WritingOptions
    Set-SupportOptions
    Write-HostSupportOptions
    try {
        Assert-Options
    } catch {
        Write-Log 'options-retry'
        Set-SupportOptions
        Write-HostSupportOptions
        Assert-Options
    }

    if ($script:IsEngineer) {
        Stop-RustDeskWindows
        $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
        if (-not $svc -or $svc.Status -ne 'Running') { throw ($script:S.ServiceStartFailed -f $ProductName) }
        Sync-HostIdentityToUser
        if ($script:AlreadyCurrent) {
            $text = ($script:S.ResultEngineerAlready -f $installed)
        } else {
            $text = ($script:S.ResultEngineerFresh -f $ProductVersion)
        }
        Write-UiResult '' '' 'engineer'
        Write-UiStage 6 'done' $script:S.StageDone
        Start-TuskdeskClientUi
        Write-Log 'ok-engineer'
        return $text.Trim()
    }

    Set-Status $script:S.RequestingId
    $id = Get-RustDeskId
    if ($id -notmatch '^[0-9A-Za-z]{6,32}$') { throw $script:S.IdNotReceived }
    if ($idBefore -and $didBinaryInstall -and $id -ne $idBefore) {
        throw $script:S.IdRestoreFailed
    }
    Write-Record 'rustdesk-id.txt' $id

    Write-UiStage 6 'password' $script:S.StagePassword
    Set-Status $script:S.WritingPassword
    $password = Get-SavedPassword
    Publish-PasswordToService $password
    Set-SupportOptions
    Write-HostSupportOptions
    Assert-Options
    Stop-RustDeskWindows
    $svc = Get-Service -Name $ServiceName -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -ne 'Running') { throw ($script:S.ServiceStartFailed -f $ProductName) }

    $liveId = Get-RustDeskId
    if ($liveId -notmatch '^[0-9A-Za-z]{6,32}$') { throw $script:S.IdNotReceived }
    if ($liveId -ne $id) {
        Write-Log ('id-live-changed ' + $id + ' -> ' + $liveId)
        $id = $liveId
        Write-Record 'rustdesk-id.txt' $id
    }
    $method = (Invoke-Rd @('--option', 'verification-method')).Trim()
    if ($method -ne 'use-permanent-password') { throw ($script:S.OptionAssertFailed -f 'verification-method') }

    if ($script:AlreadyCurrent) {
        $text = ($script:S.ResultAlready -f $installed, $id, $password)
    } else {
        $text = ($script:S.ResultFresh -f $ProductVersion, $id, $password)
    }
    Publish-DesktopCard $text
    Write-UiResult $id $password 'customer'
    Write-UiStage 7 'done' $script:S.StageDone
    Start-TuskdeskClientUi
    $afterId = Get-RustDeskId
    if ($afterId -and $afterId -ne $id) { throw $script:S.IdentityMismatch }
    Write-Log 'ok'
    return $text.Trim()
}

function Show-Note([string]$Text) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form = New-Object System.Windows.Forms.Form
    $form.Text = $script:S.WindowTitle
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ClientSize = New-Object System.Drawing.Size 520, 280
    $form.Font = New-Object System.Drawing.Font 'Segoe UI', 11
    $box = New-Object System.Windows.Forms.TextBox
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.ScrollBars = 'Vertical'
    $box.Dock = 'Fill'
    $box.Text = $Text
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = 'OK'
    $ok.Dock = 'Bottom'
    $ok.Height = 40
    $ok.Add_Click({ $form.Close() })
    $form.Controls.Add($box)
    $form.Controls.Add($ok)
    $form.AcceptButton = $ok
    [void]$form.ShowDialog()
    $form.Dispose()
}

function Show-Installer {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form = New-Object System.Windows.Forms.Form
    $script:Form = $form
    $form.Text = $script:S.WindowTitle
    $form.StartPosition = 'CenterScreen'
    $form.TopMost = $true
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.ControlBox = $false
    $form.ClientSize = New-Object System.Drawing.Size 560, 520
    $form.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 250)
    $form.Font = New-Object System.Drawing.Font 'Segoe UI', 11
    $form.Add_FormClosing({
        if (-not $script:Finished) { $_.Cancel = $true }
    })

    $header = New-Object System.Windows.Forms.Panel
    $header.Dock = 'Top'
    $header.Height = 78
    $header.BackColor = [System.Drawing.Color]::FromArgb(18, 42, 69)
    $title = New-Object System.Windows.Forms.Label
    $title.Text = $script:S.WindowTitle
    $title.ForeColor = [System.Drawing.Color]::White
    $title.Font = [System.Drawing.Font]::new([System.Drawing.FontFamily]::new('Segoe UI'), [single]16, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
    $title.AutoSize = $false
    $title.SetBounds(20, 12, 520, 32)
    $subtitle = New-Object System.Windows.Forms.Label
    $script:Subtitle = $subtitle
    $subtitle.Text = $script:S.Preparing
    $subtitle.ForeColor = [System.Drawing.Color]::FromArgb(198, 214, 230)
    $subtitle.Font = New-Object System.Drawing.Font 'Segoe UI', 10
    $subtitle.AutoSize = $false
    $subtitle.SetBounds(22, 44, 516, 24)
    $header.Controls.Add($title)
    $header.Controls.Add($subtitle)

    $steps = New-Object System.Windows.Forms.Panel
    $script:StepsPanel = $steps
    $steps.Dock = 'Top'
    $steps.Height = 210
    $steps.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 250)
    $script:StageFont = New-Object System.Drawing.Font 'Segoe UI', 11
    $script:StageFontBold = [System.Drawing.Font]::new([System.Drawing.FontFamily]::new('Segoe UI'), [single]11, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
    if ($script:IsEngineer) {
        $names = @($script:S.StageRights, $script:S.StageInstall, $script:S.StageService, $script:S.StageActivation, $script:S.StageOptions, $script:S.StageDone)
    } else {
        $names = @($script:S.StageRights, $script:S.StageInstall, $script:S.StageService, $script:S.StageActivation, $script:S.StageOptions, $script:S.StagePassword, $script:S.StageDone)
    }
    $script:StageLabels = @()
    $script:StageMarks = @()
    for ($i = 0; $i -lt $names.Count; $i++) {
        $mark = New-Object System.Windows.Forms.Label
        $mark.Text = [string]($i + 1)
        $mark.TextAlign = 'MiddleCenter'
        $mark.Font = $script:StageFontBold
        $mark.SetBounds(24, 12 + ($i * 32), 28, 28)
        $label = New-Object System.Windows.Forms.Label
        $label.Text = $names[$i]
        $label.AutoSize = $false
        $label.TextAlign = 'MiddleLeft'
        $label.SetBounds(60, 12 + ($i * 32), 460, 28)
        $steps.Controls.Add($mark)
        $steps.Controls.Add($label)
        $script:StageMarks += $mark
        $script:StageLabels += $label
    }
    Set-Stage 0

    $box = New-Object System.Windows.Forms.TextBox
    $script:ResultBox = $box
    $box.Multiline = $true
    $box.ReadOnly = $true
    $box.BorderStyle = 'None'
    $box.ScrollBars = 'Vertical'
    $box.Dock = 'Fill'
    $box.Visible = $false
    $box.BackColor = [System.Drawing.Color]::FromArgb(244, 247, 250)
    $box.Font = New-Object System.Drawing.Font 'Segoe UI', 13

    $ok = New-Object System.Windows.Forms.Button
    $script:OkButton = $ok
    $ok.Text = 'OK'
    $ok.Dock = 'Bottom'
    $ok.Height = 44
    $ok.Enabled = $false
    $ok.FlatStyle = 'Flat'
    $ok.BackColor = [System.Drawing.Color]::FromArgb(18, 42, 69)
    $ok.ForeColor = [System.Drawing.Color]::White
    $ok.Add_Click({
        $script:Finished = $true
        $script:Form.Close()
    })

    $form.Controls.Add($box)
    $form.Controls.Add($steps)
    $form.Controls.Add($header)
    $form.Controls.Add($ok)
    $form.AcceptButton = $ok
    $form.Add_Shown({
        $form.Activate()
        try {
            $text = Invoke-Install
            $script:ResultBox.Text = $text
            $script:ResultBox.Visible = $true
            $script:ResultBox.SelectAll()
            $script:Finished = $true
            $script:OkButton.Enabled = $true
            $form.ControlBox = $true
            $script:OkButton.Focus()
            Pump-Ui
        } catch {
            $message = $_.Exception.Message
            Write-Log ('error ' + $message)
            $script:ResultBox.Text = ($script:S.InstallFailedUi -f $message)
            $script:ResultBox.Visible = $true
            $script:Finished = $true
            $script:OkButton.Enabled = $true
            $form.ControlBox = $true
            Pump-Ui
        }
    })
    [void]$form.ShowDialog()
    $form.Dispose()
}

function Invoke-Elevate {
    $runDir = 'C:\Users\Public\Tuskdesk\run'
    New-Item -ItemType Directory -Force -Path $runDir | Out-Null
    $setupSrc = Join-Path $PSScriptRoot 'tuskdesk-setup.exe'
    $lockSrc = Join-Path $PSScriptRoot $LockFileName
    if (-not (Test-Path -LiteralPath $setupSrc)) {
        Show-Note $script:S.SetupNotBeside
        exit 1
    }
    if (-not (Test-Path -LiteralPath $lockSrc)) {
        Show-Note ($script:S.LockNotBeside -f $LockFileName)
        exit 1
    }
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $runDir 'install.ps1') -Force
    Copy-Item -LiteralPath $setupSrc -Destination (Join-Path $runDir 'tuskdesk-setup.exe') -Force
    Copy-Item -LiteralPath $lockSrc -Destination (Join-Path $runDir $LockFileName) -Force
    Unblock-File -LiteralPath (Join-Path $runDir 'install.ps1') -ErrorAction SilentlyContinue
    Unblock-File -LiteralPath (Join-Path $runDir 'tuskdesk-setup.exe') -ErrorAction SilentlyContinue
    Unblock-File -LiteralPath (Join-Path $runDir $LockFileName) -ErrorAction SilentlyContinue
    $arg = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + (Join-Path $runDir 'install.ps1') + '"'
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $arg -Verb RunAs -WindowStyle Hidden | Out-Null
    } catch {
        Show-Note $script:S.AdminCancelled
        exit 1
    }
    exit 0
}

function Invoke-SelfTest {
    function Assert-Equal($Name, $Actual, $Expected) {
        if ($Actual -ne $Expected) {
            Write-Host ("FAIL {0}: [{1}] != [{2}]" -f $Name, $Actual, $Expected)
            $script:SelfTestFailed = $true
        }
    }
    $script:SelfTestFailed = $false
    Assert-equal 'parse-build' (Convert-ProductVersion '0.3.1+1') ([version]'0.3.1')
    Assert-equal 'parse-plain' (Convert-ProductVersion '0.1.0') ([version]'0.1.0')
    Assert-equal 'parse-upstream' (Convert-ProductVersion '1.5.4+72') ([version]'1.5.4')
    Assert-equal 'parse-garbage' (Convert-ProductVersion 'nope') $null
    Assert-equal 'ver-unreadable' (Get-TuskdeskVersionDecision $null) 'unreadable'
    Assert-equal 'ver-older' (Get-TuskdeskVersionDecision ([version]'0.1.0')) 'upgrade'
    Assert-equal 'ver-same' (Get-TuskdeskVersionDecision ([version]'0.3.1')) 'same'
    Assert-equal 'ver-newer' (Get-TuskdeskVersionDecision ([version]'0.4.0')) 'newer'
    Assert-equal 'product-const' $ProductName 'Tuskdesk'
    Assert-equal 'ver-select-branded' (Select-TuskdeskProductVersion 'Tuskdesk' ([version]'0.3.1') $null) ([version]'0.3.1')
    Assert-equal 'ver-select-branded-reg' (Select-TuskdeskProductVersion 'Tuskdesk' ([version]'0.3.1') ([version]'0.3.1')) ([version]'0.3.1')
    Assert-equal 'ver-select-misbrand' (Select-TuskdeskProductVersion 'RustDesk' ([version]'1.5.4') ([version]'0.3.1')) ([version]'0.3.1')
    Assert-equal 'ver-select-misbrand-noreg' (Select-TuskdeskProductVersion 'RustDesk' ([version]'1.5.4') $null) $null
    Assert-equal 'lang-default' (Resolve-UiLanguage '__LANGUAGE__') 'ru'
    Assert-equal 'lang-en' (Resolve-UiLanguage 'en') 'en'
    Assert-equal 'lang-ru' (Resolve-UiLanguage 'ru') 'ru'
    Assert-equal 'role-default' (Resolve-ClientRole '__CLIENT_ROLE__') 'customer'
    Assert-equal 'role-customer' (Resolve-ClientRole 'customer') 'customer'
    Assert-equal 'role-engineer' (Resolve-ClientRole 'engineer') 'engineer'
    Assert-equal 'native-args-empty' (ConvertTo-NativeArgumentString @('--option', 'id-whitelist', '')) '--option id-whitelist ""'
    Assert-equal 'native-args-plain' (ConvertTo-NativeArgumentString @('--option', 'id-whitelist')) '--option id-whitelist'
    Assert-equal 'engid-single' (Normalize-EngineerIdList 'CIENG01') 'CIENG01'
    Assert-equal 'engid-multi' (Normalize-EngineerIdList '1394685217, 378658388') '1394685217,378658388'
    Assert-equal 'engid-trim-spaces' (Normalize-EngineerIdList '  abcdef , ghijkl  ') 'abcdef,ghijkl'
    Assert-equal 'engid-dedupe' (Normalize-EngineerIdList 'abcdef,abcdef,ghijkl') 'abcdef,ghijkl'
    Assert-equal 'engid-empty' (Normalize-EngineerIdList '') ''
    Assert-equal 'engid-skip-empty-parts' (Normalize-EngineerIdList 'abcdef,,ghijkl') 'abcdef,ghijkl'
    Assert-equal 'svc-1072' (Test-ScMarkedForDelete "[SC] OpenService FAILED 1072:`r`nThe specified service has been marked for deletion.") $true
    Assert-equal 'svc-1072-clear' (Test-ScMarkedForDelete "[SC] OpenService FAILED 1060:`r`nThe specified service does not exist as an installed service.") $false
    Assert-equal 'svc-1072-not-substring' (Test-ScMarkedForDelete "CHECKPOINT : 1072") $false
    Assert-equal 'svc-missing' (Test-ScServiceMissing "[SC] OpenService FAILED 1060:`r`nThe specified service does not exist as an installed service.") $true
    Assert-equal 'svc-real-path' (Test-TuskdeskRealServicePath '"C:\Program Files\Tuskdesk\Tuskdesk.exe" --service') $true
    Assert-equal 'svc-import-path' (Test-TuskdeskRealServicePath '"C:\Program Files\Tuskdesk\Tuskdesk.exe" --import-config "C:\Users\x\AppData\Roaming\Tuskdesk\config\Tuskdesk.toml"') $false
    Assert-equal 'svc-empty-path' (Test-TuskdeskRealServicePath '') $false
    $keyGrants = @(Get-InstallKeyIcaclsGrantArgs)
    $keyGrantText = [string]::Join(' ', $keyGrants)
    Assert-equal 'install-key-acl-users-read' ($keyGrantText.Contains('*S-1-5-32-545:(R)')) $true
    Assert-equal 'install-key-acl-localservice-read' ($keyGrantText.Contains('*S-1-5-19:(R)')) $true
    Assert-equal 'install-key-acl-system-full' ($keyGrantText.Contains('*S-1-5-18:(F)')) $true
    Assert-equal 'install-key-acl-admins-full' ($keyGrantText.Contains('*S-1-5-32-544:(F)')) $true
    Assert-equal 'install-key-acl-no-users-full' ($keyGrantText.Contains('*S-1-5-32-545:(F)')) $false
    Assert-equal 'install-key-acl-no-users-modify' ($keyGrantText.Contains('*S-1-5-32-545:(M)')) $false
    Assert-equal 'install-key-acl-no-users-write' ($keyGrantText.Contains('*S-1-5-32-545:(W)')) $false
    Assert-equal 'install-key-acl-no-everyone' ($keyGrantText.Contains('S-1-1-0')) $false
    $protectFn = [string]${function:Protect-InstallKeyAcl}
    Assert-equal 'install-key-acl-no-users-remove' ($protectFn.Contains('/remove:g')) $false
    try {
        Normalize-EngineerIdList 'bad*' | Out-Null
        Write-Host 'FAIL engid-reject-star'
        $script:SelfTestFailed = $true
    } catch { }
    try {
        Normalize-EngineerIdList 'ab' | Out-Null
        Write-Host 'FAIL engid-reject-short'
        $script:SelfTestFailed = $true
    } catch { }
    try {
        Normalize-EngineerIdList ',,,  ,' | Out-Null
        Write-Host 'FAIL engid-reject-empty-list'
        $script:SelfTestFailed = $true
    } catch { }
    Assert-equal 'strings-en-desktop' ((Get-UiStrings 'en').DesktopFile) 'Tusk Support Access.txt'
    Assert-equal 'strings-ru-desktop' ((Get-UiStrings 'ru').DesktopFile) 'Доступ для ТАСК.txt'
    Assert-equal 'strings-en-eng-title' ((Get-UiStrings 'en').WindowTitleEngineer) 'Tuskdesk engineer'
    Assert-equal 'strings-ru-eng-title' ((Get-UiStrings 'ru').WindowTitleEngineer) 'Tuskdesk инженер'
    Assert-equal 'strings-en-beside' ((Get-UiStrings 'en').StockRustDeskBeside.Contains('beside')) $true
    Assert-equal 'strings-ru-beside' ((Get-UiStrings 'ru').StockRustDeskBeside.Contains('рядом')) $true
    # Coexistence unlock: fatal "uninstall stock first" copy must stay gone.
    if ((Get-UiStrings 'en').ContainsKey('StockRustDesk') -or (Get-UiStrings 'ru').ContainsKey('StockRustDesk')) {
        Write-Host 'FAIL stock-rustdesk-fatal-string-still-present'
        $script:SelfTestFailed = $true
    }
    Assert-equal 'upstream-const' $UpstreamVersion ([version]'1.5.4')
    Assert-Equal 'done' (Test-Done "Done!") $true
    Assert-Equal 'done-noise' (Test-Done "warning`r`nDone!") $true
    Assert-Equal 'not-done' (Test-Done 'Installation and administrative privileges required!') $false
    $seen = @{}
    for ($i = 0; $i -lt 30; $i++) {
        $password = New-Password
        if (-not (Test-PasswordShape $password)) {
            Write-Host 'FAIL password-shape'
            $script:SelfTestFailed = $true
            break
        }
        $seen[$password] = $true
    }
    if ($seen.Count -lt 2) {
        Write-Host 'FAIL password-variety'
        $script:SelfTestFailed = $true
    }
    $tmpRoot = $env:TEMP
    if (-not $tmpRoot) { $tmpRoot = [System.IO.Path]::GetTempPath() }
    if ($env:OS -eq 'Windows_NT') {
        $aclTmp = Join-Path $tmpRoot ('tusk-sk-' + [guid]::NewGuid().ToString('n') + '.bin')
        try {
            [System.IO.File]::WriteAllBytes($aclTmp, [byte[]](1, 2, 3, 4))
            $grantArgs = @(Get-InstallKeyIcaclsGrantArgs)
            & icacls.exe $aclTmp @grantArgs | Out-Null
            $acl = Get-Acl -LiteralPath $aclTmp
            $usersSid = New-Object System.Security.Principal.SecurityIdentifier 'S-1-5-32-545'
            $userRules = @($acl.GetAccessRules($true, $true, [System.Security.Principal.SecurityIdentifier]) |
                Where-Object { $_.IdentityReference -eq $usersSid })
            $usersRead = $false
            $usersWrite = $false
            foreach ($rule in $userRules) {
                if ($rule.AccessControlType -ne 'Allow') { continue }
                $rightsText = [string]$rule.FileSystemRights
                if ($rightsText -match 'Read') { $usersRead = $true }
                if ($rightsText -match 'Write|Modify|FullControl|Delete|ChangePermissions|TakeOwnership') {
                    $usersWrite = $true
                }
            }
            Assert-equal 'install-key-acl-win-users-read' $usersRead $true
            Assert-equal 'install-key-acl-win-users-write' $usersWrite $false
        } finally {
            Remove-Item -LiteralPath $aclTmp -Force -ErrorAction SilentlyContinue
        }
    }
    $toml = Join-Path $tmpRoot ('tusk-pw-' + [guid]::NewGuid().ToString('n') + '.toml')
    try {
        [System.IO.File]::WriteAllText($toml, "password = 'old'`r`nsalt = 'abc'`r`n")
        Write-TomlPassword $toml 'NewPass1234567890'
        Assert-Equal 'toml-password' (Read-TomlPassword $toml) 'NewPass1234567890'
        $localToml = Join-Path $tmpRoot ('tusk-lang-' + [guid]::NewGuid().ToString('n') + '.toml')
        try {
            Set-LocalConfigLangOption $localToml 'en'
            $localText = [System.IO.File]::ReadAllText($localToml)
            if ($localText -notmatch "(?m)^lang = 'en'\s*$") {
                Write-Host 'FAIL local-lang-write'
                $script:SelfTestFailed = $true
            }
            Set-LocalConfigLangOption $localToml 'ru'
            $localText = [System.IO.File]::ReadAllText($localToml)
            if ($localText -notmatch "(?m)^lang = 'ru'\s*$") {
                Write-Host 'FAIL local-lang-update'
                $script:SelfTestFailed = $true
            }
            Set-TomlOption $localToml 'verification-method' 'use-permanent-password'
            $optText = [System.IO.File]::ReadAllText($localToml)
            if ($optText -notmatch "(?m)^verification-method = 'use-permanent-password'\s*$") {
                Write-Host 'FAIL toml-option-write'
                $script:SelfTestFailed = $true
            }
            Set-TomlOption $localToml 'verification-method' 'use-temporary-password'
            $optText = [System.IO.File]::ReadAllText($localToml)
            if ($optText -notmatch "(?m)^verification-method = 'use-temporary-password'\s*$") {
                Write-Host 'FAIL toml-option-update'
                $script:SelfTestFailed = $true
            }
        } finally {
            Remove-Item -LiteralPath $localToml -Force -ErrorAction SilentlyContinue
        }
        if (([System.IO.File]::ReadAllText($toml)) -notmatch "salt = 'abc'") {
            Write-Host 'FAIL toml-salt'
            $script:SelfTestFailed = $true
        }
    } finally {
        Remove-Item -LiteralPath $toml -Force -ErrorAction SilentlyContinue
    }
    if ($script:SelfTestFailed) { return 1 }
    return 0
}

if ($args -contains '-SelfTest') {
    exit (Invoke-SelfTest)
}

try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Invoke-Elevate
    }
    Invoke-Install
} catch {
    Write-UiError $_.Exception.Message
    exit 1
}
