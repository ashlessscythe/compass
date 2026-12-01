/**
 * Small in-memory fixed-window rate limiter for public API routes.
 *
 * The site runs as a single Koyeb instance, so per-process counters are
 * enough to blunt scripted abuse of the waitlist and sign-in routes. If the
 * web service is ever scaled out, move the counters to a shared store
 * (Postgres or Redis) so limits hold across instances.
 */

export type RateLimitResult =
  { ok: true; remaining: number } | { ok: false; retryAfterSeconds: number };

export interface RateLimiter {
  check(key: string, now?: number): RateLimitResult;
  reset(): void;
}

interface Bucket {
  count: number;
  resetAt: number;
}

export function createRateLimiter(options: {
  limit: number;
  windowMs: number;
  /** Prune expired buckets once the map grows past this size. */
  maxKeys?: number;
}): RateLimiter {
  const { limit, windowMs, maxKeys = 10_000 } = options;
  const buckets = new Map<string, Bucket>();

  function prune(now: number) {
    for (const [key, bucket] of buckets) {
      if (bucket.resetAt <= now) {
        buckets.delete(key);
      }
    }
    // Still too many live keys (e.g. a spray of spoofed IPs): drop the
    // oldest so memory stays bounded. Map iteration is insertion order.
    while (buckets.size >= maxKeys) {
      const oldest = buckets.keys().next().value;
      if (oldest === undefined) break;
      buckets.delete(oldest);
    }
  }

  return {
    check(key, now = Date.now()) {
      let bucket = buckets.get(key);
      if (!bucket || bucket.resetAt <= now) {
        if (!bucket && buckets.size >= maxKeys) {
          prune(now);
        }
        bucket = { count: 0, resetAt: now + windowMs };
        buckets.set(key, bucket);
      }
      if (bucket.count >= limit) {
        return {
          ok: false,
          retryAfterSeconds: Math.max(1, Math.ceil((bucket.resetAt - now) / 1000)),
        };
      }
      bucket.count += 1;
      return { ok: true, remaining: limit - bucket.count };
    },
    reset() {
      buckets.clear();
    },
  };
}

/**
 * Best-effort client IP. Koyeb's edge sets `cf-connecting-ip` / `x-forwarded-for`;
 * we prefer the header a client can't override through the edge, then fall back.
 */
export function clientIp(headers: Headers): string {
  const direct =
    headers.get("cf-connecting-ip")?.trim() || headers.get("x-real-ip")?.trim();
  if (direct) return direct;
  const forwarded = headers.get("x-forwarded-for")?.split(",")[0]?.trim();
  return forwarded || "unknown";
}

/** Waitlist sign-ups: 5 per IP per 10 minutes. */
export const waitlistLimiter = createRateLimiter({ limit: 5, windowMs: 10 * 60_000 });

/** Sign-in (Apple + dev): 20 attempts per IP per 15 minutes. */
export const authLimiter = createRateLimiter({ limit: 20, windowMs: 15 * 60_000 });

export function retryAfterHeaders(retryAfterSeconds: number): HeadersInit {
  return { "Retry-After": String(retryAfterSeconds) };
}
