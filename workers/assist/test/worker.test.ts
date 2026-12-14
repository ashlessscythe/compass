import assert from "node:assert/strict";
import { test } from "node:test";

import { extractJson, sanitizeCommand } from "../src/command.ts";
import { checkWindows, readLimits, speechWindows, userWindows, type WindowState } from "../src/limits.ts";
import { readContext, userPrompt } from "../src/prompt.ts";
import { addCall, addReport, addSpeech, emptyDay, summarize } from "../src/stats.ts";
import { hashId, signSession, verifySession } from "../src/token.ts";

const allowed = { itemIds: new Set(["a1"]), fieldKeys: new Set(["jewelry.metal"]) };

test("sanitize keeps a valid move and drops unknown ids and fields", () => {
  const cmd = sanitizeCommand(
    {
      kind: "move",
      itemKind: "item",
      items: [],
      subjectId: "a1",
      subject: "blue ring",
      target: ["Bin", "Garage"],
      fields: [
        { key: "jewelry.metal", value: "gold" },
        { key: "made.up", value: "x" },
      ],
      notes: null,
      confidence: 0.9,
    },
    allowed,
  );
  assert.equal(cmd.kind, "move");
  assert.equal(cmd.subjectId, "a1");
  assert.deepEqual(cmd.target, ["Bin", "Garage"]);
  assert.deepEqual(cmd.fields, [{ key: "jewelry.metal", value: "gold" }]);
});

test("sanitize turns unknown kinds, deletes and junk into none", () => {
  assert.equal(sanitizeCommand({ kind: "delete" }, allowed).kind, "none");
  assert.equal(sanitizeCommand("nope", allowed).kind, "none");
  assert.equal(sanitizeCommand({ kind: "move", subjectId: "zz" }, allowed).subjectId, null);
});

test("sanitize clamps quantities and item count", () => {
  const cmd = sanitizeCommand(
    { kind: "add", items: Array.from({ length: 20 }, () => ({ name: "x", quantity: 500 })) },
    allowed,
  );
  assert.equal(cmd.items.length, 8);
  assert.equal(cmd.items[0].quantity, 99);
});

test("extractJson reads fenced and think-wrapped replies", () => {
  assert.deepEqual(extractJson('<think>hm</think>```json\n{"kind":"look"}\n```'), { kind: "look" });
  assert.equal(extractJson("no json here"), null);
});

test("windows are all-or-nothing and reset", () => {
  const state = new Map<string, WindowState>();
  const windows = [
    { name: "minute", limit: 2, seconds: 60 },
    { name: "day", limit: 3, seconds: 86_400 },
  ];
  const t = Date.UTC(2026, 11, 14, 12, 0, 0);
  assert.equal(checkWindows(windows, state, t).ok, true);
  assert.equal(checkWindows(windows, state, t).ok, true);
  const third = checkWindows(windows, state, t);
  assert.equal(third.ok, false);
  assert.equal(third.blockedBy, "minute");
  assert.equal(state.get("day")!.count, 2, "a blocked call doesn't count");
  assert.equal(checkWindows(windows, state, t + 61_000).remaining, 0);
  const daily = checkWindows(windows, state, t + 122_000);
  assert.equal(daily.blockedBy, "day");
  assert.equal(checkWindows(windows, state, Date.UTC(2026, 11, 15, 0, 0, 1)).ok, true);
});

test("limits read overrides from vars", () => {
  const l = readLimits({ LIMIT_FREE_PER_DAY: "5", LIMIT_GLOBAL_PER_DAY: "100" });
  assert.equal(l.freePerDay, 5);
  assert.equal(l.globalPerDay, 100);
  assert.equal(userWindows("pro", l)[1].limit, l.proPerDay);
});

test("tokens verify, expire and reject tampering", async () => {
  const sub = await hashId("install-1234567890");
  const exp = Math.floor(Date.now() / 1000) + 60;
  const token = await signSession({ sub, tier: "free", platform: "ios", exp }, "secret");
  assert.equal((await verifySession(token, "secret"))?.sub, sub);
  assert.equal(await verifySession(token, "other"), null);
  assert.equal(await verifySession(token, "secret", exp + 1), null);
  const [body, sig] = token.split(".");
  const forged = Buffer.from(JSON.stringify({ sub, tier: "pro", platform: "ios", exp }))
    .toString("base64url");
  assert.equal(await verifySession(`${forged}.${sig}`, "secret"), null);
  assert.ok(body);
});

test("context is trimmed and the prompt carries pack words", () => {
  const ctx = readContext({
    utterance: "the blue one with the scuff, put it in the garage bin",
    pack: { itemNoun: "piece", itemNounPlural: "pieces", fields: [{ key: "jewelry.metal", label: "metal" }] },
    places: ["Garage", "Garage > Bin"],
    items: [{ id: "a1", name: "Blue ring", where: "Bedroom > Black case", note: "Little scuff" }],
    focus: null,
  });
  assert.ok(ctx);
  const p = userPrompt(ctx!);
  assert.match(p, /"piece"/);
  assert.match(p, /id a1: Blue ring/);
  assert.match(p, /Heard:\nthe blue one/);
  assert.equal(readContext({ utterance: "  " }), null);
});

test("stats summarize cost and rates", () => {
  const day = emptyDay("2026-12-14");
  for (let i = 0; i < 4; i++) {
    addCall(day, { tier: "free", platform: "ios", kind: "move", error: false, latencyMs: 700, inputTokens: 1500, outputTokens: 150 });
  }
  day.people = 2;
  day.limited["user-day"] = 1;
  addReport(day, { utterances: 100, rulesHandled: 90, rulesMissed: 10, gated: 4, onDevice: { calls: 2 }, cloud: { calls: 4 } });
  const s = summarize([day], { inputPerM: 0.051, outputPerM: 0.335 });
  assert.equal(s.cloud.calls, 4);
  assert.equal(s.cloud.avgLatencyMs, 700);
  assert.equal(s.cloud.costPer1000CallsUsd, 0.1268);
  assert.equal(s.app.fallbackRate, 0.06);
  assert.equal(s.app.onDeviceShare, 0.333);
  assert.equal(s.limitedRate, 0.2);
  assert.equal(s.app.reports, 1);
});

test("speech windows count characters, not calls", () => {
  const limits = readLimits({});
  const windows = speechWindows("free", limits);
  const state = new Map<string, WindowState>();
  const t = Date.UTC(2026, 11, 14, 12, 0, 0);
  assert.equal(checkWindows(windows, state, t, 1_000).ok, true);
  const tooMuch = checkWindows(windows, state, t, 1_000);
  assert.equal(tooMuch.ok, false, "1,200 chars a minute for free");
  assert.equal(tooMuch.blockedBy, "speech-minute");
  assert.equal(state.get("speech-day")!.count, 1_000);
  assert.ok(speechWindows("pro", limits)[1].limit > windows[1].limit);
});

test("speech stats skip cached replies in cost", () => {
  const day = emptyDay("2026-12-14");
  addSpeech(day, { chars: 100, cached: false, error: false, latencyMs: 300, tier: "free" });
  addSpeech(day, { chars: 40, cached: true, error: false, latencyMs: 5, tier: "free" });
  addSpeech(day, { chars: 50, cached: false, error: true, latencyMs: 200, tier: "pro" });
  const s = summarize([day], { inputPerM: 0.05, outputPerM: 0.3, speechPerK: 0.03 }).speech;
  assert.equal(s.calls, 3);
  assert.equal(s.cacheHitRate, 0.333);
  assert.equal(s.chars, 100);
  assert.ok(Math.abs(s.costUsd - 0.003) < 1e-9);
});
