import { describe, expect, it } from "vitest";

import { resolveSyncDevSecret } from "@/lib/env";

describe("resolveSyncDevSecret", () => {
  it("is off when no secret is set", () => {
    expect(resolveSyncDevSecret({ NODE_ENV: "development" })).toBeUndefined();
  });

  it("uses the secret outside production", () => {
    expect(
      resolveSyncDevSecret({
        NODE_ENV: "development",
        COMPASS_SYNC_DEV_SECRET: " s3cret ",
      }),
    ).toBe("s3cret");
  });

  it("ignores the secret in production without the explicit opt-in", () => {
    expect(
      resolveSyncDevSecret({ NODE_ENV: "production", COMPASS_SYNC_DEV_SECRET: "s3cret" }),
    ).toBeUndefined();
    expect(
      resolveSyncDevSecret({
        NODE_ENV: "production",
        COMPASS_SYNC_DEV_SECRET: "s3cret",
        COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION: "1",
      }),
    ).toBeUndefined();
  });

  it("allows it in production only with COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION=true", () => {
    expect(
      resolveSyncDevSecret({
        NODE_ENV: "production",
        COMPASS_SYNC_DEV_SECRET: "s3cret",
        COMPASS_SYNC_DEV_AUTH_IN_PRODUCTION: "true",
      }),
    ).toBe("s3cret");
  });
});
