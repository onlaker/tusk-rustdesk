# Tuskdesk support client packager

Builds one offline Windows EXE. Bakes `ServerIp`, `PublicKey`, optional `EngineerId`, `tuskdesk-lock.json`, UI language, and pack **role** into the package.

## Roles

| Role | Flag | EngineerId | Whitelist | Desktop ID/password card | Permanent password flow |
|------|------|------------|-----------|--------------------------|-------------------------|
| Customer (default) | omit or `-Role customer` | required | yes | yes | yes |
| Engineer | `-Role engineer` | not required (ignored if passed) | no | no | no |

Both roles still bake `tuskdesk-lock.json` (server + key) for locked rendezvous.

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

The Tauri setup window reads sibling `tuskdesk-lang.txt` (`en` / `ru`) and `tuskdesk-role.txt` (`customer` / `engineer`) dropped by the packager. Rebuild the Tauri EXE once after pulling UI changes (`client\ui\scripts\Build-TuskSupport.ps1`).

## CI packs (Anna)

Selective GitHub Actions rebuild EXEs from path filters (EN-only / engineer-only / all).  
See **`client/ci/README.md`** for the path→EXE matrix, secrets, and what still needs a local vendor Flutter build.

## Pack examples (Anna)

Do not invent real ServerIp / keys. Use your VPS public IP and `data\id_ed25519.pub`.

```powershell
# Customer RU (default) — site pack with whitelist + ID/password card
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
```

Optional JSON (`client\tusk-support.client.json`) may include `"language": "en"` and `"role": "engineer"` in addition to `serverIp` / `publicKey` / `engineerId`.

## What becomes English with `-Language en`

- Installer progress labels / errors (baked `install.ps1`)
- Desktop credentials card (`Tusk Support Access.txt`) for **customer** packs
- Tauri setup window (after Tauri rebuild + `tuskdesk-lang.txt`)
- Tuskdesk / RustDesk client UI language (`lang=en` in LocalConfig)

## Residual Russian (EN pack)

- Overlay About strings still say «на базе RustDesk» / ТАСК contact lines until a separate overlay rebuild changes them
- Packager / build-script console errors for Anna remain mostly Russian
- AGPL source archive contents are unchanged
