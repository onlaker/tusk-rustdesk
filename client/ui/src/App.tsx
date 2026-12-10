import { invoke } from "@tauri-apps/api/core";
import { useEffect, useRef, useState } from "react";

type Phase = "start" | "progress" | "result" | "error";

type Progress = {
  index: number;
  total: number;
  id: string;
  label: string;
  detail?: string | null;
};

type Credentials = {
  id: string;
  password: string;
  mtime_ms: number;
  len: number;
};

type StatusSnap = {
  progress: Progress | null;
  result: Credentials | null;
};

type BeginPayload = {
  result_mtime_ms: number | null;
  result_len: number | null;
};

const STEPS = [
  { n: 1, title: "Права администратора" },
  { n: 2, title: "Установка RustDesk" },
  { n: 3, title: "Служба" },
  { n: 4, title: "Сервер и белый список" },
  { n: 5, title: "Пароль" },
  { n: 6, title: "Готово" },
] as const;

function percent(index: number, total: number): number {
  if (total <= 0) return 0;
  const clamped = Math.min(Math.max(index, 0), total);
  return Math.round((clamped * 100) / total);
}

function ensureSentence(text: string): string {
  const trimmed = text.trim();
  if (!trimmed) return "Установка остановилась. Повторите запуск.";
  return /[.!?…]$/.test(trimmed) ? trimmed : `${trimmed}.`;
}

function errorSentence(progress: Progress | null, fallback: string): string {
  const detail = progress?.detail?.trim();
  if (detail) return ensureSentence(detail);
  const label = progress?.label?.trim();
  if (label) return ensureSentence(label);
  return ensureSentence(fallback);
}

function stageSentence(progress: Progress | null, waiting: boolean): string {
  if (waiting || !progress) {
    return "Ждём подтверждения прав администратора.";
  }
  const label = progress.label.trim();
  if (!label) return "Установка продолжается.";
  return /[.!?…]$/.test(label) ? label : `Сейчас выполняется шаг «${label}».`;
}

function activeStep(phase: Phase, progress: Progress | null): number {
  if (phase === "start") return 0;
  if (phase === "result") return 7;
  if (!progress) return 1;
  const index = progress.index > 0 ? progress.index : 1;
  return Math.min(index, 6);
}

type StepState = "done" | "current" | "ahead" | "error";

function stepState(n: number, active: number, phase: Phase): StepState {
  if (phase === "error" && n === active) return "error";
  if (n < active) return "done";
  if (n === active) return "current";
  return "ahead";
}

function stepWord(state: StepState): string {
  if (state === "done") return "Готово";
  if (state === "current") return "Сейчас";
  if (state === "error") return "Остановка";
  return "Дальше";
}

function invokeError(error: unknown): string {
  if (typeof error === "string" && error.trim()) return ensureSentence(error);
  if (error && typeof error === "object" && "message" in error && typeof (error as { message: unknown }).message === "string") {
    return ensureSentence((error as { message: string }).message);
  }
  return "Не удалось запустить установку. Повторите запуск.";
}

