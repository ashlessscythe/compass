/**
 * Compass smart fallback: when the app's own rules can't read a sentence,
 * this turns it into the same structured command the rules would have made.
 *
 * POST /v1/session    install id (+ RevenueCat id) -> short-lived token + tier
 * POST /v1/interpret  token + sentence + context -> command (rate limited)
 * GET  /v1/quota      token -> calls and speech characters left today
 * POST /v1/speak      token + text + voice -> MP3 in a cloud voice (Aura-2)
 * GET  /v1/voices     the cloud voices on offer
 * POST /v1/report     token + counts-only app stats (opt-in in the app)
 * GET  /v1/stats      admin token -> daily numbers (fallback rate, cost, latency)
 *
 * Nothing the person says is stored or logged: only counts and timings.
 */

import { COMMAND_SCHEMA, extractJson, sanitizeCommand } from "./command.ts";
import { Global, Limiter } from "./objects.ts";
import { readContext, SYSTEM_PROMPT, userPrompt } from "./prompt.ts";
import { readLimits, speechWindows, userWindows, type Tier, type Window } from "./limits.ts";
import { summarize } from "./stats.ts";
import { hashId, signSession, verifySession, type SessionPayload } from "./token.ts";

export { Global, Limiter };

export interface Env {
  AI: { run(model: string, input: unknown): Promise<unknown> };
  LIMITER: DurableObjectNamespace<Limiter>;
  GLOBAL: DurableObjectNamespace<Global>;
  TOKEN_SECRET: string;
  ADMIN_TOKEN?: string;
  REVENUECAT_SECRET_KEY?: string;
  MODEL?: string;
  PRICE_INPUT_PER_M?: string;
  PRICE_OUTPUT_PER_M?: string;
  ALLOWED_ORIGINS?: string;
  [key: string]: unknown;
}

interface ModelResult {
  response?: unknown;
  choices?: { message?: { content?: unknown } }[];
  usage?: { prompt_tokens?: number; completion_tokens?: number };
}

/** Cloud voices offered in the app (Deepgram Aura-2 speakers). */
export const VOICES = [
  { id: "thalia", name: "Thalia", description: "Clear, upbeat" },
  { id: "andromeda", name: "Andromeda", description: "Warm, casual" },
  { id: "helena", name: "Helena", description: "Calm, friendly" },
  { id: "apollo", name: "Apollo", description: "Relaxed, confident" },
  { id: "arcas", name: "Arcas", description: "Smooth, natural" },
  { id: "aries", name: "Aries", description: "Warm, energetic" },
] as const;

const SPEECH_MODEL = "@cf/deepgram/aura-2-en";
const MAX_SPEECH_CHARS = 600;
/** Replies up to this long are cached at the edge, shared by everyone. */
const CACHE_SPEECH_CHARS = 160;

const DEFAULT_MODEL = "@cf/qwen/qwen3-30b-a3b-fp8";
const SESSION_HOURS = 12;
const AI_TIMEOUT_MS = 9000;
/** RevenueCat entitlements that count as paid ("Pro" quota). */
const PAID_ENTITLEMENTS = new Set(["pro", "compass", "sync", "sync_plus"]);

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    const cors = corsHeaders(request, env);
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: cors });
    try {
      const res = await route(request, url, env, ctx);
      for (const [k, v] of Object.entries(cors)) res.headers.set(k, v);
      return res;
    } catch (error) {
      console.error("assist error", error instanceof Error ? error.message : "unknown");
      return json({ error: "server_error" }, 500, cors);
    }
  },
} satisfies ExportedHandler<Env>;

