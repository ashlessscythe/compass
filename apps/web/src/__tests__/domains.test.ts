import { describe, expect, it } from "vitest";

import { GET as listPacks } from "@/app/api/domains/route";
import { GET as getPack } from "@/app/api/domains/[packId]/route";
import sitemap from "@/app/sitemap";

const bundled = ["mtg", "jewelry", "clothing", "electronics", "tools"];

describe("domain packs on the site", () => {
  it("lists every pack the app bundles", async () => {
    const res = await listPacks();
    const body = (await res.json()) as { packs: { id: string }[] };
    expect(body.packs.map((p) => p.id).sort()).toEqual([...bundled].sort());
  });

  it.each(bundled)("serves the %s manifest", async (packId) => {
    const res = await getPack(new Request(`http://localhost/api/domains/${packId}`), {
      params: Promise.resolve({ packId }),
    });
    expect(res.status).toBe(200);
    const pack = (await res.json()) as { id: string; assetTypes: unknown[] };
    expect(pack.id).toBe(packId);
    expect(pack.assetTypes.length).toBeGreaterThan(0);
  });

  it("puts each pack page in the sitemap", () => {
    const urls = sitemap().map((entry) => entry.url);
    for (const packId of bundled) {
      expect(urls.some((u) => u.endsWith(`/docs/domains/${packId}`))).toBe(true);
    }
  });
});
