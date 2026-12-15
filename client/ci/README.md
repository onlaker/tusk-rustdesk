# Client pack CI (для Анны)

GitHub Actions собирает **окно установщика (Tauri)** и **упаковывает EXE** выборочно по изменённым путям.  
Полный Flutter/vendor rebuild (`Build-Tuskdesk.ps1`) **не** гоняется на каждый push — он слишком тяжёлый для обычного `windows-latest`.

## Workflows

| Workflow | Файл | Когда |
| --- | --- | --- |
| **Client packs** | `.github/workflows/client-packs.yml` | push/PR по pack/UI путям; или **Run workflow** с выбором packs |
| **Vendor overlay** | `.github/workflows/vendor-overlay.yml` | вручную (`confirm=rebuild-vendor`) или push по `client/overlay/**` **только если** задана repo variable `TUSKDESK_CI_VENDOR=1` |

## Какие EXE бывают

| Pack id | Флаги packager | Артефакт |
| --- | --- | --- |
| `customer-ru` | customer + ru | `Tuskdesk.exe` (+ legacy `Tusk-Support.exe` локально) |
| `customer-en` | customer + en | `Tuskdesk-en.exe` |
| `engineer-ru` | engineer + ru | `Tuskdesk-engineer.exe` |
| `engineer-en` | engineer + en | `Tuskdesk-engineer-en.exe` |

## Path → какие EXE (триггер-матрица)

Подробности фильтров: `path-filters.md`.

| Что изменили | Что пересоберёт CI |
| --- | --- |
| `client/ui/**` (Tauri/React) | Tauri setup + **все 4** packs |
| `client/install.ps1`, `New-TuskSupportClient.ps1`, `client/scripts/**` | **все 4** packs (+ Tauri, он нужен упаковщику) |
| только `client/ci/triggers/en/**` | `Tuskdesk-en.exe` + `Tuskdesk-engineer-en.exe` |
| только `client/ci/triggers/engineer/**` | `Tuskdesk-engineer.exe` + `Tuskdesk-engineer-en.exe` |
| оба trigger-каталога | EN customer + оба engineer |
| только `client/overlay/**` | **не** этот workflow → см. Vendor overlay |
| только CI docs (`client/ci/README.md`, …) | ничего не собирает |

Строки EN и RU сейчас лежат в **одних** файлах (`install.ps1`, `ui/src/i18n.ts`). Правка этих файлов = **shared** → все packs.  
Узкий EN-only / engineer-only без правки shared: положите любой файл в `client/ci/triggers/en/` или `…/engineer/` (или Run workflow → packs = `en` / `engineer`).

## Secrets / placeholders

**CI всегда печёт только placeholders** и заливает артефакты `*-ci-placeholder`. Боевой IP / ключ / engineer id в Actions **не** подставляются — даже если в репозитории когда-то лежали secrets `TUSKDESK_SERVER_IP` / `TUSKDESK_PUBLIC_KEY` / `TUSKDESK_ENGINEER_ID` (workflow их больше не читает). После публикации репо артефакты Actions широко доступны; site packs остаются **локальными / private**.

Placeholder bake (всегда в CI):

- IP `203.0.113.10` (TEST-NET)
- PublicKey = Base64 от 32 нулевых байт
- EngineerId `CIENG01`

Артефакты: `Tuskdesk-en.exe-ci-placeholder` и т.п. — **не для площадки**.

| Secret | Зачем |
| --- | --- |
| `TUSKDESK_VENDOR_URL` | (опционально) HTTP(S) URL готового `tuskdesk-*-x86_64.exe`, если нет cache. CI качает через **`Invoke-WebRequest`** (не `gh` / не `curl`). Для **private** GitHub Release ставьте **API asset URL**: `https://api.github.com/repos/<owner>/<repo>/releases/assets/<id>` — workflow добавляет `Authorization: Bearer ${{ github.token }}` и `Accept: application/octet-stream`. `browser_download_url` (`…/releases/download/…`) для private repo с `IWR` обычно **не** работает. Внешний URL без auth (SAS и т.п.) тоже ок. Пример: release tag `vendor-0.2.0` (CI vendor, не клиентский инсталлятор). Значение только через `${{ secrets.TUSKDESK_VENDOR_URL }}` — никогда inline в YAML. |

### Боевые packs (площадка) — только локально

Собирайте на машине Анны / private runner с client JSON или аргументами packager (`New-TuskSupportClient.ps1 -ServerIp … -PublicKey … -EngineerId …`). Не загружайте получившиеся EXE в публичные Actions artifacts.

Опционально: удалите неиспользуемые repo secrets `TUSKDESK_SERVER_IP` / `TUSKDESK_PUBLIC_KEY` / `TUSKDESK_ENGINEER_ID`, если они ещё заданы — CI их игнорирует.

## Vendor (Flutter) — честно

Упаковка **требует** уже собранный `client/vendor/tuskdesk-0.2.0-x86_64.exe` (gitignore).

CI ищет его так:

1. cache `tuskdesk-vendor-<hash overlay>` (кладёт workflow Vendor overlay);
2. иначе download из `TUSKDESK_VENDOR_URL`;
3. иначе pack **пропускается** с артефактом `pack-skipped-*.txt` (Tauri при этом всё равно может собраться).

Stock `windows-latest` обычно **без** Flutter 3.24.5 + vcpkg static + `LIBCLANG_PATH`. Vendor job на GA часто упадёт, пока нет self-hosted Windows builder или заранее залитого vendor URL/cache.  
Локально по-прежнему: `client/overlay/Build-Tuskdesk.ps1` → затем `New-TuskSupportClient.ps1`.

## Ручной прогон

Actions → **Client packs** → Run workflow:

- `packs`: `auto` | `all` | `en` | `engineer` | один pack id  
- `rebuild_tauri`: принудительно пересобрать окно

Actions → **Vendor overlay** → Run workflow → `confirm` = `rebuild-vendor`.

## Code signing

Подпись Authenticode **вне** этого CI (как в корневом README). Артефакты CI не подписаны.
