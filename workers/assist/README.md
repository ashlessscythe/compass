# compass-assist

Smart understanding for Compass voice mode and quick add. When the app's
own rules can't read a sentence (and the phone has no Apple Intelligence),
the app sends it here with the pack's field names and the names of the
person's places and likely items. Workers AI (Qwen3 30B A3B by default)
turns it into the same structured command the rules produce. The app
confirms every change; there is no delete.

- `POST /v1/session` install id (+ RevenueCat id) → 12-hour signed token, tier
- `POST /v1/interpret` token + sentence + context → command
- `GET /v1/quota` token → calls left today
- `POST /v1/report` token + counts-only app stats (opt-in in the app)
- `GET /v1/stats?days=7` admin token → fallback rate, on-device vs cloud
  split, latency, tokens, cost per 1,000 calls and per active person-day,
  limit hits (`&detail=1` adds the daily rows)

Nothing anyone says is stored or logged; only counts and timings.

## Limits

Defaults in `src/limits.ts`, overridable with Worker vars
(`LIMIT_FREE_PER_DAY`, `LIMIT_PRO_PER_DAY`, `LIMIT_FREE_PER_MINUTE`,
`LIMIT_PRO_PER_MINUTE`, `LIMIT_PER_IP_PER_DAY`,
`LIMIT_SESSIONS_PER_IP_PER_HOUR`, `LIMIT_GLOBAL_PER_DAY`):
free 25/day and 6/minute, Pro 250/day and 15/minute, 600 calls per IP per
day, 20 sessions per IP per hour, 20,000 model calls per UTC day overall.

"Pro" means any paid RevenueCat entitlement (`pro`, `compass`, `sync`,
`sync_plus`). Without the `REVENUECAT_SECRET_KEY` secret everyone gets the
free allowance.

## Deploy

Workers Builds deploys this folder on pushes to `dev` that touch it
(`npx wrangler@4 deploy`). Secrets: `TOKEN_SECRET`, `ADMIN_TOKEN`,
optional `REVENUECAT_SECRET_KEY` (`wrangler secret put …`).

## Test

```sh
node --test workers/assist/test/*.test.ts   # Node 22.18+
```
