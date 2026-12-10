# Tuskdesk / RustDesk на VPS Support Hub

Отдельный Compose-стек: `hbbs` (сведение клиентов) и `hbbr` (relay). Своя сеть `rustdesk`, без общей сети с Hub. PostgreSQL остаётся на `127.0.0.1` самого сервера, из контейнера этот адрес недоступен.

Образ зафиксирован: `rustdesk/rustdesk-server` **1.1.16**, linux/amd64.

Клиент площадки: **Tuskdesk 0.2.0** — overlay-rebuild официального RustDesk **1.5.4** (pin в `client/overlay/upstream.pin`).

## Что уже выставлено

- Один ключ на обоих сервисах (`-k _`). Пустой ключ relay не используется. Пара появляется в `data/` при первом старте `hbbs`. Приватный файл `data/id_ed25519` остаётся на сервере.
- Принудительный relay выключен (`ALWAYS_USE_RELAY=N`).
- Потолок relay: 40 Мбит/с на соединение и 40 Мбит/с на все соединения.
- Наружу не отдаются порты 21118, 21119 и консоль 21114.
- `hbbr` в профиле `relay`. Обычный `docker compose up` поднимает только `hbbs`, чтобы relay не создал второй ключ на пустом каталоге.

## Установка на VPS

Скопируйте этот каталог на сервер, например в `/opt/rustdesk-server`. На сервере:

```sh
sh scripts/up.sh
sh scripts/check-bind.sh
```

`up.sh` поднимает `hbbs`, дожидается `data/id_ed25519.pub`, затем поднимает `hbbr`, и печатает публичный ключ.

Проверка на VPS:

```sh
ss -lntu | grep -E '2111[5-7]'
```

Должны слушаться `0.0.0.0:21115`, `0.0.0.0:21116` (tcp и udp) и `0.0.0.0:21117`. Портов 21118 и 21119 быть не должно. Hub на `127.0.0.1:3000` и PostgreSQL на `127.0.0.1:5432` этот стек не трогает.

## Файл для клиента (Tuskdesk 0.2.0)

На площадку уходит `client\dist\Tuskdesk.exe` (дублируется как `Tusk-Support.exe` для совместимости) **и** рядом `client\dist\Tuskdesk-0.2.0-source.zip` (AGPL Corresponding Source).

Человек на площадке запускает EXE и видит окно установщика: шаги, ход установки, затем ID и пароль. Windows один раз спрашивает права администратора. Тот же текст лежит на общем рабочем столе в `Доступ для ТАСК.txt`. IP, ключ и белый список он не вводит.

Сборка на машине с Windows. **`New-TuskSupportClient.ps1` без аргументов не работает**, пока не заполнен `client\tusk-support.client.json` (файл в `.gitignore`; образец рядом). Нужны три значения с вашего VPS:

| Параметр | Откуда |
| --- | --- |
| `-ServerIp` | публичный IPv4 VPS (не `127.0.0.1` / `0.0.0.0`) |
| `-PublicKey` | одна строка из `data\id_ed25519.pub` после `scripts/up.sh` |
| `-EngineerId` | ваш RustDesk ID инженера (белый список) |

```powershell
# из корня репо; подставьте свои значения (в репозитории их нет)
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\overlay\Build-Tuskdesk.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\client\New-TuskSupportClient.ps1 `
  -ServerIp <публичный-IPv4-VPS> `
  -PublicKey "<строка-из-data\id_ed25519.pub>" `
  -EngineerId "<ваш-rustdesk-id>"
```

Либо скопируйте `client\tusk-support.client.json.example` → `client\tusk-support.client.json`, заполните `serverIp` / `publicKey` / `engineerId`, и тогда можно снова `.\New-TuskSupportClient.ps1` без args.

`Build-Tuskdesk.ps1` клонирует pin в **`%SystemDrive%\tuskdesk-build\rustdesk-1.5.4`** (ASCII-only; не `%LOCALAPPDATA%`), грузит VS x64 env (`vcvars64`), проверяет MSVC `link`, `VCPKG_ROOT` и **LLVM `clang-cl` + `LIBCLANG_PATH`**, накладывает overlay и собирает `client\vendor\tuskdesk-0.2.0-x86_64.exe`. Override: `-WorkRoot` / `$env:TUSKDESK_BUILD_ROOT`.

Почему LLVM обязателен: `webm-sys` (rustdesk-org/rust-webm на RustDesk 1.5.4) всегда передаёт GCC-флаги в C++; `cl.exe` их не принимает (D9002 → exit 2). Скрипт форсирует `clang-cl` (как Windows CI RustDesk с LLVM). Установка: [LLVM releases](https://github.com/llvm/llvm-project/releases) → `setx LIBCLANG_PATH "C:\Program Files\LLVM\bin"`, либо компонент VS **C++ Clang Compiler for Windows**. При `link: extra operand` — **x64 Native Tools Command Prompt for VS**.

`New-TuskSupportClient.ps1` упаковывает этот EXE + `tuskdesk-lock.json` + `install.ps1` в текущий offline IExpress/Tauri wrapper и пишет AGPL-архив. Окно установщика при отсутствии артефакта само вызывает `client\ui\scripts\Build-TuskSupport.ps1` (Node.js 20+, Rust, MSVC/lld). Пароль хранится в `C:\ProgramData\Tuskdesk`.

### Поведение установщика

| Состояние машины | Поведение |
| --- | --- |
| Чистая | Ставит Tuskdesk 0.2.0 |
| Уже Tuskdesk той же версии | Не переустанавливает бинарник; обновляет сервер/белый список/пароль; сообщает, что версия актуальная |
| Tuskdesk старше | Upgrade in place |
| Tuskdesk новее | Стоп с сообщением |
| Tuskdesk, версию не прочитать | Стоп |
| Обычный RustDesk | Стоп: удалите RustDesk, затем повторите |

Сервер и ключ зашиты в `tuskdesk-lock.json` и поднимаются в `OVERWRITE_SETTINGS` — смена через штатный UI недоступна. In-app auto-update выключен. About: `Tuskdesk 0.2.0 · на базе RustDesk 1.5.4`.

На площадке ничего не скачивается. Приватный ключ в файл не входит. Иконки и тема Tuskdesk (navy/white) — в `client/overlay/brand/`. Code signing и свой update-канал — вне этого релиза.

### Приёмка (кратко)

1. Чистая Windows → установка → ID/пароль → подключение разрешённого инженера; чужой ID не проходит.
2. Машина с обычным RustDesk → установщик останавливается с понятным сообщением.
3. Повтор на уже установленном Tuskdesk 0.2.0 → без переустановки бинарника.
4. Перезагрузка → п.1 снова.
5. Сервер ТАСК недоступен → клиент не уходит на публичный RustDesk.
6. Рядом с EXE есть `Tuskdesk-0.2.0-source.zip`.
