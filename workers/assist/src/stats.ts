/**
 * Daily counters, kept with no content: counts, timings and token totals
 * only. Nothing here can say what anyone said or owns.
 */

export interface DayStats {
  day: string;
  sessions: number;
  people: number;
  cloud: {
    calls: number;
    commands: number;
    none: number;
    errors: number;
    latencyMsSum: number;
    latency: { under500: number; under1000: number; under2000: number; over2000: number };
    inputTokens: number;
    outputTokens: number;
    byTier: Record<string, number>;
    byPlatform: Record<string, number>;
    byKind: Record<string, number>;
  };
  limited: Record<string, number>;
  /** Cloud voice (Aura). Older days stored before it existed lack it. */
  speech?: SpeechStats;
  /** Summed from the app's own reports (only from people who share stats). */
  app: {
    reports: number;
    reporters: number;
    utterances: number;
    rulesHandled: number;
    rulesMissed: number;
    gated: number;
    unavailable: number;
    onDevice: { calls: number; commands: number; none: number; errors: number; latencyMsSum: number };
    cloud: { calls: number; commands: number; none: number; errors: number; latencyMsSum: number; limited: number };
    confirmed: number;
    declined: number;
  };
}

export interface SpeechStats {
  calls: number;
  cached: number;
  errors: number;
  /** Characters sent to the model (cache hits cost nothing). */
  chars: number;
  latencyMsSum: number;
  byTier: Record<string, number>;
}

function emptySpeech(): SpeechStats {
  return { calls: 0, cached: 0, errors: 0, chars: 0, latencyMsSum: 0, byTier: {} };
}

export function addSpeech(
  stats: DayStats,
  e: { chars: number; cached: boolean; error: boolean; latencyMs: number; tier: string },
): void {
  const s = (stats.speech ??= emptySpeech());
  s.calls += 1;
  if (e.cached) s.cached += 1;
  else if (e.error) s.errors += 1;
  else s.chars += e.chars;
  if (!e.cached) s.latencyMsSum += e.latencyMs;
  bump(s.byTier, e.tier);
}

export function emptyDay(day: string): DayStats {
  return {
    day,
    sessions: 0,
    people: 0,
    cloud: {
      calls: 0,
      commands: 0,
      none: 0,
      errors: 0,
      latencyMsSum: 0,
      latency: { under500: 0, under1000: 0, under2000: 0, over2000: 0 },
      inputTokens: 0,
      outputTokens: 0,
      byTier: {},
      byPlatform: {},
      byKind: {},
    },
    limited: {},
    speech: emptySpeech(),
    app: {
      reports: 0,
      reporters: 0,
      utterances: 0,
      rulesHandled: 0,
      rulesMissed: 0,
      gated: 0,
      unavailable: 0,
      onDevice: { calls: 0, commands: 0, none: 0, errors: 0, latencyMsSum: 0 },
      cloud: { calls: 0, commands: 0, none: 0, errors: 0, latencyMsSum: 0, limited: 0 },
      confirmed: 0,
      declined: 0,
    },
  };
}

export interface CallEvent {
  tier: string;
  platform: string;
  kind: string;
  error: boolean;
  latencyMs: number;
  inputTokens: number;
  outputTokens: number;
}

function bump(map: Record<string, number>, key: string, by = 1) {
  map[key] = (map[key] ?? 0) + by;
}

export function addCall(stats: DayStats, e: CallEvent): void {
  const c = stats.cloud;
  c.calls += 1;
  if (e.error) c.errors += 1;
  else if (e.kind === "none") c.none += 1;
  else c.commands += 1;
  c.latencyMsSum += e.latencyMs;
  if (e.latencyMs < 500) c.latency.under500 += 1;
  else if (e.latencyMs < 1000) c.latency.under1000 += 1;
  else if (e.latencyMs < 2000) c.latency.under2000 += 1;
  else c.latency.over2000 += 1;
  c.inputTokens += e.inputTokens;
  c.outputTokens += e.outputTokens;
  bump(c.byTier, e.tier);
  bump(c.byPlatform, e.platform);
  if (!e.error) bump(c.byKind, e.kind);
}

export function addLimited(stats: DayStats, window: string): void {
  bump(stats.limited, window);
}

/** Non-negative integer, capped, so one bad report can't skew a day. */
function n(value: unknown, cap = 100_000): number {
  const v = Number(value);
  return Number.isFinite(v) && v > 0 ? Math.min(cap, Math.floor(v)) : 0;
}

export function addReport(stats: DayStats, raw: unknown): void {
  const r = (raw ?? {}) as Record<string, Record<string, unknown> & unknown>;
  const a = stats.app;
  a.reports += 1;
  a.utterances += n(r.utterances);
  a.rulesHandled += n(r.rulesHandled);
  a.rulesMissed += n(r.rulesMissed);
  a.gated += n(r.gated);
  a.unavailable += n(r.unavailable);
  a.confirmed += n(r.confirmed);
  a.declined += n(r.declined);
  for (const side of ["onDevice", "cloud"] as const) {
    const src = (r[side] ?? {}) as Record<string, unknown>;
    const dst = a[side] as Record<string, number>;
    dst.calls += n(src.calls);
    dst.commands += n(src.commands);
    dst.none += n(src.none);
    dst.errors += n(src.errors);
    dst.latencyMsSum += n(src.latencyMsSum, 100_000_000);
    if (side === "cloud") dst.limited += n(src.limited);
  }
}

