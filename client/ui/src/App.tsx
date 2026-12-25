import { invoke } from "@tauri-apps/api/core";
import { useEffect, useRef, useState } from "react";
import { codeLength, codeStatus, normalizeCode, retryMode, safeDetail } from "./activation";
import markIcon from "./assets/tuskdesk-mark.png";
import { copyFor, parseUiLang, parseUiRole, type UiCopy, type UiLang, type UiRole } from "./i18n";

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
  role: string;
  mtime_ms: number;
  len: number;
  written_at_ms?: number | null;
};

type StatusSnap = {
  progress: Progress | null;
  result: Credentials | null;
};

type BeginPayload = {
  result_mtime_ms: number | null;
  result_len: number | null;
};

/** Target % for a discrete install stage (step index / total). */
function stepTargetPercent(index: number, total: number): number {
  if (total <= 0) return 0;
  const clamped = Math.min(Math.max(index, 0), total);
  return (clamped * 100) / total;
}

function prefersReducedMotion(): boolean {
  return typeof window !== "undefined" && window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

/**
 * Ease-out (inverse exponential) fill toward the current step's target %.
 * Starts fast within the step range, then slows as it nears the target — never
 * jumps instantly to the step ceiling when the stage flips.
 */
function useEasedStepProgress(
  active: boolean,
  index: number | null,
  total: number | null,
): number {
  const [displayPct, setDisplayPct] = useState(0);
  const displayRef = useRef(0);

  useEffect(() => {
    if (!active || index === null || total === null || total <= 0) {
      displayRef.current = 0;
      setDisplayPct(0);
      return;
    }

    const target = stepTargetPercent(index, total);
    if (prefersReducedMotion()) {
      displayRef.current = target;
      setDisplayPct(target);
      return;
    }

    // If the stage went backwards (retry mid-flight), drop to the new ceiling.
    const startValue = Math.min(displayRef.current, target);
    if (target - startValue < 0.05) {
      displayRef.current = target;
      setDisplayPct(target);
      return;
    }

    // ~95% of the gap in ~1.7s, ~99% in ~2.6s; then crawls the last fraction.
    const rate = 1.8;
    const startedAt = performance.now();
    let frame = 0;

    const tick = (now: number) => {
      const elapsed = (now - startedAt) / 1000;
      const value = target - (target - startValue) * Math.exp(-rate * elapsed);
      displayRef.current = value;
      setDisplayPct(value);
      if (target - value > 0.05) {
        frame = window.requestAnimationFrame(tick);
      } else {
        displayRef.current = target;
        setDisplayPct(target);
      }
    };

    frame = window.requestAnimationFrame(tick);
    return () => window.cancelAnimationFrame(frame);
  }, [active, index, total]);

  return displayPct;
}

function ensureSentence(text: string, fallback: string): string {
  const trimmed = safeDetail(text, fallback);
  return /[.!?…]$/.test(trimmed) ? trimmed : `${trimmed}.`;
}

function errorSentence(progress: Progress | null, fallback: string): string {
  const detail = progress?.detail?.trim();
  if (detail) return ensureSentence(detail, fallback);
  const label = progress?.label?.trim();
  if (label) return ensureSentence(label, fallback);
  return ensureSentence(fallback, fallback);
}

function stageSentence(t: UiCopy, progress: Progress | null, waiting: boolean): string {
  if (waiting || !progress) {
    return t.waitingAdmin;
  }
  const label = progress.label.trim();
  if (!label) return t.continuing;
  return /[.!?…]$/.test(label) ? label : t.stageRunning(label);
}

function activeStep(phase: Phase, progress: Progress | null, stepCount: number): number {
  if (phase === "start") return 0;
  if (phase === "result") return stepCount + 1;
  if (!progress) return 1;
  const index = progress.index > 0 ? progress.index : 1;
  return Math.min(index, stepCount);
}

type StepState = "done" | "current" | "ahead" | "error";

function stepState(n: number, active: number, phase: Phase): StepState {
  if (phase === "error" && n === active) return "error";
  if (n < active) return "done";
  if (n === active) return "current";
  return "ahead";
}

function stepWord(t: UiCopy, state: StepState): string {
  if (state === "done") return t.stepDone;
  if (state === "current") return t.stepCurrent;
  if (state === "error") return t.stepError;
  return t.stepAhead;
}

function invokeError(t: UiCopy, error: unknown): string {
  if (typeof error === "string" && error.trim()) return ensureSentence(error, t.launchFailed);
  if (error && typeof error === "object" && "message" in error && typeof (error as { message: unknown }).message === "string") {
    return ensureSentence((error as { message: string }).message, t.launchFailed);
  }
  return t.launchFailed;
}

function isEngineerResult(result: Credentials | null | undefined): boolean {
  return (result?.role ?? "").trim().toLowerCase() === "engineer";
}

export function App() {
  const [lang, setLang] = useState<UiLang>("ru");
  const [role, setRole] = useState<UiRole>("customer");
  const [langReady, setLangReady] = useState(false);
  const t = copyFor(lang, role);
  const [phase, setPhase] = useState<Phase>("start");
  const [progress, setProgress] = useState<Progress | null>(null);
  const [credentials, setCredentials] = useState<Credentials | null>(null);
  const [errorText, setErrorText] = useState("");
  const [copied, setCopied] = useState(false);
  const [copyError, setCopyError] = useState("");
  const [launching, setLaunching] = useState(false);
  const [activationCode, setActivationCode] = useState("");
  const inputRef = useRef<HTMLInputElement>(null);
  const [retry, setRetry] = useState<ReturnType<typeof retryMode>>("edit");
  const status = codeStatus(activationCode);
  const canInstall = !launching && (retry === "resume" || status === "ready");
  const [watch, setWatch] = useState(false);
  const baselineRef = useRef<number | null>(null);
  const baselineLenRef = useRef<number | null>(null);
  const baselineWrittenRef = useRef<number | null>(null);
  const begunAtRef = useRef<number>(0);
  const doneSinceRef = useRef<number | null>(null);
  const lockRef = useRef(false);

  useEffect(() => {
    let cancelled = false;
    void (async () => {
      try {
        const [rawLang, rawRole] = await Promise.all([
          invoke<string>("get_ui_language"),
          invoke<string>("get_client_role"),
        ]);
        if (!cancelled) {
          setLang(parseUiLang(rawLang));
          setRole(parseUiRole(rawRole));
        }
      } catch {
        if (!cancelled) {
          setLang("ru");
          setRole("customer");
        }
      } finally {
        if (!cancelled) setLangReady(true);
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  useEffect(() => {
    if (!langReady) return;
    document.documentElement.lang = lang;
    document.title = t.documentTitle;
  }, [lang, langReady, t.documentTitle]);

  useEffect(() => {
    if (!watch || phase !== "progress") return;
    let stopped = false;
    let polling = false;

    const tick = async () => {
      if (stopped || polling) return;
      polling = true;
      try {
        const snap = await invoke<StatusSnap>("poll_status");
        if (stopped) return;

        if (snap.progress?.id === "error") {
          const mode = retryMode(snap.progress.index, retry === "resume");
          setRetry(mode);
          if (mode !== "edit") setActivationCode("");
          setProgress(snap.progress);
          setErrorText(mode === "replace" ? t.activationFailed : errorSentence(snap.progress, t.stoppedFallback));
          setWatch(false);
          setPhase("error");
          return;
        }

        if (snap.progress) setProgress(snap.progress);

        const result = snap.result;
        const baseline = baselineRef.current;
        const baselineLen = baselineLenRef.current;
        const baselineWritten = baselineWrittenRef.current;
        const writtenAt = result?.written_at_ms ?? null;
        // written_at_ms is authoritative when present; require it to be from this run.
        const freshByWritten =
          typeof writtenAt === "number" &&
          writtenAt > 0 &&
          writtenAt >= begunAtRef.current &&
          (baselineWritten === null || writtenAt > baselineWritten);
        const freshByMtime =
          result !== null &&
          (baseline === null ||
            result.mtime_ms > baseline ||
            (result.mtime_ms === baseline && baselineLen !== null && result.len !== baselineLen));
        const fresh =
          result !== null &&
          (freshByWritten || (!result.written_at_ms && freshByMtime)) &&
          (isEngineerResult(result) || result.id.trim() !== "");

        if (fresh && result) {
          setActivationCode("");
          setWatch(false);
          setCredentials(result);
          setPhase("result");
          return;
        }

        if (snap.progress?.id === "done") {
          if (doneSinceRef.current === null) doneSinceRef.current = Date.now();
          if (Date.now() - doneSinceRef.current > 10000) {
            setRetry("resume");
            setActivationCode("");
            setWatch(false);
            setErrorText(t.resultMissing);
            setPhase("error");
          }
        } else {
          doneSinceRef.current = null;
        }
      } catch {
        // A half-written file or a busy disk should not replace the current stage.
      } finally {
        polling = false;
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
  }, [phase, watch, t, retry]);

  async function startInstall() {
    if (!canInstall || lockRef.current) return;
    lockRef.current = true;
    if (retry === "replace") setRetry("edit");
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
    baselineWrittenRef.current = null;
    begunAtRef.current = Date.now();
    setPhase("progress");
    try {
      const begun = await invoke<BeginPayload>("begin_install", {
        code: retry === "resume" ? "" : activationCode,
      });
      baselineRef.current = begun.result_mtime_ms;
      baselineLenRef.current = begun.result_len;
      // Prefer payload clock when present; otherwise treat any written_at as post-begin.
      baselineWrittenRef.current = null;
      setWatch(true);
    } catch (error) {
      setErrorText(typeof error === "string" && error.startsWith("activation code ")
        ? t.activationFailed : invokeError(t, error));
      setPhase("error");
    } finally {
      setLaunching(false);
      lockRef.current = false;
    }
  }

  async function copyCredentials() {
    if (!credentials || !t.showCredentials) return;
    const text = t.copyLine(credentials.id, credentials.password);
    try {
      await invoke("copy_text", { text });
      setCopied(true);
      setCopyError("");
    } catch (error) {
      setCopied(false);
      setCopyError(invokeError(t, error));
    }
  }

  const waiting = phase === "progress" && progress === null;
  const easedPct = useEasedStepProgress(
    phase === "progress" && !waiting,
    progress?.index ?? null,
    progress?.total ?? null,
  );
  const pct = Math.round(easedPct);

  if (!langReady) {
    return <div className="app" />;
  }

  const active = activeStep(phase, progress, t.steps.length);
  const title =
    phase === "start"
      ? t.titleStart
      : phase === "progress"
        ? t.titleProgress
        : phase === "result"
          ? t.titleResult
          : t.titleError;
  const lead =
    phase === "start"
      ? t.leadStart
      : phase === "progress"
        ? stageSentence(t, progress, waiting)
        : phase === "result"
          ? t.leadResult
          : t.leadError;
  const showCredentialCard = phase === "result" && credentials && t.showCredentials && !isEngineerResult(credentials);

  return (
    <div className="app">
      <header className="topbar">
        <div className="brand">
          <img className="mark-icon" src={markIcon} width={48} height={48} alt="" />
          <div>
            <div className="brand-product">Tuskdesk</div>
            <div className="brand-line">{t.brandLine}</div>
          </div>
        </div>
      </header>

      <main className="shell">
        <ol className="steps" aria-label={t.stepsAria}>
          {t.steps.map((step) => {
            const state = stepState(step.n, active, phase);
            return (
              <li key={step.n} className={`step step-${state}`}>
                <span className="step-index" aria-hidden="true">
                  {step.n}
                </span>
                <span className="step-copy">
                  <span className="step-title">{step.title}</span>
                  {phase !== "start" ? <span className="step-word">{stepWord(t, state)}</span> : null}
                </span>
              </li>
            );
          })}
        </ol>

        <section className="stage" data-screen={phase} aria-live="polite">
          <h1>{title}</h1>
          <p className="lead">{phase === "error" && retry === "replace" ? t.activationRetry : lead}</p>

          {phase === "start" || phase === "error" ? (
            <div className="stack">
              <form className="card activation" onSubmit={(event) => {
                event.preventDefault();
                void startInstall();
              }}>
                {phase === "error" ? <p className="note note-danger" role="alert">{errorText}</p> : null}
                {retry === "resume" ? (
                  <p>{t.activationComplete}</p>
                ) : (
                  <div>
                    <label htmlFor="activation-code">{t.activationLabel}</label>
                    <div className="code-box" data-state={status}>
                      <input
                        id="activation-code"
                        ref={inputRef}
                        type="password"
                        value={activationCode}
                        onChange={(event) => setActivationCode(normalizeCode(event.target.value))}
                        autoComplete="off"
                        spellCheck={false}
                        aria-describedby="code-feedback"
                        aria-invalid={status === "invalid" || activationCode.length > codeLength}
                        placeholder={t.activationPlaceholder}
                      />
                      {activationCode && (
                        <button type="button" className="clear-code" aria-label={t.clearCode} title={t.clearCode}
                          onClick={() => { setActivationCode(""); inputRef.current?.focus(); }}>
                          <span aria-hidden="true">×</span>
                        </button>
                      )}
                    </div>
                    <div id="code-feedback" data-state={status} aria-live="polite">
                      <span>{status === "invalid" ? t.activationInvalid
                        : status === "long" ? t.activationLong
                        : status === "ready" ? t.activationReady : t.activationHint}</span>
                      <span className="count">{activationCode.length} / {codeLength}</span>
                    </div>
                  </div>
                )}
                <button className="btn btn-primary" type="submit" disabled={!canInstall}>
                  {phase === "start" ? t.installButton : t.retryButton}
                </button>
                {phase === "start" ? <p className="setup-hint">{t.cardBody} {t.adminNote}</p> : null}
              </form>
            </div>
          ) : null}

          {phase === "progress" ? (
            <div className="stack">
              <article className="card">
                <h2>{waiting ? t.waitingRights : progress?.label || t.installGeneric}</h2>
                <div className="bar-row">
                  <div
                    className={waiting ? "bar bar-busy" : "bar"}
                    role="progressbar"
                    aria-valuemin={0}
                    aria-valuemax={100}
                    aria-valuenow={waiting ? undefined : pct}
                    aria-label={waiting ? t.waitingBarAria : progress?.label || t.installGeneric}
                  >
                    <div className="bar-fill" style={waiting ? undefined : { width: `${easedPct}%` }} />
                  </div>
                  <span className="pct">{waiting ? "…" : `${pct}%`}</span>
                </div>
                <p className="hint">
                  {waiting
                    ? t.progressHintWaiting
                    : t.progressHintCount(progress?.index ?? 0, progress?.total ?? t.steps.length)}
                </p>
              </article>
            </div>
          ) : null}

          {showCredentialCard ? (
            <div className="stack">
              <article className="card">
                <p>{t.desktopNote}</p>
              </article>
              <article className="card card-result">
                <div className="field">
                  <span className="field-label">ID</span>
                  <div className="value value-id">{credentials.id}</div>
                </div>
                <div className="field">
                  <span className="field-label">{t.passwordLabel}</span>
                  <div className="value value-password">{credentials.password}</div>
                </div>
                <button className="btn btn-primary" type="button" onClick={() => void copyCredentials()}>
                  {t.copyButton}
                </button>
                {copied ? <p className="note note-ok">{t.copiedNote}</p> : null}
                {copyError ? <p className="note note-danger">{copyError}</p> : null}
              </article>
            </div>
          ) : null}

        </section>
      </main>
    </div>
  );
}
