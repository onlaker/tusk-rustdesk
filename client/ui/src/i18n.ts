export type UiLang = "ru" | "en";
export type UiRole = "customer" | "engineer";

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
  activationLabel: string;
  activationPlaceholder: string;
  activationHint: string;
  activationInvalid: string;
  activationLong: string;
  activationReady: string;
  activationFailed: string;
  activationRetry: string;
  activationComplete: string;
  clearCode: string;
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
  showCredentials: boolean;
};

const RU_CUSTOMER: UiCopy = {
  documentTitle: "Tuskdesk — Доступ для ТАСК",
  brandLine: "Доступ для ТАСК · TuskRobots",
  stepsAria: "Шаги установки",
  steps: [
    { n: 1, title: "Права администратора" },
    { n: 2, title: "Установка Tuskdesk" },
    { n: 3, title: "Служба" },
    { n: 4, title: "Активация" },
    { n: 5, title: "Сервер и белый список" },
    { n: 6, title: "Пароль" },
    { n: 7, title: "Готово" },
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
  leadError: "Проверьте сообщение ниже и повторите установку.",
  cardBody: "Параметры подключения к серверу ТАСК уже заданы.",
  adminNote: "Если Windows запросит разрешение, подтвердите установку.",
  installButton: "Установить Tuskdesk",
  activationLabel: "Код активации",
  activationPlaceholder: "Вставьте одноразовый код от ТАСК",
  activationHint: "Нужны 128 символов. Пробелы можно оставить.",
  activationInvalid: "Допустимы только цифры и латинские буквы A–F.",
  activationLong: "В коде больше 128 символов. Вставьте только один код.",
  activationReady: "Формат кода верный",
  activationFailed: "Не удалось активировать этот компьютер.",
  activationRetry: "Проверьте подключение к сети и вставьте код ещё раз. Если срок действия кода истёк, запросите новый у ТАСК.",
  activationComplete: "Активация уже прошла. Повторно вводить код не нужно.",
  clearCode: "Очистить код",
  waitingRights: "Права администратора",
  installGeneric: "Установка",
  waitingBarAria: "Ожидание подтверждения прав администратора",
  progressHintWaiting: "Полоса без процента, пока Windows не ответит на запрос.",
  progressHintCount: (index, total) => `${index} из ${total}. Остальные шаги ещё впереди.`,
  desktopNote: "Те же ID и пароль записаны на общем рабочем столе в файле «Доступ для ТАСК.txt».",
  passwordLabel: "Пароль",
  copyButton: "Скопировать",
  copiedNote: "Текст скопирован. Его можно вставить в сообщение.",
  retryButton: "Повторить установку",
  waitingAdmin: "Ждём подтверждения прав администратора.",
  continuing: "Установка продолжается.",
  stageRunning: (label) => `Сейчас выполняется шаг «${label}».`,
  stoppedFallback: "Установка остановилась. Повторите запуск.",
  resultMissing:
    "Установка сообщила о завершении, но новый файл с ID и паролем не появился. Повторите запуск.",
  launchFailed: "Не удалось запустить установку. Повторите запуск.",
  copyLine: (id, password) => `ID: ${id}\nПароль: ${password}`,
  rootMissing: "Не найден корень окна.",
  showCredentials: true,
};

const EN_CUSTOMER: UiCopy = {
  documentTitle: "Tuskdesk — Support Access",
  brandLine: "Tusk Support Access · TuskRobots",
  stepsAria: "Install steps",
  steps: [
    { n: 1, title: "Administrator rights" },
    { n: 2, title: "Installing Tuskdesk" },
    { n: 3, title: "Service" },
    { n: 4, title: "Activation" },
    { n: 5, title: "Server and allow list" },
    { n: 6, title: "Password" },
    { n: 7, title: "Done" },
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
  leadError: "Check the message below and try again.",
  cardBody: "The connection to the Tusk Support server is already configured.",
  adminNote: "If Windows asks for permission, approve the installation.",
  installButton: "Install Tuskdesk",
  activationLabel: "Activation code",
  activationPlaceholder: "Paste the one-time code from Tusk Support",
  activationHint: "Enter all 128 characters. Spaces are ignored.",
  activationInvalid: "Use only digits and the letters A–F.",
  activationLong: "The code is longer than 128 characters. Paste just one code.",
  activationReady: "Code format is correct",
  activationFailed: "This computer could not be activated.",
  activationRetry: "Check your network connection and paste the code again. If the code has expired, ask Tusk Support for a new one.",
  activationComplete: "Activation is complete. You don’t need to enter the code again.",
  clearCode: "Clear code",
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
  showCredentials: true,
};

const RU_ENGINEER: UiCopy = {
  ...RU_CUSTOMER,
  documentTitle: "Tuskdesk — Инженер",
  brandLine: "Инженер · TuskRobots",
  steps: [
    { n: 1, title: "Права администратора" },
    { n: 2, title: "Установка Tuskdesk" },
    { n: 3, title: "Служба" },
    { n: 4, title: "Активация" },
    { n: 5, title: "Сервер" },
    { n: 6, title: "Готово" },
  ],
  titleStart: "Установить Tuskdesk",
  titleResult: "Tuskdesk готов",
  leadStart: "Этот пакет предназначен для инженера. После установки вы сможете подключаться к компьютерам на площадках.",
  leadResult: "Откройте Tuskdesk и введите ID компьютера, к которому хотите подключиться.",
  desktopNote: "",
  resultMissing: "Установка сообщила о завершении, но подтверждение не появилось. Повторите запуск.",
  showCredentials: false,
};

const EN_ENGINEER: UiCopy = {
  ...EN_CUSTOMER,
  documentTitle: "Tuskdesk — Engineer",
  brandLine: "Engineer · TuskRobots",
  steps: [
    { n: 1, title: "Administrator rights" },
    { n: 2, title: "Installing Tuskdesk" },
    { n: 3, title: "Service" },
    { n: 4, title: "Activation" },
    { n: 5, title: "Server" },
    { n: 6, title: "Done" },
  ],
  titleStart: "Install Tuskdesk",
  titleResult: "Tuskdesk is ready",
  leadStart: "This package is for engineers. After installation you can connect to computers at customer sites.",
  leadResult: "Open Tuskdesk and enter the ID of the computer you want to connect to.",
  desktopNote: "",
  resultMissing: "Install reported completion, but confirmation did not appear. Run it again.",
  showCredentials: false,
};

export function copyFor(lang: UiLang, role: UiRole = "customer"): UiCopy {
  if (role === "engineer") {
    return lang === "en" ? EN_ENGINEER : RU_ENGINEER;
  }
  return lang === "en" ? EN_CUSTOMER : RU_CUSTOMER;
}

export function parseUiLang(raw: string | null | undefined): UiLang {
  const v = (raw ?? "").trim().toLowerCase();
  return v === "en" ? "en" : "ru";
}

export function parseUiRole(raw: string | null | undefined): UiRole {
  const v = (raw ?? "").trim().toLowerCase();
  return v === "engineer" ? "engineer" : "customer";
}
