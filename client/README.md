# Tuskdesk support client packager

Builds one offline Windows EXE a site can double-click. Bakes `ServerIp`, `PublicKey`, `EngineerId`, `tuskdesk-lock.json`, and UI language into the package.

## Language packs

| Pack | Flag | Output | Customer UI |
|------|------|--------|-------------|
| Russian (default) | omit or `-Language ru` | `client\dist\Tuskdesk.exe` | Russian installer texts + desktop card; RustDesk UI follows OS / stays Russian |
| English (China partners) | `-Language en` | `client\dist\Tuskdesk-en.exe` | English installer / desktop card; RustDesk UI forced to English via LocalConfig `lang=en` |

Russian customer packs stay the default. English is opt-in at pack time — no second Flutter/vendor rebuild.

### How RustDesk 1.5.4 language is set

RustDesk reads UI language from **LocalConfig** option `lang` (`Tuskdesk_local.toml`), the same key Flutter Settings uses (`mainSetLocalOption`).  
`Tuskdesk.exe --option lang en` writes **Config** options and does **not** reliably change the UI language. The installer therefore writes `lang` into `%APPDATA%\Tuskdesk\config\Tuskdesk_local.toml`.

The Tauri setup window reads sibling `tuskdesk-lang.txt` (`en` / `ru`) dropped by the packager. Rebuild the Tauri EXE once after pulling this change (`client\ui\scripts\Build-TuskSupport.ps1`).

## Pack examples

Do not invent real ServerIp / keys. Use your VPS public IP and `data\id_ed25519.pub`.

```powershell
# Russian (default) — existing customer path
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "yourEngineerId"

# English — China partners
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp 203.0.113.10 -PublicKey "...." -EngineerId "yourEngineerId" -Language en
```

Optional JSON (`client\tusk-support.client.json`) may include `"language": "en"` in addition to `serverIp` / `publicKey` / `engineerId`.

## What becomes English with `-Language en`

- Installer progress labels / errors (baked `install.ps1`)
- Desktop credentials card (`Tusk Support Access.txt`)
- Tauri setup window (after Tauri rebuild + `tuskdesk-lang.txt`)
- Tuskdesk / RustDesk client UI language (`lang=en` in LocalConfig)

## Residual Russian (EN pack)

- Overlay About strings still say «на базе RustDesk» / ТАСК contact lines until a separate overlay rebuild changes them
- Packager / build-script console errors for Anna remain mostly Russian
- AGPL source archive contents are unchanged
