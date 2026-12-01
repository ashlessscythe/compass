import { describe, expect, it } from "vitest";

import { clientIp, createRateLimiter } from "@/lib/rate-limit";

describe("createRateLimiter", () => {
  it("allows up to the limit, then blocks until the window resets", () => {
    const limiter = createRateLimiter({ limit: 3, windowMs: 60_000 });
    const t0 = 1_000_000;
    expect(limiter.check("a", t0)).toEqual({ ok: true, remaining: 2 });
    expect(limiter.check("a", t0 + 1)).toEqual({ ok: true, remaining: 1 });
    expect(limiter.check("a", t0 + 2)).toEqual({ ok: true, remaining: 0 });
    expect(limiter.check("a", t0 + 30_000)).toEqual({ ok: false, retryAfterSeconds: 30 });
    expect(limiter.check("a", t0 + 60_000)).toEqual({ ok: true, remaining: 2 });
  });

  it("tracks keys independently", () => {
    const limiter = createRateLimiter({ limit: 1, windowMs: 60_000 });
    expect(limiter.check("a", 0).ok).toBe(true);
    expect(limiter.check("a", 1).ok).toBe(false);
    expect(limiter.check("b", 1).ok).toBe(true);
  });

  it("keeps memory bounded when many keys arrive", () => {
    const limiter = createRateLimiter({ limit: 1, windowMs: 60_000, maxKeys: 10 });
    for (let i = 0; i < 100; i++) {
      expect(limiter.check(`ip-${i}`, 0).ok).toBe(true);
    }
    // The newest key is still tracked after pruning.
    expect(limiter.check("ip-99", 1).ok).toBe(false);
  });
});

describe("clientIp", () => {
  it("prefers cf-connecting-ip, then x-real-ip, then the first x-forwarded-for hop", () => {
    expect(
      clientIp(
        new Headers({ "cf-connecting-ip": "1.1.1.1", "x-forwarded-for": "9.9.9.9" }),
      ),
    ).toBe("1.1.1.1");
    expect(clientIp(new Headers({ "x-real-ip": "2.2.2.2" }))).toBe("2.2.2.2");
    expect(clientIp(new Headers({ "x-forwarded-for": "3.3.3.3, 10.0.0.1" }))).toBe(
      "3.3.3.3",
    );
    expect(clientIp(new Headers())).toBe("unknown");
  });
});
