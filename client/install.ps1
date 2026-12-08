# Runs on the site PC from Tusk-Support.exe.
# Server, key, and engineer ID are filled in when that file is built.
#Requires -Version 5.1
$ErrorActionPreference = 'Stop'

$ServerIp = '__SERVER_IP__'
$PublicKey = '__PUBLIC_KEY__'
$EngineerId = '__ENGINEER_ID__'
$BundledVersion = [version]'1.5.4'
$DataDir = 'C:\ProgramData\TuskSupport'
$PasswordAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789'

$script:RustDeskExe = $null
$script:Form = $null
$script:ResultBox = $null
$script:OkButton = $null
$script:Finished = $false
$script:LogPath = $null

function Write-Log([string]$Message) {
    if (-not $script:LogPath) { return }
    $line = '{0} {1}' -f (Get-Date -Format 's'), $Message
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}

$UiDir = Join-Path $env:LOCALAPPDATA 'TuskSupport'
$script:UiStage = 1

function Write-UiFile([string]$Name, [string]$Json) {
    New-Item -ItemType Directory -Force -Path $UiDir | Out-Null
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllText((Join-Path $UiDir $Name), $Json, $utf8)
}

function Write-UiStage([int]$Index, [string]$Id, [string]$Label) {
    $script:UiStage = $Index
    $json = '{"index":' + $Index + ',"total":6,"id":"' + $Id + '","label":"' + $Label + '"}'
    Write-UiFile 'progress.json' $json
    Write-Log ('progress ' + $Id)
}

