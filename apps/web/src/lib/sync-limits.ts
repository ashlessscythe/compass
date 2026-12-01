/**
 * Limits for POST /api/sync/push.
 *
 * The mobile client currently sends its whole outbox in one request, including
 * the full snapshot on first sync, so these are set well above a normal
 * inventory. Lower them once the client splits its outbox into batches.
 */

/** Most changes accepted in one push. */
export const MAX_PUSH_CHANGES = 5000;

/** Largest request body accepted, in bytes. */
export const MAX_PUSH_BODY_BYTES = 10 * 1024 * 1024;
