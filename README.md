# Tuskdesk / RustDesk на VPS Support Hub

Отдельный Compose-стек: `hbbs` (сведение клиентов) и `hbbr` (relay). Своя сеть `rustdesk`, без общей сети с Hub. PostgreSQL остаётся на `127.0.0.1` самого сервера, из контейнера этот адрес недоступен.

Сервер — форк `rustdesk-server` **1.1.16** в `server/`, образ собирается из этого каталога. linux/amd64.

Клиент площадки: **Tuskdesk 0.3.0** — overlay-rebuild официального RustDesk **1.5.4** (pin в `client/overlay/upstream.pin`) с ключом установки и активацией.

## Что уже выставлено

- Один ключ на обоих сервисах (`-k _`). Пустой ключ relay не используется. Пара появляется в `data/` при первом старте `hbbs`. Приватный файл `data/id_ed25519` остаётся на сервере.
- Пилот всегда идёт через relay (`ALWAYS_USE_RELAY=Y`).
- Потолок relay: 40 Мбит/с на соединение и 40 Мбит/с на все соединения.
- Наружу не отдаются порты 21118, 21119 и консоль 21114.
- Активация — отдельный HTTPS на порту **8443**. Let's Encrypt: положите сертификат в `TUSKDESK_TLS_CERT` / `TUSKDESK_TLS_KEY` до `up.sh`. Иначе `up.sh` пишет самоподписанный сертификат и печатает его SHA-256 для lock-файла.
- Реестр установок: `data/devices.sqlite`. Hub Postgres не используется.
- `hbbr` и activation в профиле `relay`. Обычный `docker compose up` поднимает только `hbbs`, чтобы relay не создал второй ключ на пустом каталоге.
- Стоковый клиент с IP и pubkey на этом инстансе не регистрируется. Уже активированная установка продолжает работать, если API активации недоступен.
- Код активации выдаёт только оператор: `docker compose --profile relay exec activation tuskdesk-auth issue --role customer --label SITE`. Код одноразовый, 8 часов, в пакет не кладётся. Роль пакета (`expected_role`) проверяется на сервере до погашения кода. Отзыв: `tuskdesk-auth revoke --id ID` или `--pk HEX`. Отзыв сигналит открытый relay остановиться и закрыть оба TCP (не только удаляет запись из LIVE); цель — в пределах ~1 с после обнаружения revoke.
- Ключ установки `C:\ProgramData\Tuskdesk\install.sk`: ACL SYSTEM + Administrators full; LocalService и Users read. Users не пишут ключ. `password.txt` остаётся только у SYSTEM и Administrators.

## Установка на VPS

Скопируйте этот каталог на сервер, например в `/opt/rustdesk-server`. На сервере:

```sh
sh scripts/up.sh
sh scripts/check-bind.sh
```

`up.sh` собирает образ, поднимает `hbbs`, дожидается `data/id_ed25519.pub`, затем поднимает `hbbr` и HTTPS активации. Печатает публичный ключ и отпечаток сертификата активации. Приватные ключи и неиспользованные коды не печатает.

Проверка на VPS:

```sh
ss -lntu | grep -E '2111[5-7]'
```

Должны слушаться `0.0.0.0:21115`, `0.0.0.0:21116` (tcp и udp), `0.0.0.0:21117` и `0.0.0.0:8443`. Портов 21118 и 21119 быть не должно. Hub на `127.0.0.1:3000` и PostgreSQL на `127.0.0.1:5432` этот стек не трогает.

Этот репозиторий сам на VPS не выкатывается. Cutover — отдельный шаг после приёмки: остановить открытый стек и поднять этот Compose на тех же портах.

## Файл для клиента (Tuskdesk 0.3.0)

На площадку уходит **customer**-пакет `client\dist\Tuskdesk.exe` (дублируется как `Tusk-Support.exe` для совместимости; EN: `Tuskdesk-en.exe`) **и** рядом `client\dist\Tuskdesk-0.3.0-source.zip` (AGPL Corresponding Source).

Для ноутбука инженера — отдельный пакет `-Role engineer` → `client\dist\Tuskdesk-engineer.exe` (EN: `Tuskdesk-engineer-en.exe`): тот же lock сервера, **без** белого списка и **без** карточки ID/пароля.

Человек на площадке (customer) запускает EXE и видит окно установщика: шаги, ход установки, затем ID и пароль. Windows один раз спрашивает права администратора. Тот же текст лежит на общем рабочем столе в `Доступ для ТАСК.txt`. IP, ключ и белый список он не вводит.

Сборка на машине с Windows. **`New-TuskSupportClient.ps1` без аргументов не работает**, пока не заполнен `client\tusk-support.client.json` (файл в `.gitignore`; образец рядом).

| Параметр | Откуда |
| --- | --- |
| `-ServerIp` | публичный IPv4 VPS (не `127.0.0.1` / `0.0.0.0`) |
| `-PublicKey` | одна строка из `data\id_ed25519.pub` после `scripts/up.sh` |
| `-EngineerId` | один или несколько RustDesk ID через запятую (пробелы ок) — белый список; **только** `-Role customer` |
| `-Language` | `ru` (по умолчанию) или `en` |
| `-Role` | `customer` (по умолчанию) или `engineer` |
| `-SkipAgplArchive` | только EXE; пропуск AGPL zip (если clone к github.com падает по TLS/schannel) |

