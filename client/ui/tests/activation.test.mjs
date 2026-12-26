// Node 22.6+ from client/ui: node --experimental-strip-types --test tests/activation.test.mjs
import assert from "node:assert/strict";
import test from "node:test";
import { codeStatus, normalizeCode, retryMode, safeDetail } from "../src/activation.ts";

const sample = "aB01".repeat(32);

test("pasted codes accept uppercase and whitespace, including line breaks", () => {
  const paste = " \t" + sample.match(/.{8}/g).join("\r\n ") + "\u00a0";
  assert.equal(normalizeCode(paste), sample.toLowerCase());
  assert.equal(codeStatus(normalizeCode(paste)), "ready");
});

test("the field requires exactly 128 ASCII hex characters and never truncates", () => {
  assert.equal(codeStatus(normalizeCode(" \n")), "empty");
  assert.equal(codeStatus(sample.slice(1)), "length");
  assert.equal(codeStatus(normalizeCode(sample + "a")), "long");
  for (const ch of ["-", "g", "О", "\u200b"]) {
    assert.equal(codeStatus(normalizeCode(ch + sample.slice(1))), "invalid");
  }
});

test("pre-activation errors allow correction, activation errors request a replacement", () => {
  for (const step of [1, 2, 3]) assert.equal(retryMode(step), "edit");
  assert.equal(retryMode(4), "replace");
});

test("post-activation errors do not replay the one-time code, even across retries", () => {
  for (const step of [5, 6, 7]) assert.equal(retryMode(step), "resume");
  assert.equal(retryMode(2, true), "resume");
  assert.equal(retryMode(4, true), "replace");
});

test("empty errors and errors containing a code use the local message", () => {
  assert.equal(safeDetail("   ", "fallback"), "fallback");
  assert.equal(safeDetail("Error " + sample, "fallback"), "fallback");
  assert.equal(safeDetail(sample.match(/.{4}/g).join(" "), "fallback"), "fallback");
  assert.equal(safeDetail("  Cancelled  ", "fallback"), "Cancelled");
});