async function route(request: Request, url: URL, env: Env, ctx: ExecutionContext): Promise<Response> {
  const path = url.pathname.replace(/\/+$/, "");
  if (path === "/health" || path === "") return json({ ok: true });
  if (request.method === "POST" && path === "/v1/session") return session(request, env, ctx);
  if (request.method === "POST" && path === "/v1/interpret") return interpret(request, env, ctx);
  if (request.method === "GET" && path === "/v1/quota") return quota(request, env);
  if (request.method === "POST" && path === "/v1/speak") return speak(request, env, ctx);
  if (request.method === "GET" && path === "/v1/voices") return json({ voices: VOICES });
  if (request.method === "POST" && path === "/v1/report") return report(request, env);
  if (request.method === "GET" && path === "/v1/stats") return stats(request, url, env);
  return json({ error: "not_found" }, 404);
}

// ------------------------------------------------------------------ session

async function session(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const limits = readLimits(env);
  const ip = clientIp(request);
  const ipCheck = await limiter(env, `ip:${ip}`).hit([
    { name: "sessions-hour", limit: limits.sessionsPerIpPerHour, seconds: 3600 },
  ]);
  if (!ipCheck.ok) {
    ctx.waitUntil(global(env).limited("ip-sessions"));
    return limitedResponse("ip", ipCheck.retryAfterSeconds ?? 60);
  }
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const installId = typeof body?.installId === "string" ? body.installId.trim() : "";
  if (installId.length < 16 || installId.length > 128) {
    return json({ error: "bad_request" }, 400);
  }
  const rcId =
    typeof body?.rcAppUserId === "string" && body.rcAppUserId.trim().length <= 128
      ? body.rcAppUserId.trim()
      : "";
  const platform = ["ios", "android", "web", "macos"].includes(String(body?.platform))
    ? String(body?.platform)
    : "other";

  const tier: Tier = rcId ? await tierFor(rcId, env) : "free";
  const payload: SessionPayload = {
    sub: await hashId(rcId || installId),
    tier,
    platform,
    exp: Math.floor(Date.now() / 1000) + SESSION_HOURS * 3600,
  };
  const windows = userWindows(tier, limits);
  const left = await limiter(env, `u:${payload.sub}`).peek(windows);
  const sWindows = speechWindows(tier, limits);
  const sLeft = await limiter(env, `s:${payload.sub}`).peek(sWindows);
  ctx.waitUntil(global(env).session());
  return json({
    token: await signSession(payload, env.TOKEN_SECRET),
    tier,
    expiresAt: new Date(payload.exp * 1000).toISOString(),
    quota: quotaBody(windows, left),
    speechQuota: quotaBody(sWindows, sLeft),
  });
}

async function tierFor(rcAppUserId: string, env: Env): Promise<Tier> {
  if (!env.REVENUECAT_SECRET_KEY) return "free";
  try {
    const res = await fetch(
      `https://api.revenuecat.com/v1/subscribers/${encodeURIComponent(rcAppUserId)}`,
      { headers: { Authorization: `Bearer ${env.REVENUECAT_SECRET_KEY}` } },
    );
    if (!res.ok) return "free";
    const data = (await res.json()) as {
      subscriber?: { entitlements?: Record<string, { expires_date?: string | null }> };
    };
    const now = Date.now();
    for (const [id, e] of Object.entries(data.subscriber?.entitlements ?? {})) {
      if (!PAID_ENTITLEMENTS.has(id)) continue;
      if (!e.expires_date || Date.parse(e.expires_date) > now) return "pro";
    }
  } catch {
    // RevenueCat down: free quota still works.
  }
  return "free";
}

// ---------------------------------------------------------------- interpret

