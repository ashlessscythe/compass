import { createHash, timingSafeEqual } from "node:crypto";

import { NextResponse } from "next/server";
import type { AuthResponse } from "@compass/api";

import { getPrisma } from "@/lib/db";
import { env, hasDatabase } from "@/lib/env";
import { authLimiter, clientIp, retryAfterHeaders } from "@/lib/rate-limit";
import { asIso, createSessionForUser } from "@/lib/sync-auth";

/** Constant-time compare so the secret can't be recovered via response timing. */
function secretMatches(provided: string, expected: string): boolean {
  const a = createHash("sha256").update(provided).digest();
  const b = createHash("sha256").update(expected).digest();
  return timingSafeEqual(a, b);
}

function json(body: AuthResponse, status = 200, headers?: HeadersInit) {
  return NextResponse.json(body, { status, headers });
}

/**
 * Dev/simulator auth when COMPASS_SYNC_DEV_SECRET is set. Disabled in
 * production unless COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION=true (see lib/env).
 */
export async function POST(request: Request) {
  const limited = authLimiter.check(clientIp(request.headers));
  if (!limited.ok) {
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Too many sign-in attempts. Please try again later.",
      },
      429,
      retryAfterHeaders(limited.retryAfterSeconds),
    );
  }

  if (!hasDatabase) {
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Database is not configured.",
      },
      503,
    );
  }

  if (!env.syncDevSecret) {
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Dev sync auth is disabled.",
      },
      404,
    );
  }

  let payload: unknown;
  try {
    payload = await request.json();
  } catch {
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Invalid JSON body.",
      },
      400,
    );
  }

  const secret =
    typeof payload === "object" &&
    payload !== null &&
    "secret" in payload &&
    typeof (payload as { secret: unknown }).secret === "string"
      ? (payload as { secret: string }).secret
      : "";
  const deviceId =
    typeof payload === "object" &&
    payload !== null &&
    "deviceId" in payload &&
    typeof (payload as { deviceId: unknown }).deviceId === "string"
      ? (payload as { deviceId: string }).deviceId.trim().slice(0, 128)
      : "";

  if (!secretMatches(secret, env.syncDevSecret) || !deviceId) {
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Invalid secret or deviceId.",
      },
      401,
    );
  }

  const devKey = `dev:${deviceId}`;
  try {
    const prisma = getPrisma();
    const user = await prisma.syncUser.upsert({
      where: { devKey },
      create: { devKey },
      update: {},
    });
    const session = await createSessionForUser(user.id);
    return json({
      ok: true,
      sessionToken: session.sessionToken,
      userId: user.id,
      expiresAt: asIso(session.expiresAt),
    });
  } catch (error) {
    console.error("[auth/dev] failed", error);
    return json(
      {
        ok: false,
        sessionToken: "",
        userId: "",
        expiresAt: "",
        message: "Unable to create dev session.",
      },
      500,
    );
  }
}
