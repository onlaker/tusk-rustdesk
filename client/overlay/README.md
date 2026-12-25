# Tuskdesk overlay (RustDesk 1.5.4)

Неглубокий rebuild официального тега RustDesk под продукт **Tuskdesk 0.3.0**.

## Pin

См. `upstream.pin`:

- tag `1.5.4` / commit `244a2dc3e66453747902824b618f5a73dfd17d80`
- `hbb_common` `4aa4ed26519b15ede45ca3fa5b955c687b4cd3ae`
- product version `0.3.0` (протокол/`crate::VERSION` остаётся `1.5.4`)

## Что меняет overlay

1. `APP_NAME` / ProductName → **Tuskdesk** (отдельный product id от обычного RustDesk), включая Flutter `Runner.rc` FileVersionInfo (не только Cargo winres).
2. Пустой `RENDEZVOUS_SERVERS` — нет отката на публичный `rs-ny.rustdesk.com`.
3. `tuskdesk-lock.json` рядом с EXE → `OVERWRITE_SETTINGS` (server / relay / key); штатный UI их не меняет.
4. Auto-update выключен: `APP_NAME != RustDesk` → `is_custom_client()`; плюс `enable-check-update=N` в lock.
5. About: `Tuskdesk 0.3.0 · на базе RustDesk 1.5.4` + AGPL / контакт ТАСК (баннер navy).
6. `DisplayVersion` / winres ProductVersion = `0.3.0`.
7. Visual polish: иконки из `brand/` → `res/`, `flutter/assets/icon.svg`, и `flutter/windows/runner/resources/app_icon.ico` (taskbar/window); тема Flutter `MyTheme` navy `#033988`.
8. Протокол 0.3.0: ключ установки в `C:\ProgramData\Tuskdesk\install.sk` (ACL: SYSTEM и Administrators full; LocalService и Users read; Users не пишут; ACL перенакладывается при upgrade и при загрузке ключа), challenge-response на hbbs, grant на hbbr. Код активации в lock и в пакет не входит. В POST `/v1/activate` уходит `expected_role` в подписи; сервер сверяет до погашения кода. Команда: `Tuskdesk.exe --tuskdesk-activate CODE --role customer|engineer`.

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

Результат: `client\vendor\tuskdesk-0.3.0-x86_64.exe`.

Нужны toolchain RustDesk (как в официальном Windows CI):

| Требование | Зачем |
| --- | --- |
| Flutter + Rust | `build.py --flutter --portable` (Flutter ~3.24.5 как CI x64) |
| VS C++ / MSVC `cl.exe` + `link.exe` | C/C++ crates + линковка (не Git GNU `link`) |
| `VCPKG_ROOT` + static libs | libvpx/libyuv/opus/aom |
| **LLVM `LIBCLANG_PATH` (libclang.dll)** | bindgen; **не** форсим `CC=clang-cl` |
| **`flutter_rust_bridge_codegen` 1.80.1** | генерит gitignored `src/bridge_generated.rs` (как `bridge.yml`) |

`webm-sys` (rustdesk-org/rust-webm) в upstream всегда передаёт `-fno-rtti -std=gnu++11 -fno-exceptions` → `cl.exe` D9002.  
Скрипт после `cargo fetch --locked` **патчит** `build.rs` в Cargo git checkout (`patches/webm-sys-build.rs`), чтобы `cl.exe` собирал webm-sys без смены lockfile. Глобальный `CC=clang-cl` ломает `dylib_virtual_display` (`IddController.c`, format-security) — его **не** выставляем.

Перед `build.py` скрипт:
1. грузит `vcvars64`/`VsDevCmd`, проверяет MSVC `link` (новейший toolset);
2. проверяет `VCPKG_ROOT`;
3. выставляет `LIBCLANG_PATH`, **сбрасывает** принудительный `CC`/`CXX`=clang-cl;
4. `cargo fetch --locked` + патч webm-sys `build.rs` под MSVC `cl`;
5. ставит при необходимости `cargo-expand` **1.0.95** и `flutter_rust_bridge_codegen` **1.80.1** (`--features uuid`), делает `flutter pub get`, затем codegen → `src/bridge_generated.rs` (иначе E0583 / IntoIntoDart).

LLVM (bindgen, как CI):
```powershell
# Installer: https://github.com/llvm/llvm-project/releases (LLVM-*-win64.exe)
setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"
# новый shell:
dir "$env:LIBCLANG_PATH\libclang.dll"
```
Альтернатива: VS → Individual components → **C++ Clang Compiler for Windows**.

Ручная проверка линкера/компилятора:
```powershell
where link
where cl
# OK:  оба из одного новейшего ...\VC\Tools\MSVC\<ver>\bin\Hostx64\x64\
# BAD: ...\Git\usr\bin\link.exe
# BAD: cl из 14.44.*, а INCLUDE/STL из 14.52.*  -> STL1001 Unexpected compiler version
```
Скрипт сам выбирает **новейший** toolset и ставит его bin первым в PATH (`-vcvars_ver=...`).  
Если BAD — **x64 Native Tools Command Prompt for VS**, либо вручную поставьте `...\MSVC\<newest>\bin\HostX64\x64` раньше старых версий.

Затем:

```powershell
# Customer (площадка) — нужен -EngineerId
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>"   # или "id1,id2"

# Engineer — без whitelist / без ID+password card
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -Role engineer
```

Без `-ServerIp`/`-PublicKey` (и `-EngineerId` для customer) или заполненного `client\tusk-support.client.json` упаковка падает с явной ошибкой. Результат: offline IExpress-обёртка (`Tuskdesk.exe` / `Tuskdesk-engineer.exe` / `-en` варианты) и AGPL-архив `client\dist\Tuskdesk-0.3.0-source.zip`. Если нужен только EXE (clone AGPL к github.com падает по TLS): добавьте `-SkipAgplArchive`. См. `client/README.md`.
