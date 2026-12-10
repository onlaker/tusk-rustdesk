# Tuskdesk overlay (RustDesk 1.5.4)

Неглубокий rebuild официального тега RustDesk под продукт **Tuskdesk 0.2.0**.

## Pin

См. `upstream.pin`:

- tag `1.5.4` / commit `244a2dc3e66453747902824b618f5a73dfd17d80`
- `hbb_common` `4aa4ed26519b15ede45ca3fa5b955c687b4cd3ae`
- product version `0.2.0` (протокол/`crate::VERSION` остаётся `1.5.4`)

## Что меняет overlay

1. `APP_NAME` / ProductName → **Tuskdesk** (отдельный product id от обычного RustDesk).
2. Пустой `RENDEZVOUS_SERVERS` — нет отката на публичный `rs-ny.rustdesk.com`.
3. `tuskdesk-lock.json` рядом с EXE → `OVERWRITE_SETTINGS` (server / relay / key); штатный UI их не меняет.
4. Auto-update выключен: `APP_NAME != RustDesk` → `is_custom_client()`; плюс `enable-check-update=N` в lock.
5. About: `Tuskdesk 0.2.0 · на базе RustDesk 1.5.4` + AGPL / контакт ТАСК (баннер navy).
6. `DisplayVersion` / winres ProductVersion = `0.2.0`.
7. Visual polish: иконки из `brand/` → `res/` + `flutter/assets/icon.svg`; тема Flutter `MyTheme` navy `#033988`.

## Сборка Windows

Checkout/build по умолчанию: **`%SystemDrive%\tuskdesk-build\rustdesk-1.5.4`** (ASCII, без пробелов).  
Не используем `%LOCALAPPDATA%` — кириллица/пробел в профиле (например `C:\Users\Кирилл Ли\...`) ломает GNU `link` / RustDesk Windows build.

Переопределение: `-WorkRoot C:\other\ascii-path` или `$env:TUSKDESK_BUILD_ROOT`. Небезопасный путь скрипт отклонит или автопереключит на default.

```powershell
# optional: wipe previous cache
Remove-Item -Recurse -Force "$env:SystemDrive\tuskdesk-build\rustdesk-1.5.4" -ErrorAction SilentlyContinue
# optional: also wipe old LOCALAPPDATA cache if it exists
Remove-Item -Recurse -Force "$env:LOCALAPPDATA\tuskdesk-build" -ErrorAction SilentlyContinue

powershell -NoProfile -ExecutionPolicy Bypass -File .\client\overlay\Build-Tuskdesk.ps1
```

Результат: `client\vendor\tuskdesk-0.2.0-x86_64.exe`.

Нужны toolchain RustDesk (как в официальном Windows CI):

| Требование | Зачем |
| --- | --- |
| Flutter + Rust | `build.py --flutter --portable` |
| VS C++ / MSVC `link.exe` | линковка (не Git GNU `link`) |
| `VCPKG_ROOT` + static libs | libvpx/libyuv/opus/aom |
| **LLVM/Clang (`clang-cl` + `LIBCLANG_PATH`)** | **обязательно**: `webm-sys` (rustdesk-org/rust-webm) всегда передаёт `-fno-rtti -std=gnu++11 -fno-exceptions`; `cl.exe` отвечает D9002 и падает с exit 2 |

Перед `build.py` скрипт:
1. грузит `vcvars64`/`VsDevCmd` и проверяет, что первый `link` — MSVC;
2. проверяет `VCPKG_ROOT`;
3. ищет `clang-cl`, выставляет `CC`/`CXX`/`CC_*_msvc` на него, `CC_PREFER_CLANG_CL_OVER_MSVC=1`, и `LIBCLANG_PATH`.

LLVM (официальный путь, как CI `KyleMayes/install-llvm-action`, версия ~15+):
```powershell
# Installer: https://github.com/llvm/llvm-project/releases (LLVM-*-win64.exe)
# поставьте галку "Add LLVM to the system PATH", затем:
setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"
# новый shell:
where clang-cl
dir "$env:LIBCLANG_PATH\libclang.dll"
```
Альтернатива: VS Installer → Individual components → **C++ Clang Compiler for Windows**.

Ручная проверка линкера:
```powershell
where link
# OK:  ...\VC\Tools\MSVC\...\Hostx64\x64\link.exe
# BAD: ...\Git\usr\bin\link.exe
```
Если BAD — откройте **x64 Native Tools Command Prompt for VS** (или Developer PowerShell for VS) и запускайте `Build-Tuskdesk.ps1` оттуда.

Затем:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>"
```

Без этих трёх параметров (или заполненного `client\tusk-support.client.json`) упаковка падает с явной ошибкой. Результат: offline IExpress-обёртка и AGPL-архив `client\dist\Tuskdesk-0.2.0-source.zip`.
