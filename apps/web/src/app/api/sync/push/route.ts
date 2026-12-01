import { NextResponse } from "next/server";
import type { SyncPushResponse } from "@compass/api";

import { hasDatabase } from "@/lib/env";
import { applyPushChanges, parseChanges } from "@/lib/sync-engine";
import { resolveSession } from "@/lib/sync-auth";
import { MAX_PUSH_BODY_BYTES, MAX_PUSH_CHANGES } from "@/lib/sync-limits";

function tooLarge(message: string) {
  return NextResponse.json(
    { ok: false, applied: 0, cursor: "", message },
    { status: 413 },
  );
}

export async function POST(request: Request) {
  if (!hasDatabase) {
    return NextResponse.json(
      { ok: false, applied: 0, cursor: "", message: "Database not configured." },
      { status: 503 },
    );
  }

  const user = await resolveSession(request.headers.get("authorization"));
  if (!user) {
    return NextResponse.json(
      { ok: false, applied: 0, cursor: "", message: "Unauthorized." },
      { status: 401 },
    );
  }

  const declaredLength = Number(request.headers.get("content-length") ?? "");
  if (Number.isFinite(declaredLength) && declaredLength > MAX_PUSH_BODY_BYTES) {
    return tooLarge("Request body too large.");
  }

  let payload: unknown;
  try {
    const text = await request.text();
    if (Buffer.byteLength(text, "utf8") > MAX_PUSH_BODY_BYTES) {
      return tooLarge("Request body too large.");
    }
    payload = JSON.parse(text);
  } catch {
    return NextResponse.json(
      { ok: false, applied: 0, cursor: "", message: "Invalid JSON." },
      { status: 400 },
    );
  }

  const rawChanges =
    typeof payload === "object" && payload !== null && "changes" in payload
      ? (payload as { changes: unknown }).changes
      : undefined;

  if (Array.isArray(rawChanges) && rawChanges.length > MAX_PUSH_CHANGES) {
    return tooLarge(
      `Too many changes in one push (max ${MAX_PUSH_CHANGES}). Send them in smaller batches.`,
    );
  }

  const changes = rawChanges === undefined ? null : parseChanges(rawChanges);

  if (!changes) {
    return NextResponse.json(
      { ok: false, applied: 0, cursor: "", message: "Invalid changes." },
      { status: 400 },
    );
  }

  try {
    const result = await applyPushChanges(user.id, changes);
    const body: SyncPushResponse = {
      ok: true,
      applied: result.applied,
      cursor: result.cursor,
    };
    return NextResponse.json(body);
  } catch (error) {
    console.error("[sync/push] failed", error);
    return NextResponse.json(
      { ok: false, applied: 0, cursor: "", message: "Push failed." },
      { status: 500 },
    );
  }
}
