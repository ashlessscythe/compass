# Roadmap

## Now — Foundation

- [x] Monorepo scaffolding
- [x] Marketing website (`apps/web`)
- [x] Shared packages (`api`, `branding`, `ui`)
- [x] Waitlist capture endpoint
- [x] Documentation (vision, architecture, branding)
- [x] Flutter mobile scaffold initialization
- [x] Persist waitlist to a durable store
- [x] Generic domain schema foundation (see [taxonomy.md](./taxonomy.md))

The Flutter client (`apps/mobile`) ships Clean Architecture layers, domain entities, Riverpod, GoRouter, and an on-device Drift location graph (places, containers, assets) with name search.

iOS UI craft for the location graph is through UX-6 (stills). Store products are Pro lifetime + Sync monthly/yearly (legacy `compass_monthly` still grants Pro). Offline catalog art hardened. Feature entitlements (Free / Pro / Sync) are in place. Offline-first sync protocol (v0) ships structured Postgres replica + client outbox. Sequence and exit criteria: [mobile-ux.md](./mobile-ux.md). Monetization model: [monetization.md](./monetization.md). Sync protocol: [sync-protocol.md](./sync-protocol.md).

Visual polish pass (Dec 2026): one design system across screens. Theme tokens now cover buttons, inputs, sheets, dialogs, menus, snackbars and the Material 3 container colors (which had fallen back to the purple baseline). Inter and Space Grotesk ship in `assets/fonts`, so text never waits on a download and every weight is a real font file. Shared row cards, counted section headers, dashed add rows, empty states with an icon, a single metrics card on the domain home, and a grouped details card that folds empty fields away.
- [ ] Recapture App Store screenshots with the polished UI (`tool/capture_store_screenshots.sh`)

## Next — MTG MVP

