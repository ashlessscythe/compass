import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const upsert = vi.fn(async () => ({ id: "user-1" }));
const deleteMany = vi.fn(async () => ({ count: 1 }));
const applyPushChanges = vi.fn(async () => ({ applied: 1, cursor: "c1" }));

vi.mock("@/lib/db", () => ({
  getPrisma: () => ({ waitlistEntry: { upsert }, syncUser: { upsert, deleteMany } }),
}));
vi.mock("@/lib/sync-auth", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/sync-auth")>()),
  resolveSession: vi.fn(async (header: string | null) =>
    header === "Bearer good" ? { id: "user-1" } : null,
  ),
  createSessionForUser: vi.fn(async () => ({
    sessionToken: "tok",
    expiresAt: new Date("2030-01-01T00:00:00Z"),
  })),
}));
vi.mock("@/lib/sync-engine", async (importOriginal) => ({
  ...(await importOriginal<typeof import("@/lib/sync-engine")>()),
  applyPushChanges,
}));

function post(path: string, body: unknown, headers: Record<string, string> = {}) {
  return new Request(`http://localhost${path}`, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: typeof body === "string" ? body : JSON.stringify(body),
  });
}

async function loadRoutes(extraEnv: Record<string, string> = {}) {
  vi.resetModules();
  vi.stubEnv("DATABASE_URL", "postgresql://test");
  for (const [k, v] of Object.entries(extraEnv)) vi.stubEnv(k, v);
  return {
    waitlist: await import("@/app/api/waitlist/route"),
    dev: await import("@/app/api/auth/dev/route"),
    apple: await import("@/app/api/auth/apple/route"),
    push: await import("@/app/api/sync/push/route"),
    account: await import("@/app/api/sync/account/route"),
    limits: await import("@/lib/sync-limits"),
  };
}

beforeEach(() => {
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "error").mockImplementation(() => {});
});

afterEach(() => {
  vi.unstubAllEnvs();
  vi.restoreAllMocks();
});

describe("POST /api/waitlist rate limit", () => {
  it("returns 429 with Retry-After after 5 sign-ups from one IP", async () => {
    const { waitlist } = await loadRoutes();
    const ip = { "x-forwarded-for": "203.0.113.5" };
    for (let i = 0; i < 5; i++) {
      const res = await waitlist.POST(post("/api/waitlist", { email: `a${i}@b.co` }, ip));
      expect(res.status).toBe(200);
    }
    const blocked = await waitlist.POST(post("/api/waitlist", { email: "x@b.co" }, ip));
    expect(blocked.status).toBe(429);
    expect(Number(blocked.headers.get("retry-after"))).toBeGreaterThan(0);

    const other = await waitlist.POST(
      post("/api/waitlist", { email: "y@b.co" }, { "x-forwarded-for": "203.0.113.6" }),
    );
    expect(other.status).toBe(200);
  });
});

describe("POST /api/auth/* rate limit", () => {
  it("shares one sign-in budget across Apple and dev routes per IP", async () => {
    const { apple, dev } = await loadRoutes({
      NODE_ENV: "test",
      COMPASS_SYNC_DEV_SECRET: "s",
    });
    const ip = { "cf-connecting-ip": "198.51.100.7" };
    for (let i = 0; i < 10; i++) {
      await apple.POST(post("/api/auth/apple", {}, ip));
      await dev.POST(post("/api/auth/dev", { secret: "wrong", deviceId: "d" }, ip));
    }
    const res = await dev.POST(post("/api/auth/dev", { secret: "s", deviceId: "d" }, ip));
    expect(res.status).toBe(429);
  });
});

describe("POST /api/auth/dev in production", () => {
  it("is disabled when only the secret is set", async () => {
    const { dev } = await loadRoutes({
      NODE_ENV: "production",
      COMPASS_SYNC_DEV_SECRET: "s",
    });
    const res = await dev.POST(post("/api/auth/dev", { secret: "s", deviceId: "d" }));
    expect(res.status).toBe(404);
  });

  it("works with the explicit opt-in", async () => {
    const { dev } = await loadRoutes({
      NODE_ENV: "production",
      COMPASS_SYNC_DEV_SECRET: "s",
      COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION: "true",
    });
    const res = await dev.POST(post("/api/auth/dev", { secret: "s", deviceId: "d" }));
    expect(res.status).toBe(200);
    expect((await res.json()).ok).toBe(true);
  });
});

describe("POST /api/sync/push batch limits", () => {
  const change = (i: number) => ({
    entityType: "location",
    entityId: `loc-${i}`,
    op: "delete",
    updatedAt: "2026-12-01T00:00:00.000Z",
  });
  const auth = { authorization: "Bearer good" };

  it("accepts a batch at the cap", async () => {
    const { push, limits } = await loadRoutes();
    const changes = Array.from({ length: limits.MAX_PUSH_CHANGES }, (_, i) => change(i));
    const res = await push.POST(post("/api/sync/push", { changes }, auth));
    expect(res.status).toBe(200);
  });

  it("rejects a batch over the cap with 413 before applying anything", async () => {
    const { push, limits } = await loadRoutes();
    applyPushChanges.mockClear();
    const changes = Array.from({ length: limits.MAX_PUSH_CHANGES + 1 }, (_, i) =>
      change(i),
    );
    const res = await push.POST(post("/api/sync/push", { changes }, auth));
    expect(res.status).toBe(413);
    expect(applyPushChanges).not.toHaveBeenCalled();
  });

  it("rejects an oversized body by Content-Length and by actual size", async () => {
    const { push, limits } = await loadRoutes();
    const declared = await push.POST(
      post(
        "/api/sync/push",
        { changes: [] },
        {
          ...auth,
          "content-length": String(limits.MAX_PUSH_BODY_BYTES + 1),
        },
      ),
    );
    expect(declared.status).toBe(413);

    const big = JSON.stringify({
      changes: [],
      pad: "x".repeat(limits.MAX_PUSH_BODY_BYTES),
    });
    const actual = await push.POST(post("/api/sync/push", big, auth));
    expect(actual.status).toBe(413);
  });

  it("still requires auth first", async () => {
    const { push } = await loadRoutes();
    const res = await push.POST(post("/api/sync/push", { changes: [] }));
    expect(res.status).toBe(401);
  });
});

describe("DELETE /api/sync/account", () => {
  function del(headers: Record<string, string> = {}) {
    return new Request("http://localhost/api/sync/account", { method: "DELETE", headers });
  }

  it("requires a valid session and deletes nothing without one", async () => {
    const { account } = await loadRoutes();
    deleteMany.mockClear();
    const res = await account.DELETE(del());
    expect(res.status).toBe(401);
    const bad = await account.DELETE(del({ authorization: "Bearer nope" }));
    expect(bad.status).toBe(401);
    expect(deleteMany).not.toHaveBeenCalled();
  });

  it("deletes only the signed-in account (data cascades in the schema)", async () => {
    const { account } = await loadRoutes();
    deleteMany.mockClear();
    const res = await account.DELETE(del({ authorization: "Bearer good" }));
    expect(res.status).toBe(200);
    expect((await res.json()).ok).toBe(true);
    expect(deleteMany).toHaveBeenCalledWith({ where: { id: "user-1" } });
  });

  it("reports a server error without claiming success", async () => {
    const { account } = await loadRoutes();
    deleteMany.mockRejectedValueOnce(new Error("db down"));
    const res = await account.DELETE(del({ authorization: "Bearer good" }));
    expect(res.status).toBe(500);
    expect((await res.json()).ok).toBe(false);
  });
});
