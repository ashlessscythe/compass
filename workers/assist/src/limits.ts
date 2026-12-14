/**
 * Quotas and rate limits. All numbers live here (and can be overridden by
 * Worker vars) so they're easy to tune once there's real TestFlight usage.
 */

export type Tier = "free" | "pro";

export interface Window {
  name: string;
  limit: number;
  seconds: number;
}

export interface LimitConfig {
  /** Smart-fallback calls per person per day. */
  freePerDay: number;
  proPerDay: number;
  /** Burst guard per person. */
  freePerMinute: number;
  proPerMinute: number;
  /** Calls per IP per day, whatever the identity (stops id-spraying). */
  perIpPerDay: number;
  /** New sessions per IP per hour. */
  sessionsPerIpPerHour: number;
  /** Hard cap on model calls across everyone per UTC day: the bill guard. */
  globalPerDay: number;
  /** Stats reports per person per day. */
  reportsPerDay: number;
  /** Cloud voice: characters spoken per person per day and per minute. */
  freeSpeechCharsPerDay: number;
  proSpeechCharsPerDay: number;
  freeSpeechCharsPerMinute: number;
  proSpeechCharsPerMinute: number;
  /** Cloud voice characters per IP per day. */
  speechCharsPerIpPerDay: number;
  /** Cloud voice characters across everyone per UTC day: the bill guard. */
  globalSpeechCharsPerDay: number;
}

export const DEFAULT_LIMITS: LimitConfig = {
  freePerDay: 25,
  proPerDay: 250,
  freePerMinute: 6,
  proPerMinute: 15,
  perIpPerDay: 600,
  sessionsPerIpPerHour: 20,
  globalPerDay: 20_000,
  reportsPerDay: 12,
  // About 60 characters a reply: free ~40 replies a day, Pro ~400.
  freeSpeechCharsPerDay: 2_500,
  proSpeechCharsPerDay: 25_000,
  freeSpeechCharsPerMinute: 1_200,
  proSpeechCharsPerMinute: 3_000,
  speechCharsPerIpPerDay: 75_000,
  // Aura-2 is $0.030 per 1,000 characters: at most about $9 a day.
  globalSpeechCharsPerDay: 300_000,
};

export function readLimits(env: Record<string, unknown>): LimitConfig {
  const out = { ...DEFAULT_LIMITS };
  for (const key of Object.keys(out) as (keyof LimitConfig)[]) {
    const raw = env[`LIMIT_${key.replace(/[A-Z]/g, (c) => `_${c}`).toUpperCase()}`];
    const n = Number(raw);
    if (raw !== undefined && Number.isFinite(n) && n >= 0) out[key] = n;
  }
  return out;
}

export function userWindows(tier: Tier, limits: LimitConfig): Window[] {
  return tier === "pro"
    ? [
        { name: "minute", limit: limits.proPerMinute, seconds: 60 },
        { name: "day", limit: limits.proPerDay, seconds: 86_400 },
      ]
    : [
        { name: "minute", limit: limits.freePerMinute, seconds: 60 },
        { name: "day", limit: limits.freePerDay, seconds: 86_400 },
      ];
}

export function speechWindows(tier: Tier, limits: LimitConfig): Window[] {
  return tier === "pro"
    ? [
        { name: "speech-minute", limit: limits.proSpeechCharsPerMinute, seconds: 60 },
        { name: "speech-day", limit: limits.proSpeechCharsPerDay, seconds: 86_400 },
      ]
    : [
        { name: "speech-minute", limit: limits.freeSpeechCharsPerMinute, seconds: 60 },
        { name: "speech-day", limit: limits.freeSpeechCharsPerDay, seconds: 86_400 },
      ];
}

export interface WindowState {
  count: number;
  resetAt: number;
}

export interface CheckResult {
  ok: boolean;
  /** Which window said no. */
  blockedBy?: string;
  retryAfterSeconds?: number;
  /** Left in the longest window after this call. */
  remaining: number;
  resetAt: number;
}

/**
 * All-or-nothing fixed windows: the call counts against every window only
 * when every window has room. Day windows reset at UTC midnight so "per
 * day" means a calendar day.
 */
export function checkWindows(
  windows: Window[],
  state: Map<string, WindowState>,
  now: number,
  /** How much this call spends: 1 for a model call, characters for speech. */
  cost = 1,
): CheckResult {
  const current = windows.map((w) => {
    let s = state.get(w.name);
    if (!s || s.resetAt <= now) {
      s = { count: 0, resetAt: windowEnd(w.seconds, now) };
    }
    return { w, s };
  });
  for (const { w, s } of current) {
    if (s.count + cost > w.limit) {
      const longest = current[current.length - 1];
      return {
        ok: false,
        blockedBy: w.name,
        retryAfterSeconds: Math.max(1, Math.ceil((s.resetAt - now) / 1000)),
        remaining: Math.max(0, longest.w.limit - longest.s.count),
        resetAt: longest.s.resetAt,
      };
    }
  }
  for (const { w, s } of current) {
    s.count += cost;
    state.set(w.name, s);
  }
  const longest = current[current.length - 1];
  return {
    ok: true,
    remaining: Math.max(0, longest.w.limit - longest.s.count),
    resetAt: longest.s.resetAt,
  };
}

function windowEnd(seconds: number, now: number): number {
  if (seconds === 86_400) {
    const d = new Date(now);
    return Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate() + 1);
  }
  const ms = seconds * 1000;
  return Math.floor(now / ms) * ms + ms;
}

/** Remaining quota for a person without spending any. */
export function peekWindows(
  windows: Window[],
  state: Map<string, WindowState>,
  now: number,
): { remaining: number; resetAt: number } {
  const w = windows[windows.length - 1];
  const s = state.get(w.name);
  if (!s || s.resetAt <= now) {
    return { remaining: w.limit, resetAt: windowEnd(w.seconds, now) };
  }
  return { remaining: Math.max(0, w.limit - s.count), resetAt: s.resetAt };
}