function Write-UiError([string]$Detail) {
    $safe = ([string]$Detail).Replace('\', '\\').Replace('"', '').Replace("`r", ' ').Replace("`n", ' ')
    $index = $script:UiStage
    if (-not $index) { $index = 1 }
    $json = '{"index":' + $index + ',"total":6,"id":"error","label":"Не вышло","detail":"' + $safe + '"}'
    try { Write-UiFile 'progress.json' $json } catch {}
    Write-Log ('progress error ' + $Detail)
}

function Write-UiResult([string]$IdValue, [string]$PasswordValue) {
    $safeId = ([string]$IdValue).Replace('\', '\\').Replace('"', '')
    $safePw = ([string]$PasswordValue).Replace('\', '\\').Replace('"', '')
    $json = '{"id":"' + $safeId + '","password":"' + $safePw + '"}'
    Write-UiFile 'result.json' $json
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

function Convert-RustDeskVersion([string]$Raw) {
    if ($Raw -match '^(\d+)\.(\d+)\.(\d+)') {
        return [version]('{0}.{1}.{2}' -f $Matches[1], $Matches[2], $Matches[3])
    }
    return $null
}

function Get-VersionDecision($Installed) {
    if ($null -eq $Installed) { return 'install' }
    if ($Installed -lt $BundledVersion) { return 'install' }
    return 'keep'
}

function Get-ExeRustDeskVersion([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path)) { return $null }
    try {
        $info = [Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        $raw = [string]$info.ProductVersion
        if (-not $raw) { $raw = [string]$info.FileVersion }
        return Convert-RustDeskVersion $raw
    } catch {
        return $null
    }
}

function Resolve-RustDeskExe {
    foreach ($root in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not $root) { continue }
        $candidate = Join-Path $root 'RustDesk\rustdesk.exe'
        if (Test-Path -LiteralPath $candidate) { return $candidate }
    }
    return (Join-Path $env:ProgramFiles 'RustDesk\rustdesk.exe')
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

function Initialize-DataDir {
    New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
    try { Set-AdminOnlyAcl $DataDir } catch { Write-Log ('acl-dir ' + $_.Exception.Message) }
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
    if (-not (Test-PasswordShape $password)) { throw 'Не удалось создать пароль.' }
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

function Invoke-Rd([string[]]$ArgList) {
    if (-not $script:RustDeskExe -or -not (Test-Path -LiteralPath $script:RustDeskExe)) {
        throw 'RustDesk не найден.'
    }
    $shown = @($ArgList)
    if ($shown.Count -ge 2 -and $shown[0] -eq '--password') { $shown[1] = '***' }
    $out = (& $script:RustDeskExe @ArgList 2>&1 | Out-String).Trim()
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
    throw "Не удалось записать настройку $Name"
}

function Get-RustDeskId {
    for ($i = 0; $i -lt 20; $i++) {
        $id = (Invoke-Rd @('--get-id')).Trim()
        if ($id -match '^[0-9A-Za-z]{6,32}$') { return $id }
        Start-Sleep -Seconds 1
        Pump-Ui
    }
    return ''
}

function Ensure-Service {
    Set-Status 'Запускается служба RustDesk.'
    $proc = Start-Process -FilePath $script:RustDeskExe -ArgumentList '--install-service' -PassThru -WindowStyle Hidden
    Wait-External $proc 'Запускается служба RustDesk.'
    $deadline = (Get-Date).AddSeconds(60)
    do {
        $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') {
            Write-Log 'service-running'
            return
        }
        if ($svc) { Start-Service -Name RustDesk -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    throw 'Служба RustDesk не запустилась.'
}

function Stop-RustDeskWindows {
    $procs = @(Get-CimInstance Win32_Process -Filter "Name = 'rustdesk.exe'" -ErrorAction SilentlyContinue)
    foreach ($proc in $procs) {
        $cmd = [string]$proc.CommandLine
        if (-not $cmd) { continue }
        if ($cmd -match '--service' -or $cmd -match '--server') { continue }
        Stop-Process -Id $proc.ProcessId -Force -ErrorAction SilentlyContinue
        Write-Log ('closed-ui ' + $proc.ProcessId)
    }
    $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
    if ($svc -and $svc.Status -ne 'Running') {
        Start-Service -Name RustDesk -ErrorAction SilentlyContinue
    }
}

function Stop-RustDeskCompletely {
    $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
    if ($svc) { Stop-Service -Name RustDesk -Force -ErrorAction SilentlyContinue }
    Get-Process -Name rustdesk -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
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

function Install-BundledRustDesk([string]$Setup, [string]$IdBefore) {
    Set-Status 'Устанавливается RustDesk 1.5.4.'
    $oldDir = $null
    $aside = $null
    if ($script:RustDeskExe -and (Test-Path -LiteralPath $script:RustDeskExe)) {
        $oldDir = Split-Path -Parent $script:RustDeskExe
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
        Wait-External $proc 'Устанавливается RustDesk 1.5.4.'
        Write-Log ('silent-install exit ' + $proc.ExitCode)
        $deadline = (Get-Date).AddSeconds(90)
        do {
            $script:RustDeskExe = Resolve-RustDeskExe
            $ver = Get-ExeRustDeskVersion $script:RustDeskExe
            if ($ver -and $ver -ge $BundledVersion) { break }
            Start-Sleep -Seconds 1
            Pump-Ui
        } while ((Get-Date) -lt $deadline)
        $script:RustDeskExe = Resolve-RustDeskExe
        $ver = Get-ExeRustDeskVersion $script:RustDeskExe
        if (-not $ver -or $ver -lt $BundledVersion) {
            $detail = ''
            foreach ($path in @($outLog, $errLog)) {
                if (-not (Test-Path -LiteralPath $path)) { continue }
                $text = ([System.IO.File]::ReadAllText($path) -replace '\s+', ' ').Trim()
                if ($text.Length -gt 240) { $text = $text.Substring($text.Length - 240) }
                if ($text) { $detail = $text }
            }
            if ($detail -match 'MSI') {
                throw 'Стоит установка RustDesk через MSI. Этот файл ставит обычный RustDesk и не заменяет MSI.'
            }
            if ($detail) { throw "RustDesk 1.5.4 не установился. $detail" }
            throw 'RustDesk 1.5.4 не установился.'
        }
    } catch {
        Restore-InstallFolder $oldDir $aside
        throw
    }
    if ($aside -and (Test-Path -LiteralPath $aside)) {
        Remove-Item -LiteralPath $aside -Recurse -Force -ErrorAction SilentlyContinue
    }
    Write-Log ('installed ' + $ver)
    Ensure-Service
    if (-not $IdBefore) { return }
    $idNow = Get-RustDeskId
    if ($idNow -eq $IdBefore) {
        Write-Log 'id-kept'
        return
    }
    $setOut = Invoke-Rd @('--set-id', $IdBefore)
    if (-not (Test-Done $setOut)) { throw 'После обновления ID изменился, вернуть прежний не удалось.' }
    $idNow = Get-RustDeskId
    if ($idNow -ne $IdBefore) { throw 'После обновления ID изменился, вернуть прежний не удалось.' }
    Write-Log 'id-restored'
}

function Wait-ServiceRunning {
    $deadline = (Get-Date).AddSeconds(40)
    do {
        $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
        if ($svc -and $svc.Status -eq 'Running') { return }
        if ($svc) { Start-Service -Name RustDesk -ErrorAction SilentlyContinue }
        Start-Sleep -Seconds 1
        Pump-Ui
    } while ((Get-Date) -lt $deadline)
    throw 'Служба RustDesk не запустилась.'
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
    if (-not (Test-Path -LiteralPath $Path)) { throw 'Файл настроек RustDesk не найден.' }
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
    if (-not $found) { throw 'В настройках RustDesk нет поля пароля.' }
    $utf8 = New-Object System.Text.UTF8Encoding $false
    [System.IO.File]::WriteAllLines($Path, $lines.ToArray(), $utf8)
}

function Publish-PasswordToService([string]$Password) {
    # RustDesk 1.5.4 accepts the incoming password from the plain value in these
    # two files. --password stores a blob the running service does not accept.
    $paths = @(
        (Join-Path $env:APPDATA 'RustDesk\config\RustDesk.toml'),
        'C:\Windows\ServiceProfiles\LocalService\AppData\Roaming\RustDesk\config\RustDesk.toml'
    )
    foreach ($path in $paths) {
        if ($null -eq (Read-TomlPassword $path)) { throw 'В настройках RustDesk нет поля пароля.' }
    }
    Stop-RustDeskCompletely
    foreach ($path in $paths) { Write-TomlPassword $path $Password }
    Start-Service -Name RustDesk
    Wait-ServiceRunning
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
    throw 'Служба не сохранила постоянный пароль.'
}

function Set-SupportOptions {
    Set-RdOption 'custom-rendezvous-server' $ServerIp
    Set-RdOption 'relay-server' $ServerIp
    Set-RdOption 'key' $PublicKey
    Set-RdOption 'id-whitelist' $EngineerId
    Set-RdOption 'approve-mode' 'password'
    Set-RdOption 'verification-method' 'use-permanent-password'
}

function Assert-Options {
    $expect = @{
        'custom-rendezvous-server' = $ServerIp
        'relay-server' = $ServerIp
        'key' = $PublicKey
        'id-whitelist' = $EngineerId
        'approve-mode' = 'password'
        'verification-method' = 'use-permanent-password'
    }
    foreach ($name in @('custom-rendezvous-server', 'relay-server', 'key', 'id-whitelist', 'approve-mode', 'verification-method')) {
        $val = (Invoke-Rd @('--option', $name)).Trim()
        if ($val -ne $expect[$name]) { throw "Проверка $name не совпала." }
    }
}

function Invoke-Install {
    Initialize-DataDir
    Unblock-File -LiteralPath $PSCommandPath -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath $PSScriptRoot -File -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    Write-Log 'start'
    Write-UiStage 1 'rights' 'Права администратора'
    $setup = Join-Path $PSScriptRoot 'rustdesk-setup.exe'
    if (-not (Test-Path -LiteralPath $setup)) { throw 'Рядом со скриптом нет установщика RustDesk.' }

    Write-UiStage 2 'install' 'Установка RustDesk'
    Set-Status 'Проверяется установленный RustDesk.'
    $script:RustDeskExe = Resolve-RustDeskExe
    $installed = Get-ExeRustDeskVersion $script:RustDeskExe
    $decision = Get-VersionDecision $installed
    Write-Log ('version-decision ' + $decision + ' ' + $installed)

    $idBefore = Read-Record 'rustdesk-id.txt'
    if ($idBefore -notmatch '^[0-9A-Za-z]{6,32}$') { $idBefore = '' }
    if ((Test-Path -LiteralPath $script:RustDeskExe) -and -not $idBefore) {
        try {
            Ensure-Service
            $idBefore = Get-RustDeskId
        } catch {
            Write-Log ('id-before-failed ' + $_.Exception.Message)
            $idBefore = ''
        }
    }
    if ($idBefore) { Write-Record 'rustdesk-id.txt' $idBefore }

    if ($decision -eq 'install') {
        Install-BundledRustDesk $setup $idBefore
    } else {
        Set-Status ('Уже стоит RustDesk ' + $installed + '. Файлы программы не меняем.')
    }
    Write-UiStage 3 'service' 'Служба'
    Ensure-Service

    Write-UiStage 4 'options' 'Сервер и белый список'
    Set-Status 'Записываются сервер и белый список.'
    Set-SupportOptions
    try {
        Assert-Options
    } catch {
        Write-Log 'options-retry'
        Set-SupportOptions
        Assert-Options
    }

    Set-Status 'Запрашивается ID.'
    $id = Get-RustDeskId
    if ($id -notmatch '^[0-9A-Za-z]{6,32}$') { throw 'ID не получен.' }
    if ($idBefore -and $decision -eq 'install' -and $id -ne $idBefore) {
        throw 'После обновления ID изменился, вернуть прежний не удалось.'
    }
    Write-Record 'rustdesk-id.txt' $id

    Write-UiStage 5 'password' 'Пароль'
    Set-Status 'Записывается постоянный пароль в службу.'
    $password = Get-SavedPassword
    Publish-PasswordToService $password
    Stop-RustDeskWindows
    $svc = Get-Service -Name RustDesk -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -ne 'Running') { throw 'Служба RustDesk не запустилась.' }

    $text = @"
Удалённый доступ для ТАСК включён.

ID: $id
Пароль: $password

Отправьте эти данные нам. Другие настройки не нужны.
"@
    $desktop = Join-Path ([Environment]::GetFolderPath('CommonDesktopDirectory')) 'Доступ для ТАСК.txt'
    $utf8bom = New-Object System.Text.UTF8Encoding $true
    [System.IO.File]::WriteAllText($desktop, $text.Trim() + "`r`n", $utf8bom)
    Write-UiResult $id $password
    Write-UiStage 6 'done' 'Готово'
    Write-Log 'ok'
    return $text.Trim()
}

function Show-Note([string]$Text) {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Доступ для ТАСК'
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
    $form.Text = 'Доступ для ТАСК'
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
    $title.Text = 'Доступ для ТАСК'
    $title.ForeColor = [System.Drawing.Color]::White
    $title.Font = [System.Drawing.Font]::new([System.Drawing.FontFamily]::new('Segoe UI'), [single]16, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Point)
    $title.AutoSize = $false
    $title.SetBounds(20, 12, 520, 32)
    $subtitle = New-Object System.Windows.Forms.Label
    $script:Subtitle = $subtitle
    $subtitle.Text = 'Подготовка'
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
    $names = @('Права администратора', 'Версия RustDesk', 'Служба', 'Сервер и белый список', 'Пароль', 'Готово')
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
            $script:ResultBox.Text = "Установка не завершилась.`r`n`r`n$message`r`n`r`nФайл на рабочем столе не обновлён. Запустите установщик ещё раз."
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
    $runDir = 'C:\Users\Public\TuskSupport\run'
    New-Item -ItemType Directory -Force -Path $runDir | Out-Null
    $setupSrc = Join-Path $PSScriptRoot 'rustdesk-setup.exe'
    if (-not (Test-Path -LiteralPath $setupSrc)) {
        Show-Note 'Не найден установщик рядом со скриптом.'
        exit 1
    }
    Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $runDir 'install.ps1') -Force
    Copy-Item -LiteralPath $setupSrc -Destination (Join-Path $runDir 'rustdesk-setup.exe') -Force
    Unblock-File -LiteralPath (Join-Path $runDir 'install.ps1') -ErrorAction SilentlyContinue
    Unblock-File -LiteralPath (Join-Path $runDir 'rustdesk-setup.exe') -ErrorAction SilentlyContinue
    $arg = '-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "' + (Join-Path $runDir 'install.ps1') + '"'
    try {
        Start-Process -FilePath 'powershell.exe' -ArgumentList $arg -Verb RunAs -WindowStyle Hidden | Out-Null
    } catch {
        Show-Note 'Запрос администратора отменён. Установка не началась.'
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
    Assert-Equal 'parse-build' (Convert-RustDeskVersion '1.5.4+72') ([version]'1.5.4')
    Assert-Equal 'parse-plain' (Convert-RustDeskVersion '1.5.3') ([version]'1.5.3')
    Assert-Equal 'parse-garbage' (Convert-RustDeskVersion 'nope') $null
    Assert-Equal 'missing' (Get-VersionDecision $null) 'install'
    Assert-Equal 'older' (Get-VersionDecision ([version]'1.5.3')) 'install'
    Assert-Equal 'same' (Get-VersionDecision ([version]'1.5.4')) 'keep'
    Assert-Equal 'newer' (Get-VersionDecision ([version]'1.6.0')) 'keep'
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
    $toml = Join-Path $env:TEMP ('tusk-pw-' + [guid]::NewGuid().ToString('n') + '.toml')
    try {
        [System.IO.File]::WriteAllText($toml, "password = 'old'`r`nsalt = 'abc'`r`n")
        Write-TomlPassword $toml 'NewPass1234567890'
        Assert-Equal 'toml-password' (Read-TomlPassword $toml) 'NewPass1234567890'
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