async function interpret(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const who = await authed(request, env);
  if (!who) return json({ error: "unauthorized" }, 401);
  const context = readContext(await readJson(request));
  if (!context) return json({ error: "bad_request" }, 400);

  const limits = readLimits(env);
  const windows = userWindows(who.tier, limits);
  const g = global(env);

  const mine = await limiter(env, `u:${who.sub}`).hit(windows);
  if (!mine.ok) {
    ctx.waitUntil(g.limited(`user-${mine.blockedBy}`));
    return limitedResponse(mine.blockedBy === "day" ? "daily_quota" : "rate", mine.retryAfterSeconds ?? 60, windows, mine);
  }
  const ip = await limiter(env, `ip:${clientIp(request)}`).hit([
    { name: "calls-day", limit: limits.perIpPerDay, seconds: 86_400 },
  ]);
  if (!ip.ok) {
    ctx.waitUntil(g.limited("ip-day"));
    return limitedResponse("ip", ip.retryAfterSeconds ?? 3600);
  }
  const admitted = await g.admit(limits.globalPerDay);
  if (!admitted.ok) return limitedResponse("busy", admitted.retryAfterSeconds);

  const model = env.MODEL || DEFAULT_MODEL;
  const started = Date.now();
  let raw: unknown = null;
  let usage = { inputTokens: 0, outputTokens: 0 };
  let failed = false;
  const messages = [
    { role: "system", content: SYSTEM_PROMPT },
    // "/no_think": Qwen3's switch for a direct answer without reasoning.
    { role: "user", content: `${userPrompt(context)}\n/no_think` },
  ];
  const run = (structured: boolean) =>
    withTimeout(
      env.AI.run(model, {
        messages,
        ...(structured
          ? { response_format: { type: "json_schema", json_schema: COMMAND_SCHEMA } }
          : {}),
        max_tokens: 400,
        temperature: 0.1,
      }),
      AI_TIMEOUT_MS,
    ) as Promise<ModelResult>;
  try {
    let result: ModelResult;
    try {
      result = await run(true);
    } catch (error) {
      // A model that rejects structured output still gets the JSON-only prompt.
      console.error("assist structured call failed", error instanceof Error ? error.message : "unknown");
      result = await run(false);
    }
    raw = extractJson(result?.response ?? result?.choices?.[0]?.message?.content);
    usage = {
      inputTokens: result?.usage?.prompt_tokens ?? 0,
      outputTokens: result?.usage?.completion_tokens ?? 0,
    };
  } catch (error) {
    failed = true;
    console.error("assist model error", error instanceof Error ? error.message : "unknown");
  }
  const latencyMs = Date.now() - started;
  const command = sanitizeCommand(raw, {
    itemIds: new Set(context.items.map((i) => i.id)),
    fieldKeys: new Set(context.pack.fields.map((f) => f.key)),
  });
  ctx.waitUntil(
    g.call({
      sub: who.sub,
      tier: who.tier,
      platform: who.platform,
      kind: command.kind,
      error: failed || raw === null,
      latencyMs,
      ...usage,
    }),
  );
  if (failed) return json({ error: "model_unavailable" }, 503);
  return json({
    command,
    quota: quotaBody(windows, mine),
    usage,
    latencyMs,
    model,
  });
}

// -------------------------------------------------------------------- speak

/**
 * Speaks a reply in a cloud voice: MP3 back. Short replies ("Of what?") are
 * cached at the edge for everyone, so they're instant and cost nothing;
 * everything else spends characters from the person's daily allowance.
 */
