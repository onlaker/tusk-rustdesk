export type UiLang = "ru" | "en";

export type UiCopy = {
  documentTitle: string;
  brandLine: string;
  stepsAria: string;
  steps: readonly { n: number; title: string }[];
  stepDone: string;
  stepCurrent: string;
  stepError: string;
  stepAhead: string;
  titleStart: string;
  titleProgress: string;
  titleResult: string;
  titleError: string;
  leadStart: string;
  leadResult: string;
  leadError: string;
  cardBody: string;
  adminNote: string;
  installButton: string;
  waitingRights: string;
  installGeneric: string;
  waitingBarAria: string;
  progressHintWaiting: string;
  progressHintCount: (index: number, total: number) => string;
  desktopNote: string;
  passwordLabel: string;
  copyButton: string;
  copiedNote: string;
  retryButton: string;
  waitingAdmin: string;
  continuing: string;
  stageRunning: (label: string) => string;
  stoppedFallback: string;
  resultMissing: string;
  launchFailed: string;
  copyLine: (id: string, password: string) => string;
  rootMissing: string;
};

const RU: UiCopy = {
  documentTitle: "Tuskdesk — Доступ для ТАСК",
  brandLine: "Доступ для ТАСК · TuskRobots",
  stepsAria: "Шаги установки",
  steps: [
    { n: 1, title: "Права администратора" },
    { n: 2, title: "Установка Tuskdesk" },
    { n: 3, title: "Служба" },
    { n: 4, title: "Сервер и белый список" },
    { n: 5, title: "Пароль" },
    { n: 6, title: "Готово" },
  ],
  stepDone: "Готово",
  stepCurrent: "Сейчас",
  stepError: "Остановка",
  stepAhead: "Дальше",
  titleStart: "Установить доступ",
  titleProgress: "Идёт установка",
  titleResult: "Доступ готов",
  titleError: "Установка не завершилась",
  leadStart:
    "На этот компьютер будет установлен удалённый доступ для сотрудника ТАСК. В конце на экране появятся ID и пароль.",
  leadResult: "Отправьте эти данные нам. Другие настройки не нужны.",
  leadError: "Повторите установку. Этот запуск не закончился.",
  cardBody:
    "Tuskdesk, служба и подключение к серверу ТАСК ставятся сами. Адрес, ключ и белый список вводить не нужно.",
  adminNote: "Windows запросит права администратора.",
  installButton: "Установить Tuskdesk",
  waitingRights: "Права администратора",
  installGeneric: "Установка",
  waitingBarAria: "Ожидание подтверждения прав администратора",
  progressHintWaiting: "Полоса без процента, пока Windows не ответит на запрос.",
  progressHintCount: (index, total) => `${index} из ${total}. Остальные шаги ещё впереди.`,
  desktopNote: "Те же ID и пароль записаны на общем рабочем столе в файле «Доступ для ТАСК.txt».",
  passwordLabel: "Пароль",
  copyButton: "Скопировать",
  copiedNote: "Текст скопирован. Его можно вставить в сообщение.",
  retryButton: "Повторить",
  waitingAdmin: "Ждём подтверждения прав администратора.",
  continuing: "Установка продолжается.",
  stageRunning: (label) => `Сейчас выполняется шаг «${label}».`,
  stoppedFallback: "Установка остановилась. Повторите запуск.",
  resultMissing:
    "Установка сообщила о завершении, но новый файл с ID и паролем не появился. Повторите запуск.",
  launchFailed: "Не удалось запустить установку. Повторите запуск.",
  copyLine: (id, password) => `ID: ${id}\nПароль: ${password}`,
  rootMissing: "Не найден корень окна.",
};

const EN: UiCopy = {
  documentTitle: "Tuskdesk — Support Access",
  brandLine: "Tusk Support Access · TuskRobots",
  stepsAria: "Install steps",
  steps: [
    { n: 1, title: "Administrator rights" },
    { n: 2, title: "Installing Tuskdesk" },
    { n: 3, title: "Service" },
    { n: 4, title: "Server and allow list" },
    { n: 5, title: "Password" },
    { n: 6, title: "Done" },
  ],
  stepDone: "Done",
  stepCurrent: "Now",
  stepError: "Stopped",
  stepAhead: "Next",
  titleStart: "Install access",
  titleProgress: "Installing",
  titleResult: "Access is ready",
  titleError: "Install did not finish",
  leadStart:
    "This computer will get remote access for a Tusk Support engineer. At the end you will see an ID and password.",
  leadResult: "Send these details to us. No other settings are required.",
  leadError: "Run the installer again. This run did not finish.",
  cardBody:
    "Tuskdesk, the service, and the link to the Tusk Support server are installed for you. You do not enter address, key, or allow list.",
  adminNote: "Windows will ask for administrator approval.",
  installButton: "Install Tuskdesk",
  waitingRights: "Administrator rights",
  installGeneric: "Install",
  waitingBarAria: "Waiting for administrator approval",
  progressHintWaiting: "No percent yet while Windows waits for approval.",
  progressHintCount: (index, total) => `${index} of ${total}. Remaining steps are still ahead.`,
  desktopNote: 'The same ID and password are saved on the shared desktop as "Tusk Support Access.txt".',
  passwordLabel: "Password",
  copyButton: "Copy",
  copiedNote: "Copied. You can paste this into a message.",
  retryButton: "Retry",
  waitingAdmin: "Waiting for administrator approval.",
  continuing: "Install is continuing.",
  stageRunning: (label) => `Running step “${label}”.`,
  stoppedFallback: "Install stopped. Run it again.",
  resultMissing:
    "Install reported completion, but a new ID and password file did not appear. Run it again.",
  launchFailed: "Could not start install. Run it again.",
  copyLine: (id, password) => `ID: ${id}\nPassword: ${password}`,
  rootMissing: "Window root was not found.",
};

export function copyFor(lang: UiLang): UiCopy {
  return lang === "en" ? EN : RU;
}

export function parseUiLang(raw: string | null | undefined): UiLang {
  const v = (raw ?? "").trim().toLowerCase();
  return v === "en" ? "en" : "ru";
}
