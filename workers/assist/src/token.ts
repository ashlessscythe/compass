/**
 * Short-lived signed session tokens: base64url(JSON payload).base64url(HMAC).
 * The payload names a hashed install/RevenueCat id and the tier, never the
 * raw id.
 */

import type { Tier } from "./limits.ts";

export interface SessionPayload {
  /** sha256 of the app's id, truncated: stable per install, not reversible. */
  sub: string;
  tier: Tier;
  platform: string;
  /** Unix seconds. */
  exp: number;
}

const encoder = new TextEncoder();

function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function fromB64url(value: string): Uint8Array {
  const s = atob(value.replace(/-/g, "+").replace(/_/g, "/"));
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
  return out;
}

async function key(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    encoder.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
}

export async function hashId(id: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", encoder.encode(`compass-assist:${id}`));
  return b64url(new Uint8Array(digest)).slice(0, 22);
}

export async function signSession(payload: SessionPayload, secret: string): Promise<string> {
  const body = b64url(encoder.encode(JSON.stringify(payload)));
  const sig = await crypto.subtle.sign("HMAC", await key(secret), encoder.encode(body));
  return `${body}.${b64url(new Uint8Array(sig))}`;
}

export async function verifySession(
  token: string,
  secret: string,
  nowSeconds = Math.floor(Date.now() / 1000),
): Promise<SessionPayload | null> {
  const [body, sig, extra] = token.split(".");
  if (!body || !sig || extra !== undefined) return null;
  let ok = false;
  try {
    ok = await crypto.subtle.verify(
      "HMAC",
      await key(secret),
      fromB64url(sig),
      encoder.encode(body),
    );
  } catch {
    return null;
  }
  if (!ok) return null;
  try {
    const payload = JSON.parse(new TextDecoder().decode(fromB64url(body))) as SessionPayload;
    if (typeof payload.sub !== "string" || typeof payload.exp !== "number") return null;
    if (payload.exp < nowSeconds) return null;
    if (payload.tier !== "free" && payload.tier !== "pro") return null;
    return payload;
  } catch {
    return null;
  }
}
