/**
 * Server-side web env. Next.js loads `apps/web/.env*` — put secrets in `.env.local`.
 *
 * Do not import this module from client components. `NEXT_PUBLIC_*` is already
 * inlined; everything else (DATABASE_URL, API keys) must stay on the server.
 *
 * Inventory truth is on-device SQLite. This database also holds Sync replica
 * tables (`sync_*`) when the sync protocol is enabled — see docs/sync-protocol.md.
 */

function optional(name: string): string | undefined {
  const value = process.env[name]?.trim();
  return value ? value : undefined;
}

/**
 * The dev sign-in secret is ignored in production unless
 * COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION=true is also set. That keeps a leftover
 * COMPASS_SYNC_DEV_SECRET from quietly opening /api/auth/dev on the live site,
 * while still allowing a deliberate, temporary TestFlight sync test.
 */
export function resolveSyncDevSecret(
  source: NodeJS.ProcessEnv = process.env,
): string | undefined {
  const secret = source.COMPASS_SYNC_DEV_SECRET?.trim();
  if (!secret) return undefined;
  if (source.NODE_ENV === "production") {
    const optIn = source.COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION?.trim().toLowerCase();
    if (optIn !== "true") return undefined;
  }
  return secret;
}

export const env = {
  siteUrl: optional("NEXT_PUBLIC_SITE_URL"),
  databaseUrl: optional("DATABASE_URL"),
  resendApiKey: optional("RESEND_API_KEY"),
  waitlistNotifyTo: optional("WAITLIST_NOTIFY_TO"),
  compassApiSecret: optional("COMPASS_API_SECRET"),
  /** Apple Services ID or iOS bundle id used as JWT audience. */
  appleClientId: optional("APPLE_CLIENT_ID"),
  /** Enables POST /api/auth/dev for simulator sync testing (off in production by default). */
  syncDevSecret: resolveSyncDevSecret(),
} as const;

export const hasDatabase = Boolean(env.databaseUrl);

if (
  process.env.COMPASS_SYNC_DEV_SECRET?.trim() &&
  process.env.NODE_ENV === "production"
) {
  console.warn(
    env.syncDevSecret
      ? "[env] Dev sign-in is ENABLED in production (COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION=true). Remove it when TestFlight testing ends."
      : "[env] COMPASS_SYNC_DEV_SECRET is set in production but ignored. Remove it from the deploy env.",
  );
}