async function speak(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const who = await authed(request, env);
  if (!who) return json({ error: "unauthorized" }, 401);
  const body = (await readJson(request)) as Record<string, unknown> | null;
  const text = typeof body?.text === "string" ? body.text.replace(/\s+/g, " ").trim() : "";
  const voice = VOICES.find((v) => v.id === body?.voice)?.id;
  if (!text || !voice) return json({ error: "bad_request" }, 400);
  if (text.length > MAX_SPEECH_CHARS) return json({ error: "too_long" }, 413);

  const g = global(env);
  const cache = (globalThis as unknown as { caches?: { default?: EdgeCache } }).caches?.default;
  const cacheKey = new Request(
    `https://assist.getcompass.space/cache/speak/v1/${voice}/${await hashId(text)}`,
  );
  if (cache && text.length <= CACHE_SPEECH_CHARS) {
    const hit = await cache.match(cacheKey);
    if (hit) {
      ctx.waitUntil(g.speech({ chars: text.length, cached: true, error: false, latencyMs: 0, tier: who.tier }));
      return new Response(hit.body, {
        headers: { "Content-Type": "audio/mpeg", "X-Compass-Cache": "hit", "Cache-Control": "no-store" },
      });
    }
  }

  const limits = readLimits(env);
  const windows = speechWindows(who.tier, limits);
  const mine = await limiter(env, `s:${who.sub}`).hit(windows, text.length);
  if (!mine.ok) {
    ctx.waitUntil(g.limited(mine.blockedBy ?? "speech"));
    return limitedResponse(
      mine.blockedBy === "speech-day" ? "daily_quota" : "rate",
      mine.retryAfterSeconds ?? 60,
      windows,
      mine,
    );
  }
  const ip = await limiter(env, `ip:${clientIp(request)}`).hit(
    [{ name: "speech-chars-day", limit: limits.speechCharsPerIpPerDay, seconds: 86_400 }],
    text.length,
  );
  if (!ip.ok) {
    ctx.waitUntil(g.limited("speech-ip"));
    return limitedResponse("ip", ip.retryAfterSeconds ?? 3600);
  }
  const admitted = await g.admitSpeech(text.length, limits.globalSpeechCharsPerDay);
  if (!admitted.ok) return limitedResponse("busy", admitted.retryAfterSeconds);

  const started = Date.now();
  let audio: ArrayBuffer;
  try {
    const result = await withTimeout(
      env.AI.run(SPEECH_MODEL, { text, speaker: voice, encoding: "mp3" }),
      AI_TIMEOUT_MS,
    );
    audio = await new Response(result as BodyInit).arrayBuffer();
    if (audio.byteLength < 100) throw new Error("empty audio");
  } catch (error) {
    console.error("assist speech error", error instanceof Error ? error.message : "unknown");
    ctx.waitUntil(g.speech({ chars: text.length, cached: false, error: true, latencyMs: Date.now() - started, tier: who.tier }));
    return json({ error: "speech_unavailable" }, 503);
  }
  const latencyMs = Date.now() - started;
  ctx.waitUntil(g.speech({ chars: text.length, cached: false, error: false, latencyMs, tier: who.tier }));
  if (cache && text.length <= CACHE_SPEECH_CHARS) {
    ctx.waitUntil(
      cache.put(
        cacheKey,
        new Response(audio.slice(0), {
          headers: { "Content-Type": "audio/mpeg", "Cache-Control": "public, max-age=2592000" },
        }),
      ),
    );
  }
  return new Response(audio, {
    headers: {
      "Content-Type": "audio/mpeg",
      "Cache-Control": "no-store",
      "X-Compass-Cache": "miss",
      "X-Compass-Speech-Remaining": String(mine.remaining),
    },
  });
}

interface EdgeCache {
  match(request: Request): Promise<Response | undefined>;
  put(request: Request, response: Response): Promise<void>;
}

// ------------------------------------------------------------ quota, report

async function quota(request: Request, env: Env): Promise<Response> {
  const who = await authed(request, env);
  if (!who) return json({ error: "unauthorized" }, 401);
  const limits = readLimits(env);
  const windows = userWindows(who.tier, limits);
  const left = await limiter(env, `u:${who.sub}`).peek(windows);
  const sWindows = speechWindows(who.tier, limits);
  const sLeft = await limiter(env, `s:${who.sub}`).peek(sWindows);
  return json({
    tier: who.tier,
    quota: quotaBody(windows, left),
    speechQuota: quotaBody(sWindows, sLeft),
  });
}

async function report(request: Request, env: Env): Promise<Response> {
  const who = await authed(request, env);
  if (!who) return json({ error: "unauthorized" }, 401);
  const limits = readLimits(env);
  const ok = await limiter(env, `r:${who.sub}`).hit([
    { name: "reports-day", limit: limits.reportsPerDay, seconds: 86_400 },
  ]);
  if (!ok.ok) return limitedResponse("rate", ok.retryAfterSeconds ?? 3600);
  const body = (await readJson(request)) as Record<string, unknown> | null;
  if (!body || typeof body.counters !== "object") return json({ error: "bad_request" }, 400);
  await global(env).report(who.sub, body.counters);
  return json({ ok: true });
}

