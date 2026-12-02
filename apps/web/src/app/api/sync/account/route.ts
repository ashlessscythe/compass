import { NextResponse } from "next/server";
import type { SyncAccountDeleteResponse } from "@compass/api";

import { getPrisma } from "@/lib/db";
import { hasDatabase } from "@/lib/env";
import { resolveSession } from "@/lib/sync-auth";

function json(body: SyncAccountDeleteResponse, status = 200) {
  return NextResponse.json(body, { status });
}

/**
 * Permanently delete the signed-in Sync account (App Review guideline
 * 5.1.1(v)). Removing the `sync_users` row cascades to every session,
 * replica row (locations, containers, assets, asset types) and tombstone
 * owned by that account. Inventory on the user's devices is untouched.
 */
export async function DELETE(request: Request) {
  if (!hasDatabase) {
    return json({ ok: false, message: "Database not configured." }, 503);
  }

  const user = await resolveSession(request.headers.get("authorization"));
  if (!user) {
    return json({ ok: false, message: "Unauthorized." }, 401);
  }

  try {
    await getPrisma().syncUser.deleteMany({ where: { id: user.id } });
    return json({ ok: true });
  } catch (error) {
    console.error("[sync/account] delete failed", error);
    return json({ ok: false, message: "Unable to delete the account right now." }, 500);
  }
}
