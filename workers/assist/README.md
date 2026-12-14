# compass-assist

Smart understanding for Compass voice mode and quick add. When the app's
own rules can't read a sentence (and the phone has no Apple Intelligence),
the app sends it here with the pack's field names and the names of the
person's places and likely items. Workers AI (Qwen3 30B A3B by default)
turns it into the same structured command the rules produce. The app
confirms every change; there is no delete.

- `POST /v1/session` install id (+ RevenueCat id) → 12-hour signed token, tier
- `POST /v1/interpret` token + sentence + context → command
- `POST /v1/speak` token + reply text + voice → MP3 in a cloud voice
  (Deepgram Aura-2 on Workers AI)
- `GET /v1/voices` → the cloud voices on offer
- `GET /v1/quota` token → calls and speech characters left today
- `POST /v1/report` token + counts-only app stats (opt-in in the app)
- `GET /v1/stats?days=7` admin token → fallback rate, on-device vs cloud
  split, latency, tokens, cost per 1,000 calls and per active person-day,
  limit hits (`&detail=1` adds the daily rows)

Nothing anyone says is stored or logged; only counts and timings. For
speech the app sends the text of Compass's own reply, never audio.
Replies up to 160 characters ("Of what?") are cached at the edge for 30
days, keyed by voice and a hash of the text, and a cache hit doesn't count
against anyone's allowance.

## Limits

Defaults in `src/limits.ts`, overridable with Worker vars
(`LIMIT_FREE_PER_DAY`, `LIMIT_PRO_PER_DAY`, `LIMIT_FREE_PER_MINUTE`,
`LIMIT_PRO_PER_MINUTE`, `LIMIT_PER_IP_PER_DAY`,
`LIMIT_SESSIONS_PER_IP_PER_HOUR`, `LIMIT_GLOBAL_PER_DAY`):
free 25/day and 6/minute, Pro 250/day and 15/minute, 600 calls per IP per
day, 20 sessions per IP per hour, 20,000 model calls per UTC day overall.

Cloud speech is counted in characters (`LIMIT_FREE_SPEECH_CHARS_PER_DAY`,
`LIMIT_PRO_SPEECH_CHARS_PER_DAY`, `LIMIT_FREE_SPEECH_CHARS_PER_MINUTE`,
`LIMIT_PRO_SPEECH_CHARS_PER_MINUTE`, `LIMIT_SPEECH_CHARS_PER_IP_PER_DAY`,
`LIMIT_GLOBAL_SPEECH_CHARS_PER_DAY`): free 2,500 a day (about 50 replies)
and 1,200 a minute, Pro 25,000 a day and 3,000 a minute, 75,000 per IP per
day, 300,000 per UTC day overall (about $9 a day at Aura-2's $0.030 per
1,000 characters). When any of them runs out the app speaks with the
phone's own voice.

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