/** Plain-number summary for a range of days. */
export function summarize(
  days: DayStats[],
  prices: { inputPerM: number; outputPerM: number; speechPerK?: number },
) {
  const speech = emptySpeech();
  for (const d of days) {
    const s = d.speech;
    if (!s) continue;
    speech.calls += s.calls;
    speech.cached += s.cached;
    speech.errors += s.errors;
    speech.chars += s.chars;
    speech.latencyMsSum += s.latencyMsSum;
    for (const [k, v] of Object.entries(s.byTier)) bump(speech.byTier, k, v);
  }
  const synthesized = speech.calls - speech.cached - speech.errors;
  const speechCost = (speech.chars / 1000) * (prices.speechPerK ?? 0.03);
  const total = emptyDay(days.length ? `${days[0].day}..${days[days.length - 1].day}` : "");
  let peopleDays = 0;
  for (const d of days) {
    total.sessions += d.sessions;
    peopleDays += d.people;
    const c = total.cloud;
    c.calls += d.cloud.calls;
    c.commands += d.cloud.commands;
    c.none += d.cloud.none;
    c.errors += d.cloud.errors;
    c.latencyMsSum += d.cloud.latencyMsSum;
    for (const k of Object.keys(c.latency) as (keyof typeof c.latency)[]) c.latency[k] += d.cloud.latency[k];
    c.inputTokens += d.cloud.inputTokens;
    c.outputTokens += d.cloud.outputTokens;
    for (const [k, v] of Object.entries(d.cloud.byTier)) bump(c.byTier, k, v);
    for (const [k, v] of Object.entries(d.cloud.byPlatform)) bump(c.byPlatform, k, v);
    for (const [k, v] of Object.entries(d.cloud.byKind)) bump(c.byKind, k, v);
    for (const [k, v] of Object.entries(d.limited)) bump(total.limited, k, v);
    addReport(total, d.app);
    total.app.reports += d.app.reports - 1;
    total.app.reporters += d.app.reporters;
  }
  const c = total.cloud;
  const cost =
    (c.inputTokens / 1e6) * prices.inputPerM + (c.outputTokens / 1e6) * prices.outputPerM;
  const a = total.app;
  const fallbackCalls = a.onDevice.calls + a.cloud.calls;
  const ratio = (x: number, y: number) => (y > 0 ? Math.round((x / y) * 1000) / 1000 : null);
  return {
    range: total.day,
    days: days.length,
    cloud: {
      calls: c.calls,
      commands: c.commands,
      none: c.none,
      errors: c.errors,
      avgLatencyMs: c.calls ? Math.round(c.latencyMsSum / c.calls) : null,
      latency: c.latency,
      avgInputTokens: c.calls ? Math.round(c.inputTokens / c.calls) : null,
      avgOutputTokens: c.calls ? Math.round(c.outputTokens / c.calls) : null,
      costUsd: Math.round(cost * 10_000) / 10_000,
      costPer1000CallsUsd: c.calls ? Math.round((cost / c.calls) * 1000 * 10_000) / 10_000 : null,
      costPerActivePersonDayUsd: peopleDays ? Math.round((cost / peopleDays) * 100_000) / 100_000 : null,
      byTier: c.byTier,
      byPlatform: c.byPlatform,
      byKind: c.byKind,
    },
    speech: {
      calls: speech.calls,
      cacheHitRate: speech.calls ? Math.round((speech.cached / speech.calls) * 1000) / 1000 : null,
      errors: speech.errors,
      chars: speech.chars,
      avgCharsPerReply: synthesized > 0 ? Math.round(speech.chars / synthesized) : null,
      avgLatencyMs: synthesized > 0 ? Math.round(speech.latencyMsSum / synthesized) : null,
      costUsd: Math.round(speechCost * 10_000) / 10_000,
      costPer1000RepliesUsd: speech.calls ? Math.round((speechCost / speech.calls) * 1000 * 10_000) / 10_000 : null,
      byTier: speech.byTier,
    },
    activePersonDays: peopleDays,
    sessions: total.sessions,
    limited: total.limited,
    limitedRate: ratio(
      Object.values(total.limited).reduce((s, v) => s + v, 0),
      c.calls + Object.values(total.limited).reduce((s, v) => s + v, 0),
    ),
    app: {
      reports: a.reports,
      reporterDays: a.reporters,
      utterances: a.utterances,
      fallbackRate: ratio(a.rulesMissed - a.gated, a.utterances),
      rulesMissRate: ratio(a.rulesMissed, a.utterances),
      gated: a.gated,
      unavailable: a.unavailable,
      onDeviceShare: ratio(a.onDevice.calls, fallbackCalls),
      cloudShare: ratio(a.cloud.calls, fallbackCalls),
      onDevice: {
        ...a.onDevice,
        avgLatencyMs: a.onDevice.calls ? Math.round(a.onDevice.latencyMsSum / a.onDevice.calls) : null,
      },
      cloud: {
        ...a.cloud,
        avgLatencyMs: a.cloud.calls ? Math.round(a.cloud.latencyMsSum / a.cloud.calls) : null,
      },
      confirmRate: ratio(a.confirmed, a.confirmed + a.declined),
    },
  };
}