async function stats(request: Request, url: URL, env: Env): Promise<Response> {
  const token = request.headers.get("Authorization")?.replace(/^Bearer\s+/i, "") ?? "";
  if (!env.ADMIN_TOKEN || !(await sameSecret(token, env.ADMIN_TOKEN))) {
    return json({ error: "unauthorized" }, 401);
  }
  const days = Math.min(30, Math.max(1, Number(url.searchParams.get("days")) || 7));
  const daily = await global(env).days(days);
  const prices = {
    inputPerM: Number(env.PRICE_INPUT_PER_M ?? 0.051),
    outputPerM: Number(env.PRICE_OUTPUT_PER_M ?? 0.335),
    speechPerK: Number(env.PRICE_SPEECH_PER_K ?? 0.03),
  };
  return json({
    model: env.MODEL || DEFAULT_MODEL,
    limits: readLimits(env),
    summary: summarize(daily, prices),
    daily: url.searchParams.get("detail") ? daily : undefined,
  });
}

// ------------------------------------------------------------------ helpers

function limiter(env: Env, name: string) {
  return env.LIMITER.get(env.LIMITER.idFromName(name));
}

function global(env: Env) {
  return env.GLOBAL.get(env.GLOBAL.idFromName("global"));
}

async function authed(request: Request, env: Env): Promise<SessionPayload | null> {
  const header = request.headers.get("Authorization") ?? "";
  if (!header.startsWith("Bearer ")) return null;
  return verifySession(header.slice(7).trim(), env.TOKEN_SECRET);
}

function quotaBody(windows: Window[], left: { remaining: number; resetAt: number }) {
  return {
    perDay: windows[windows.length - 1].limit,
    perMinute: windows[0].limit,
    remaining: left.remaining,
    resetAt: new Date(left.resetAt).toISOString(),
  };
}

function limitedResponse(
  reason: "rate" | "daily_quota" | "ip" | "busy",
  retryAfterSeconds: number,
  windows?: Window[],
  left?: { remaining: number; resetAt: number },
): Response {
  return json(
    {
      error: "limited",
      reason,
      retryAfterSeconds,
      ...(windows && left ? { quota: quotaBody(windows, left) } : {}),
    },
    429,
    { "Retry-After": String(retryAfterSeconds) },
  );
}

function clientIp(request: Request): string {
  return request.headers.get("CF-Connecting-IP") ?? "unknown";
}

async function readJson(request: Request): Promise<unknown> {
  const text = await request.text();
  if (text.length > 32_000) return null;
  try {
    return JSON.parse(text);
  } catch {
    return null;
  }
}

function json(body: unknown, status = 200, headers: HeadersInit = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...headers },
  });
}

function corsHeaders(request: Request, env: Env): Record<string, string> {
  const origin = request.headers.get("Origin");
  const allowed = (env.ALLOWED_ORIGINS ?? "https://getcompass.space")
    .split(",")
    .map((s) => s.trim());
  if (!origin || !allowed.includes(origin)) return {};
  return {
    "Access-Control-Allow-Origin": origin,
    "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
    "Access-Control-Allow-Headers": "Authorization, Content-Type",
    "Access-Control-Max-Age": "86400",
    Vary: "Origin",
  };
}

async function sameSecret(a: string, b: string): Promise<boolean> {
  const enc = new TextEncoder();
  const [x, y] = await Promise.all([
    crypto.subtle.digest("SHA-256", enc.encode(a)),
    crypto.subtle.digest("SHA-256", enc.encode(b)),
  ]);
  const xa = new Uint8Array(x);
  const ya = new Uint8Array(y);
  let diff = 0;
  for (let i = 0; i < xa.length; i++) diff |= xa[i] ^ ya[i];
  return diff === 0;
}

function withTimeout<T>(promise: Promise<T>, ms: number): Promise<T> {
  return Promise.race([
    promise,
    new Promise<T>((_, reject) => setTimeout(() => reject(new Error("timeout")), ms)),
  ]);
}