- [x] Local asset + location data model (on-device SQLite; see architecture)
- [x] Nested containers (location = place, container = vessel)
- [x] Search: item → location path
- [x] iOS UX pass (first run → confirm delete → move → chrome → sheets → stills)
- [x] NFC tag association for containers (chip UID; Home → Scan NFC)
- [x] Import from CSV (Deckbox / Moxfield / generic headers → container; Settings → Import CSV)
- [x] Import adapters for Deckbox and Moxfield (header dialects on the shared CSV surface)
- [x] Scryfall catalog for MTG images/stats (CardMetadataProvider; local SQLite + bulk; thumbs / full art)
- [x] Themes + transitional subscription (Dark/Light/Gray free; ambience + accent + bulk refetch via RevenueCat `compass` → Pro features)
- [x] Offline catalog art (match prefetches small+normal; soft-fail + small fallback when airplane)
- [x] Other printings: tap a printing to preview art, set, number, rarity, finishes, frame and prices; apply only from the preview (back/dismiss changes nothing)
- [x] Zoom on card art: tap the art on the item page or a printing preview to open a full-screen viewer with pinch, pan and double-tap zoom (flip for multi-face cards). Loads Scryfall large (HD) art for everyone, keeping normal art until it arrives; swipe any direction or tap outside the art to close
- [x] Monetization architecture + feature entitlements (Free / Pro / Sync; mock tier provider; see [monetization.md](./monetization.md))
- [x] Remap Themes / bulk refetch gates from binary `compass` monthly checks → Pro `canUse(Feature)`
- [x] Offline-first sync protocol (v0) — local graph remains source of truth; Postgres replica + push/pull; Sync-gated (see [sync-protocol.md](./sync-protocol.md))
- [x] Quick add: type plain English ("make a blue box in the shelf in my kitchen", "add my ring to the red crate") from a Quick add button on home, place and container pages. An on-device parser (verbs, in/to chains, typo-tolerant name matching) shows a live preview of what is found and what will be created, one tap creates it, a picker settles names that match twice, and a bare "add …" lands on the current page. Tap tiles build the sentence; an (i) explains the grammar. Items open on their page for details; places now list items set down loose in them. Lists ("a bracelet, a ring and a pendant") make several items in one tap and stay on the page; a shared noun spreads over a list ("pendants: jasper, onyx and carbuncle"); with no "to …" and no page to land on it asks "Where?" with recent containers and a search, and "Here" can be changed; same-named matches ("You have 3 drawers. Which one?") show their paths and item counts; in MTG new cards match Scryfall in the background
- [x] Voice mode (0.7.0): a mic above Quick add opens a hands-free assistant. Each turn is spoken and captioned, entirely on the phone (0.7.1): iOS on-device recognition is required (never Apple's servers) and replies use the built-in voice; a phone without an on-device model for its language gets typing and a note on why, and Android types only. Settings › Voice › "Keep voice on this phone" (on by default, 0.7.2) can be turned off to let the phone's speech service use its servers, which also turns listening on for Android. A turn ends after 1.8 seconds of silence unless the sentence is left hanging ("add a ring and…", "put it in the…"), in which case it keeps listening and adds the rest; a transcript that iOS restarts after a pause is joined back together, and the voice takes the audio session back from the recogniser before each reply so replies are heard. It adds with the quick add parser ("add three rings, a diamond a gemstone and a pearl" → "Where do they go?" → "You have two black cases: garage and bedroom. Which one?"), navigates ("go to the bedroom", "go back", "where am I"), lists ("what do you see", "what's in the black case"; more than 3 things are only counted, "The black case has 7 pieces", until "more details" breaks them down: "3 rings, 3 pendants and a necklace"), describes ("what's the necklace" reads the pack fields, where it is and notes) and finds ("where's my watch"). New places and containers need a spoken yes; items into existing containers just say "Added". Side-talk ("yeah, I'll be right there") is ignored quietly and an open question stays open; a short "didn't catch that" only after three misses; low-confidence results are ignored. Hands-free can be switched to tap-to-talk, and typing works where speech isn't available. Pack manifests (1.2.0) gained a `voice` section (item noun, owner word, group by noun or name, example items, fields to read aloud), which quick add tiles now use too, so new packs need no code
- [x] Voice details and speaking styles (0.8.0): "update the description" asks "Of what?", finds the thing (by name or by type: "the shoes" → "You have seven shoes. Which one?", "list them" names them), then walks through the pack's details one question at a time ("Size?" → "9 and a half" → "Got it, style or name?"), saving each answer straight away. Enum answers match the pack's options ("brand new" → New, "near mint" → Near Mint). "Anything else?" takes details of your own ("trim color" → "What's the trim color?"), kept as "Trim color: white" lines in the notes. "Trim color black, sorry" corrects any detail at any point; "skip" moves on; "done" ends it; "where are we" is answered without losing the question; side-talk is still ignored. Which details are asked, in what order and how they're worded come from the pack's `voice.edit` and `voice.ask` (manifests 1.3.0; `ask` can give Slow and Fast wordings). Settings › Voice › Speaking style: Slow (full sentences, slower voice, 2.5 s pause), Normal, or Fast (just the question, quicker voice); Normal and Fast keep the 1.8 s pause
- [x] Voice fixes (0.8.1): words heard before the recogniser stops on its own (iOS after a pause, with no final transcript) are now acted on instead of dropped; a recogniser that dies quietly is restarted, and one that keeps failing stops with a "Listen again" button under the mic (tapping the mic also always starts listening again, even mid-reply). A mic in an item's top bar opens voice mode already filling in that item's details. "Update the necklace's description" and "updated description" are understood
- [x] Voice fixes (0.8.2): words iOS was still revising are no longer doubled ("Un Unk Unknown", "Bra Bras Brass", "10 and a 10 1/2"); every pack's walk ends with "Description?" (pack can place or reword it as `notes` in `voice.edit`/`voice.ask`), and a sentence at "Anything else?" ("there's a little scuff on the top left corner") is added to the description instead of dropped as side-talk; spoken options match by word stem ("moderate" → Moderately Played, "non-foil" → Nonfoil); "10 1/2", "10½" and "ten and a half" save as 10.5. Card pages (MTG) now show the description, with an edit button, and the pack details (condition, finish, language…)
- [x] Voice reset and "too much" (0.8.3): "reset" / "start over" (also "no no, start over") clears any open question, choice or details walk at any point, is never taken as a value, and says that saved details stay saved; anything said after it runs fresh. A turn with more than two commands, more than 8 things to add, or over 40 words gets "That's a lot at once. Try one thing at a time." (wording per speaking style) and nothing is done; a long description while filling in details is still fine
- [x] Pack-worded detail questions (0.8.4, manifests 1.4.0): every question in "update the description" comes from the pack, in all three speaking styles: each field ("What kind of piece?", "What metal?", "Any stones?"; MTG "What language?"), the description step (jewelry "Any wear, engraving or story?", MTG "Any wear on the card?", placed with `notes` in `voice.edit`) and the closing question (`ask.more`: jewelry "Anything else, like a hallmark or an appraisal?", MTG "…like a signature or an alter?" in Slow). Packs without wording fall back to the field name
- [x] Better on-phone voices and hearing (0.9.1): the recogniser is told which words to expect, so your own place, container and item names (newest first) and the pack's detail names and options ("Near Mint", "Nonfoil", "Sterling silver") are heard right more often (iOS contextual strings, up to 100 per turn; speech_to_text 7.6.0-beta.4). Replies use the best Enhanced or Premium voice installed for the phone's language instead of the small default one, and Settings › Voice › Voice lists the installed voices by quality with a sample button and says how to download better ones (iOS Settings › General › Read & Speak › Voices). On iOS 26, Settings › Voice › "Newer speech engine" (off by default) listens with Apple's SpeechTranscriber instead, still on the phone; it can't take the word hints, so the classic recogniser stays the default. PRs now build the iOS app for the simulator, so native code is checked before it reaches TestFlight

Pricing model: **Free** = complete local app; **Pro** = lifetime advanced software; **Sync** = cloud subscription. See [monetization.md](./monetization.md) and [apps/mobile/docs/entitlements.md](../apps/mobile/docs/entitlements.md). Legacy `compass_monthly` remains mapped to Pro for existing TestFlight subscribers; it is not in the current offering.

TestFlight builds now upload automatically on every mobile merge to `dev` (bundle id `app.compass.mobile`; first automated build 0.5.3+27). Home-screen label is **Compass Inventory** (ASC rejects bare `Compass`); in-app title stays Compass. Android release signing and Play upload are built but switched off until the keystore and Play secrets are added (Phase 1 under Later).

## Later — Platform

Schema contract for every vertical: [taxonomy.md](./taxonomy.md). Do not add domain columns to core Asset.

Shipped:

- [x] Store product cutover — `compass_pro_lifetime`, `compass_sync_monthly` / yearly (replace transitional `compass_monthly`)
- [x] CSV export (free; data ownership)
- [x] **Domain packs (MTG first)** — see [domain-packs-roadmap.md](./domain-packs-roadmap.md) (pack JSON, domain picker, pack-driven import/export/display)
- [x] **Domain packs — jewelry (DP-5)** — second bundled pack, taxonomy-aligned types, spreadsheet CSV
- [x] **Domain packs — pack attribute editing (DP-5.1)** — jewelry Edit/Save; catalog UI scoped to owning pack
- [x] **Domain packs — remote install (DP-5.2)** — Compass URL install from Settings; offline cache
- [x] Security hardening — Dependabot alerts fixed and web security headers (#16, #17); rate limits on waitlist and sign-in, sync push cap, dev sign-in kept off in production (#19, #20)

Remaining work is sequenced in phases. Finish a phase's exit criteria before starting the next, except where noted.

### Phase 1 — Foundation

Unblocks everything else; mostly no product risk.

- [x] Flutter CI job — `flutter analyze` + `flutter test` on mobile PRs into `dev` and `public` (#22)
- [ ] Automate release builds for tester distribution
  - [x] Versioning and tagging: build number from the CI run (floored at the latest store build + 1, never committed); `mobile-v<version>+<build>` tag and GitHub pre-release per build (#8–#13)
  - [x] iOS → TestFlight: `mobile-release.yml` on `macos-26` / Xcode 26 + fastlane `ios beta` with an App Store Connect API key; runs on every `dev` push touching `apps/mobile/**` (#8–#13, #18; first build 0.5.3+27)
  - [x] Gate release jobs on `flutter analyze` + `flutter test` and the protected `mobile-release` environment
  - [ ] Android: release signing (`signingConfigs.release`) and fastlane `android internal` Play upload are built but off. To turn on: add the release keystore and Play service-account secrets, upload the first AAB to Play by hand, then enable the Android job
  - [ ] Replace the force-push in `sync_public.sh`
- [ ] Replace the placeholder About page
- [ ] Store-review readiness — IAP metadata and screenshot, privacy policy URL, Paid Apps agreement (see [entitlements.md](../apps/mobile/docs/entitlements.md))
  - [x] Listing text in `apps/mobile/fastlane/metadata`, screenshots from the simulator (`app-store-listing.yml`), upload with `fastlane ios listing` (never submits)
  - [x] App privacy policy (`/privacy`) and support page (`/support`) on getcompass.space
  - [x] In-app account deletion for Sync (App Review guideline 5.1.1(v)): Settings → Sync → Delete Sync account calls `DELETE /api/sync/account`, which removes the account and all synced rows; device inventory stays
  - [x] Keep dev sign-in out of App Store builds: automatic TestFlight builds never get `COMPASS_SYNC_DEV_SECRET`; only a manual **Mobile release** run with `dev_sync` ticked does, tagged `-devsync` and marked "do not submit"
  - [x] Terms of use and privacy links in the purchase sheet (guideline 3.1.2), plus the auto-renew disclosure on the Sync sheet; new `/terms` page on getcompass.space
  - [ ] Revoke the Sign in with Apple token on account deletion (Apple's REST revoke; needs a Sign in with Apple key on the server)
  - [ ] Manual in App Store Connect: Paid Apps agreement, tax and banking, App Privacy answers, age rating, review contact, Submit for Review

In progress:

- [ ] Domain packs 1.1.0 — flesh out and tighten the existing bundled packs
- [ ] Fix the CSV import dropdown bug

### Monetization channels

Pro and Sync stay sold through the App Store by default; web checkout is an additional channel, not a replacement. All channels resolve to the same Free / Pro / Sync entitlements (see [monetization.md](./monetization.md)).

- [x] Apple in-app purchase via RevenueCat (default for Pro lifetime and Sync monthly/yearly)
- [ ] Polar web checkout on getcompass.space (same setup as the language apps) — a purchase grants Pro or Sync to the signed-in account; the app unlocks it through sync/entitlements on next sign-in or pull
- [ ] US storefront external purchase link — in-app link to the web checkout, allowed for US App Store users since the 2025 ruling; IAP stays the default elsewhere
- [ ] Entitlement reconciliation — one account can hold IAP and Polar purchases; restore and support flows cover both

### Web app

A web version of Compass on getcompass.space, built in the existing Next.js site (`apps/web`). It reads and writes the same synced data as the app, so it is a Sync subscriber perk rather than a separate product. It ships in steps so demand is tested before committing to full parity.

What exists today: `SyncUser` / `SyncSession` with hashed 30-day bearer tokens (`lib/sync-auth.ts`), Sign in with Apple token verification against a single `APPLE_CLIENT_ID` audience (`lib/apple-auth.ts`), and the `/api/sync/{pull,push,status,account}` routes over locations, containers, assets and asset types. There is no email on `SyncUser`, no server-side entitlement record, and no synced photos.

Step 0 — Web sign-in and entitlements

- [ ] Sign in with Apple on the web — register an Apple Services ID with a return URL on getcompass.space; accept both the iOS bundle id and the Services ID as token audiences
- [ ] Web session — HTTP-only, secure cookie backed by the existing `SyncSession` table (no bearer token in browser storage); sign out and session expiry
- [ ] Server-side entitlements — store Free / Pro / Sync per `SyncUser`, fed by RevenueCat webhooks and Polar (ties into [Monetization channels](#monetization-channels)); web access requires Sync
- [ ] Optional: email magic link or Google sign-in for non-Apple users, linked to the same `SyncUser` (needs an email or identity table)

Step 1 — Read-only collection browser

- [ ] Browse locations, containers and items as a tree, with item counts
- [ ] Search across items (name, type, notes) with results showing the full item path (location › box › item)
- [ ] Item detail page with attributes, quantity and Scryfall images for MTG cards (images stay free for all, per Scryfall terms)
- [ ] Gated by the server-side Sync entitlement; non-subscribers see an upsell to the Polar web checkout

Exit: a Sync subscriber can sign in on the web and find any item and where it lives.

Step 2 — Editing

- [ ] Create, rename and delete locations, containers and items through the existing push path (same tombstones and last-write-wins rules as the app)
- [ ] Move items and boxes between locations
- [ ] CSV import and export on the web
- [ ] Bulk operations on the web, gated like Pro `bulkOperations`

Exit: routine collection management can be done from a desktop browser.

Stays app-only: NFC tag scanning and writing, full offline use, and camera features (card scanning, photo capture).

### Voice mode — next

- [x] Moves by voice ("move the ring to the garage"), confirmed like new containers; deletes stay out of voice (0.9.2)
- [x] Smart understanding (0.9.2): when the rules can't read a sentence, Apple Intelligence on the phone (iOS 26) or, with "Keep voice on this phone" off, the `compass-assist` Worker on Workers AI (Qwen3 30B) turns it into the same command the rules make; every change is confirmed. Quick add has "Smart fill" for rambling text, with pack details and a note. Free 25 calls a day, Pro 250, plus per-minute, per-IP and global daily caps (workers/assist/src/limits.ts). Counts-only stats: Settings › Smart understanding stats, opt-in "Share voice stats", and the Worker's `/v1/stats`
- [x] Fixes from Tony's 0.9.2 test (0.9.3): a bare "update" asks "Of what?" and offers the obvious item ("The gold earrings?", yes is enough) instead of being dropped; "of the gold earrings" and a misheard start ("call earring gold earrings") still find the item, with the smart fallback as a last try; plural names take no "a" ("I see gold earrings")
- [x] Cloud voices (0.9.4): Settings › Voice › Voice offers six Deepgram Aura-2 voices through the `compass-assist` Worker (`/v1/speak`), with previews. Off by default and only with "Keep voice on this phone" off; the phone's voice speaks when offline, slow, or over the allowance (free 2,500 characters a day, about 50 replies; Pro 25,000). Short replies are cached at the edge and on the phone, so repeats are instant and free. `/v1/stats` reports speech calls, cache hit rate, latency and cost
- [x] Fixes from Tony's 0.9.4 test (0.9.5): only one voice ever speaks (voice settings load before voice mode opens, so a second session no longer starts mid-greeting in the phone voice), and replies play as media (AirPods over A2DP at media volume, not the call profile at call volume)
- [ ] Smart understanding: report real TestFlight numbers (fallback rate, on-device vs cloud split, latency, tokens per call, cost per 1,000 calls and per active user, limit hits; cloud voice characters, cache hits and latency) and tune quotas
- [ ] Smart understanding for messy answers to open questions ("the scuffed one" after "Which one?"); today it only runs when no question is open
- [ ] Harden smart understanding sessions with App Attest / Play Integrity (today a session is an install id, so the per-IP and global caps are what bound abuse)
- [ ] One-line details without the walk ("the necklace is 14k gold")
- [ ] Spoken dates and money for detail fields (appraisal date, purchase price)
- [ ] "Undo that" for the last voice add
- [ ] Catalog-backed descriptions for cards (type line, rules text, price from the local Scryfall store)
- [ ] Optional downloadable open models, still on the phone and off by default: Whisper-class listening and Kokoro-class voices (for example via sherpa-onnx), fetched in Settings instead of bundled, so the app download stays small
- [ ] A custom language model built from the pack vocabulary (SFCustomLanguageModelData), for pack words that hints alone still miss
- [ ] Optional wake word ("Hey Compass") instead of always listening while the screen is open
- [ ] Follow along in the app: move the page underneath as you say "go to …"
- [ ] Languages beyond English
- [ ] Android listening that is guaranteed on-device (the current plugin can fall back to Google's servers, so Android listens only with "Keep voice on this phone" off)

### Phase 2 — Make Pro worth the price

Pro (lifetime) currently unlocks only themes, custom accent and bulk refetch. These `CompassFeature` ids are defined in `compass_feature.dart` but have no UI behind them yet. Each item ships behind `canUse(...)`.

- [ ] Advanced search (`advancedSearch`) — multi-field and filtered search across the location graph
- [ ] Artist and element filters — filter the collection by artist and by element/color
- [ ] Saved searches (`savedSearches`)
- [ ] Bulk operations (`bulkOperations`) — multi-select move, retag and delete
- [ ] Custom schemas (`customSchemas`) — user-defined attributes within the taxonomy contract

Exit: every feature Pro is marketed with is implemented and gated.

### Phase 3 — Make Sync real

- [ ] Multi-device behavior (`multiDevice`) — second-device onboarding and conflict handling on the v0 protocol
- [ ] Cloud backup and restore (`cloudBackup`) — user-visible restore flow
- [ ] Monetization analytics events (paywall / purchase / restore; no inventory contents)
- [ ] Advanced cloud history (`advancedCloudHistory`) — only with Sync Plus

Exit: a Sync subscriber can set up a second device and restore from nothing.

### Phase 4 — Reach

- [ ] Pricing provider (TCGplayer / Cardmarket) behind `PricingProvider` (currently a no-op stub)
- [ ] GPS / location capture — tag items with captured location
- [ ] Web app — see [Web app](#web-app) below
- [ ] Sharing / household spaces (`sharedCollections`) and Sync Plus tier — only when needed
- [ ] Cross-module search

### Phase 5 — Platform

- [ ] Taxonomy model, versioning, external taxonomy import, reference entities (after MTG pack gate)
- [x] Domain packs: Clothing, Electronics and Tools (0.9.0, manifests 1.0.0). Each has a type tree (clothing 48 types, from tops and jeans to sneakers and bags; electronics 33, from phones and laptops to lenses and dev boards; tools 55, from drills and miter saws to multimeters and battery packs), domain fields (clothing: brand, size, fit for, color, fabric, pattern, fit, season, style/SKU, care, last worn; electronics: brand, model, model number, serial, IMEI, storage, RAM, OS, connectivity, power, year, status, includes, warranty; tools: brand, model, serial, power, battery platform, voltage, Ah, size/spec, status, lent to, warranty, last serviced; all three: condition, price, date and store), spreadsheet CSV import aliases, and `voice` wording for every question in all three speaking styles. Categories and option lists are adapted from the Shopify Standard Product Taxonomy (MIT; see `packages/domains/packs/SOURCES.md`). New manifest key `suggestionsKey`: a free-text field with type-ahead options (brands, sizes, battery platforms, storage); the edit form suggests as you type and voice snaps "dewalt" to DeWalt, but any text is kept
- [x] Site parity for the new packs: getcompass.space lists all five packs under Domains (each with its install URL, type tree, fields with their dropdown choices or type-ahead suggestions, and CSV columns), the home page marks Cards, Tools, Jewelry, Clothing and Electronics as available and links each to its pack page, and the pack pages are in the sitemap
- [ ] Brand lists from Wikidata (CC0) with a scripted refresh, once query.wikidata.org is reachable from the build environment
- [ ] Domain packs expansion (collectibles, …)
- [ ] Public API for power users
- [ ] Hardware partnerships (NFC labels, storage kits)

## Branching strategy

| Branch   | Purpose                                      |
|----------|----------------------------------------------|
| `dev`    | Active development integration (CI)          |
| `public` | Default / production-facing release          |

Feature work lands via PRs into `dev`, then promotes to `public` for release.

Production site: [getcompass.space](https://getcompass.space)
