// Both Windows packs report activation as step 4 in install.ps1.
const activationStep = 4;
export const codeLength = 128;

export function normalizeCode(value: string): string {
  return value.replace(/\s/g, "").toLowerCase();
}

export function codeStatus(code: string) {
  if (!code) return "empty";
  if (/[^a-f0-9]/i.test(code)) return "invalid";
  if (code.length > codeLength) return "long";
  return code.length === codeLength ? "ready" : "length";
}

// A failure *after* activation must not resubmit the single-use code.
// The native installer still checks for a valid installation marker.
export function retryMode(failedStep: number, alreadyActivated = false) {
  if (failedStep < activationStep) return alreadyActivated ? "resume" : "edit";
  return failedStep === activationStep ? "replace" : "resume";
}

export function safeDetail(message: string, fallback: string): string {
  const trimmed = message.trim();
  return !trimmed || /[a-f0-9]{128}/i.test(normalizeCode(trimmed)) ? fallback : trimmed;
}