```powershell
# из корня репо; подставьте свои значения (в репозитории их нет)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\overlay\Build-Tuskdesk.ps1

# Customer RU (площадка); несколько инженеров: -EngineerId "id1,id2"
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>"

# Customer EN
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>" `
  -Language en

# Engineer RU (без whitelist / без ID+password card)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -Role engineer

# Engineer EN
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -Role engineer `
  -Language en

# Только EXE (если AGPL clone к github.com падает: schannel / SSL/TLS)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>" `
  -SkipAgplArchive
```

После успешного pack EXE сбой AGPL zip больше не валит всю упаковку (warning + continue). Архив можно собрать отдельно позже: `.\client\scripts\New-AgplArchive.ps1` (переиспользует `%SystemDrive%\tuskdesk-build\rustdesk-1.5.4`, если pin совпадает).

Подробнее: `client/README.md`. Либо скопируйте `client\tusk-support.client.json.example` → `client\tusk-support.client.json`, заполните поля (для engineer `engineerId` не нужен), и тогда можно снова `.\New-TuskSupportClient.ps1` без args.

`Build-Tuskdesk.ps1` клонирует pin в **`%SystemDrive%\tuskdesk-build\rustdesk-1.5.4`** (ASCII-only; не `%LOCALAPPDATA%`), грузит VS x64 env (`vcvars64`), проверяет MSVC `link` (новейший toolset), `VCPKG_ROOT`, **`LIBCLANG_PATH`**, патчит **webm-sys под MSVC `cl`**, генерит **Flutter Rust bridge** (`flutter_rust_bridge_codegen` **1.80.1**, как `bridge.yml`), накладывает overlay и собирает `client\vendor\tuskdesk-0.3.0-x86_64.exe`. Override: `-WorkRoot` / `$env:TUSKDESK_BUILD_ROOT`.

`webm-sys` upstream всегда шлёт GCC-флаги → D9002 на `cl.exe` (патчим checkout; **не** форсим `CC=clang-cl`). `bridge_generated.rs` в gitignore — без codegen будет E0583. LLVM для **bindgen**; Flutter на PATH. При `link: extra operand` — **x64 Native Tools Command Prompt for VS**.

`New-TuskSupportClient.ps1` упаковывает этот EXE + `tuskdesk-lock.json` + `install.ps1` в текущий offline IExpress/Tauri wrapper и пишет AGPL-архив. Временный TLS/clone сбой к `github.com/rustdesk/rustdesk` при AGPL не отменяет уже собранный EXE (см. `-SkipAgplArchive` выше). Окно установщика при отсутствии артефакта само вызывает `client\ui\scripts\Build-TuskSupport.ps1` (Node.js 20+, Rust, MSVC/lld). Пароль хранится в `C:\ProgramData\Tuskdesk`.

### CI (GitHub Actions)

На изменения client/UI packer'а workflow **Client packs** выборочно пересобирает EXE (EN-only / engineer-only / все) через path filters. Tauri setup собирается на `windows-latest`. Полный Flutter vendor (`Build-Tuskdesk.ps1`) — отдельный workflow **Vendor overlay** (вручную или с repo variable `TUSKDESK_CI_VENDOR=1`); без готового `client/vendor/*.exe` (cache / secret `TUSKDESK_VENDOR_URL`) упаковка в CI пропускается. CI печёт только TEST-NET placeholders (`*-ci-placeholder`); боевые IP/ключ/engineer id — только локальная упаковка, не Actions artifacts. Подробно для Анны: `client/ci/README.md`.

### Поведение установщика

| Состояние машины | Поведение |
| --- | --- |
| Чистая | Ставит Tuskdesk 0.3.0 |
| Уже Tuskdesk той же версии | Не переустанавливает бинарник; обновляет сервер/белый список/пароль; сообщает, что версия актуальная |
| Tuskdesk старше | Upgrade in place |
| Tuskdesk новее | Стоп с сообщением |
| Tuskdesk, версию не прочитать | Стоп |
| Обычный RustDesk | Ставит Tuskdesk рядом (не удаляет и не правит RustDesk) |

Сервер и ключ зашиты в `tuskdesk-lock.json` и поднимаются в `OVERWRITE_SETTINGS` — смена через штатный UI недоступна. In-app auto-update выключен. About: `Tuskdesk 0.3.0 · на базе RustDesk 1.5.4`.

На площадке ничего не скачивается. Приватный ключ в файл не входит. Иконки и тема Tuskdesk (navy/white) — в `client/overlay/brand/`. Code signing и свой update-канал — вне этого релиза.

### Приёмка (кратко)

1. Чистая Windows → установка → ID/пароль совпадают с окном Tuskdesk (постоянный пароль) → после карточки открывается клиент → подключение разрешённого инженера; чужой ID не проходит.
2. Машина с обычным RustDesk → Tuskdesk ставится рядом; службы/конфиги не пересекаются.
3. Повтор на уже установленном Tuskdesk 0.3.0 → без переустановки бинарника.
4. Перезагрузка → п.1 снова.
5. Сервер ТАСК недоступен → клиент не уходит на публичный RustDesk.
6. Рядом с EXE есть `Tuskdesk-0.3.0-source.zip`.