export function App() {
  const [phase, setPhase] = useState<Phase>("start");
  const [progress, setProgress] = useState<Progress | null>(null);
  const [credentials, setCredentials] = useState<Credentials | null>(null);
  const [errorText, setErrorText] = useState("");
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState("");
  const [launching, setLaunching] = useState(false);
  const [watch, setWatch] = useState(false);
  const baselineRef = useRef<number | null>(null);
  const baselineLenRef = useRef<number | null>(null);
  const doneSinceRef = useRef<number | null>(null);
  const lockRef = useRef(false);

  useEffect(() => {
    if (!watch || phase !== "progress") return;
    let stopped = false;

    const tick = async () => {
      try {
        const snap = await invoke<StatusSnap>("poll_status");
        if (stopped) return;

        if (snap.progress?.id === "error") {
          setProgress(snap.progress);
          setErrorText(errorSentence(snap.progress, "Установка остановилась. Повторите запуск."));
          setPhase("error");
          return;
        }

        if (snap.progress) setProgress(snap.progress);

        const result = snap.result;
        const baseline = baselineRef.current;
        const baselineLen = baselineLenRef.current;
        const fresh =
          result !== null &&
          result.id.trim() !== "" &&
          (baseline === null ||
            result.mtime_ms > baseline ||
            (result.mtime_ms === baseline && baselineLen !== null && result.len !== baselineLen));

        if (fresh && result) {
          setCredentials(result);
          setPhase("result");
          return;
        }

        if (snap.progress?.id === "done") {
          if (doneSinceRef.current === null) doneSinceRef.current = Date.now();
          if (Date.now() - doneSinceRef.current > 10000) {
            setErrorText(
              "Установка сообщила о завершении, но новый файл с ID и паролем не появился. Повторите запуск.",
            );
            setPhase("error");
          }
        } else {
          doneSinceRef.current = null;
        }
      } catch {
        // A half-written file or a busy disk should not replace the current stage.
      }
    };

    void tick();
    const timer = window.setInterval(() => {
      void tick();
    }, 500);
    return () => {
      stopped = true;
      window.clearInterval(timer);
    };
  }, [phase, watch]);

  async function startInstall() {
    if (lockRef.current) return;
    lockRef.current = true;
    setLaunching(true);
    setWatch(false);
    setCopied(false);
    setCopyError("");
    setCredentials(null);
    setProgress(null);
    setErrorText("");
    doneSinceRef.current = null;
    baselineRef.current = null;
    baselineLenRef.current = null;
    setPhase("progress");
    try {
      const begun = await invoke<BeginPayload>("begin_install");
      baselineRef.current = begun.result_mtime_ms;
      baselineLenRef.current = begun.result_len;
      setWatch(true);
    } catch (error) {
      setErrorText(invokeError(error));
      setPhase("error");
    } finally {
      setLaunching(false);
      lockRef.current = false;
    }
  }

  async function copyCredentials() {
    if (!credentials) return;
    const text = `ID: ${credentials.id}\nПароль: ${credentials.password}`;
    try {
      await invoke("copy_text", { text });
      setCopied(true);
      setCopyError("");
    } catch (error) {
      setCopied(false);
      setCopyError(invokeError(error));
    }
  }

  const waiting = phase === "progress" && progress === null;
  const active = activeStep(phase, progress);
  const pct = progress ? percent(progress.index, progress.total) : 0;
  const title =
    phase === "start"
      ? "Установить доступ"
      : phase === "progress"
        ? "Идёт установка"
        : phase === "result"
          ? "Доступ готов"
          : "Установка не завершилась";
  const lead =
    phase === "start"
      ? "На этот компьютер будет установлен удалённый доступ для сотрудника ТАСК. В конце на экране появятся ID и пароль."
      : phase === "progress"
        ? stageSentence(progress, waiting)
        : phase === "result"
          ? "Отправьте эти данные нам. Другие настройки не нужны."
          : "Повторите установку. Этот запуск не закончился.";

  return (
    <div className="app">
      <header className="topbar">
        <div className="brand">
          <div className="mark" aria-hidden="true">
            <span className="mark-name">TUSKROBOTS</span>
            <span className="mark-place">RUSSIA</span>
          </div>
          <div>
            <div className="brand-product">Доступ для ТАСК</div>
            <div className="brand-line">Удалённый доступ для сотрудника ТАСК</div>
          </div>
        </div>
      </header>

      <main className="shell">
        <ol className="steps" aria-label="Шаги установки">
          {STEPS.map((step) => {
            const state = stepState(step.n, active, phase);
            return (
              <li key={step.n} className={`step step-${state}`}>
                <span className="step-index" aria-hidden="true">
                  {step.n}
                </span>
                <span className="step-copy">
                  <span className="step-title">{step.title}</span>
                  {phase !== "start" ? <span className="step-word">{stepWord(state)}</span> : null}
                </span>
              </li>
            );
          })}
        </ol>

        <section className="stage" data-screen={phase} aria-live="polite">
          <h1>{title}</h1>
          <p className="lead">{lead}</p>

          {phase === "start" ? (
            <div className="stack">
              <article className="card">
                <p>
                  RustDesk, служба и подключение к серверу ставятся сами. Адрес, ключ и белый список
                  вводить не нужно.
                </p>
                <p className="note note-warn">Windows запросит права администратора.</p>
                <button className="btn btn-primary" type="button" onClick={() => void startInstall()} disabled={launching}>
                  Установить
                </button>
              </article>
            </div>
          ) : null}

          {phase === "progress" ? (
            <div className="stack">
              <article className="card">
                <h2>{waiting ? "Права администратора" : progress?.label || "Установка"}</h2>
                <div className="bar-row">
                  <div
                    className={waiting ? "bar bar-busy" : "bar"}
                    role="progressbar"
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={waiting ? undefined : pct}
                    aria-label={waiting ? "Ожидание подтверждения прав администратора" : progress?.label || "Ход установки"}
                  >
                    <div className="bar-fill" style={waiting ? undefined : { width: `${pct}%` }} />
                  </div>
                  <span className="pct">{waiting ? "…" : `${pct}%`}</span>
                </div>
                <p className="hint">
                  {waiting
                    ? "Полоса без процента, пока Windows не ответит на запрос."
                    : `${progress?.index ?? 0} из ${progress?.total ?? 6}. Остальные шаги ещё впереди.`}
                </p>
              </article>
            </div>
          ) : null}

          {phase === "result" && credentials ? (
            <div className="stack">
              <article className="card">
                <p>
                  Те же ID и пароль записаны на общем рабочем столе в файле «Доступ для ТАСК.txt».
                </p>
              </article>
              <article className="card card-result">
                <div className="field">
                  <span className="field-label">ID</span>
                  <div className="value value-id">{credentials.id}</div>
                </div>
                <div className="field">
                  <span className="field-label">Пароль</span>
                  <div className="value value-password">{credentials.password}</div>
                </div>
                <button className="btn btn-primary" type="button" onClick={() => void copyCredentials()}>
                  Скопировать
                </button>
                {copied ? (
                  <p className="note note-ok">Текст скопирован. Его можно вставить в сообщение.</p>
                ) : null}
                {copyError ? <p className="note note-danger">{copyError}</p> : null}
              </article>
            </div>
          ) : null}

          {phase === "error" ? (
            <div className="stack">
              <article className="card">
                <p className="note note-danger">{errorText}</p>
                <button className="btn btn-primary" type="button" onClick={() => void startInstall()} disabled={launching}>
                  Повторить
                </button>
              </article>
            </div>
          ) : null}
        </section>
      </main>
    </div>
  );
}
