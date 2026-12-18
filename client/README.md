# Tuskdesk support client packager

Builds one offline Windows EXE. Bakes `ServerIp`, `PublicKey`, optional `EngineerId`, `tuskdesk-lock.json`, UI language, and pack **role** into the package.

## Roles

| Role | Flag | EngineerId | Whitelist | Desktop ID/password card | Permanent password flow |
|------|------|------------|-----------|--------------------------|-------------------------|
| Customer (default) | omit or `-Role customer` | required (one ID or `id1,id2`) | yes | yes | yes |
| Engineer | `-Role engineer` | not required (ignored if passed) | no | no | no |

Both roles still bake `tuskdesk-lock.json` (server, key, activation URL, optional certificate fingerprint) for locked rendezvous. The activation code is entered at install time and is not packed.

Optional pack flags: `-ActivationUrl` (default `https://SERVER:8443`) and `-ActivationFingerprint` (SHA-256 hex of the activation certificate; required for the self-signed fallback, empty when the certificate is from a public CA).

## Output names

| Pack | Flags | Output |
|------|-------|--------|
| Customer RU (default) | omit / `-Language ru` | `client\dist\Tuskdesk.exe` (+ legacy `Tusk-Support.exe`) |
| Customer EN | `-Language en` | `client\dist\Tuskdesk-en.exe` |
| Engineer RU | `-Role engineer` | `client\dist\Tuskdesk-engineer.exe` |
| Engineer EN | `-Role engineer -Language en` | `client\dist\Tuskdesk-engineer-en.exe` |

## Language packs

| Pack | Flag | Customer UI |
|------|------|-------------|
| Russian (default) | omit or `-Language ru` | Russian installer texts (+ desktop card for customer) |
| English (China partners) | `-Language en` | English installer / card; RustDesk UI forced to English via LocalConfig `lang=en` |

Russian stays the default. English is opt-in at pack time — no second Flutter/vendor rebuild.

### How RustDesk 1.5.4 language is set

RustDesk reads UI language from **LocalConfig** option `lang` (`Tuskdesk_local.toml`), the same key Flutter Settings uses (`mainSetLocalOption`).  
`Tuskdesk.exe --option lang en` writes **Config** options and does **not** reliably change the UI language. The installer therefore writes `lang` into `%APPDATA%\Tuskdesk\config\Tuskdesk_local.toml`.

The Tauri setup window reads language/role from, in order: `--lang` / `--role` launch args (IExpress), sibling `tuskdesk-lang.txt` / `tuskdesk-role.txt`, then `C:\Users\Public\Tuskdesk\`. Missing values default to `ru` / `customer`.

`New-TuskSupportClient.ps1` rebuilds `Tusk-Support-Setup.exe` automatically when UI sources are newer than the existing EXE (or when the EXE lacks `get_ui_language`). Manual rebuild: `client\ui\scripts\Build-TuskSupport.ps1`.

Install progress/result bridge files live in `C:\Users\Public\Tuskdesk\ui\` (shared by the elevated installer and the Tauri window).

After a successful customer install the installer copies the LocalService host identity (`Tuskdesk.toml` / `Tuskdesk2.toml`, permanent password + `verification-method=use-permanent-password`) onto the interactive user profile so the main window matches the ID/password card. It then starts the Tuskdesk tray and main window so the host can register online.

## Coexistence with stock RustDesk

`APP_NAME=Tuskdesk` already isolates install dir, service, firewall rules, AppData/`LocalService` TOMLs, IPC pipes, and tray mutex from stock RustDesk. The offline installer therefore **installs beside** an existing RustDesk install (does not uninstall or rewrite it). Re-running Tuskdesk when both are present still upgrades/configures only Tuskdesk.

## CI packs (Anna)

Selective GitHub Actions rebuild EXEs from path filters (EN-only / engineer-only / all).  
CI always bakes **TEST-NET placeholders** (`*-ci-placeholder` artifacts) — never site IP/key/engineer id.  
Production packs stay local (this section below / client JSON). See **`client/ci/README.md`** for the path→EXE matrix, vendor URL secret, and Flutter vendor notes.

## Pack examples (Anna)

Do not invent real ServerIp / keys. Use your VPS public IP and `data\id_ed25519.pub`.

```powershell
# Customer RU (default) — site pack with whitelist + ID/password card
# Several engineers: -EngineerId "id1,id2" (spaces around commas OK)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "yourEngineerId"

# Customer EN — China partners
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "yourEngineerId" -Language en

# Engineer RU — locked server, no whitelist, no ID/password card
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -Role engineer

# Engineer EN
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -Role engineer -Language en

# EXE only — skip AGPL zip (transient GitHub TLS/schannel clone failures)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "yourEngineerId" -SkipAgplArchive
```

If AGPL packaging fails after the EXE is already written to `client\dist\`, the packer warns and still exits successfully. Rebuild the zip later with `.\client\scripts\New-AgplArchive.ps1` (reuses `%SystemDrive%\tuskdesk-build\rustdesk-1.5.4` when the pin matches).

Optional JSON (`client\tusk-support.client.json`) may include `"language": "en"` and `"role": "engineer"` in addition to `serverIp` / `publicKey` / `engineerId` (string; comma-separated IDs allowed).

## What becomes English with `-Language en`

- Installer progress labels / errors (baked `install.ps1`)
- Desktop credentials card (`Tusk Support Access.txt`) for **customer** packs
- Tauri setup window (`--lang en` + `tuskdesk-lang.txt`; packer rebuilds stale Setup EXE)
- Tuskdesk / RustDesk client UI language (`lang=en` in LocalConfig)
- Desktop card filename `Tusk Support Access.txt` (removes leftover `Доступ для ТАСК.txt`)

## Residual Russian (EN pack)

- Overlay About strings still say «на базе RustDesk» / ТАСК contact lines until a separate overlay rebuild changes them
- Packager / build-script console errors for Anna remain mostly Russian
- AGPL source archive contents are unchanged
