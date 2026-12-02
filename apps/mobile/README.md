# Compass Mobile

Offline-first asset management for iOS, Android, and desktop.

**Compass** — *Know where everything is.*

## Domain packs

Launch flow: **Splash → Domain picker → domain home** (MTG bundled first). Each domain adds types, CSV import/export mappings, and catalog providers on the shared location graph. Pack manifests live in [`packages/domains`](../../packages/domains/) and are documented at `/docs/domains` on the website. Sequence: [docs/domain-packs-roadmap.md](../../docs/domain-packs-roadmap.md).

## Prerequisites

Use the **stable** channel. This project targets Dart 3.12+ / Flutter 3.44+.

Full new-Mac walkthrough (Xcode, DeviceHub, iOS simulator, what not to commit): [docs/mobile-setup.md](../../docs/mobile-setup.md).

UI/UX sequence and tollgates: [docs/mobile-ux.md](../../docs/mobile-ux.md).

```bash
brew install --cask flutter
flutter doctor
```

## Setup

```bash
cd apps/mobile
flutter pub get
```

Generate Freezed / Drift / JSON code after changing annotated models:

```bash
dart run build_runner build --delete-conflicting-outputs
```

## Run

```bash
flutter run
```

Pick a device when prompted, or target one explicitly:

```bash
flutter run -d chrome           # web (needs Chrome)
flutter run -d macos            # macOS
flutter run -d linux            # Linux
flutter run -d "iPhone 17 Pro"  # booted iOS simulator (see docs/mobile-setup.md)
```

## Supported platforms

| Platform | Status |
|----------|--------|
| iOS      | Supported |
| Android  | Supported |
| macOS    | Supported |
| Linux    | Supported |
| Windows  | Supported |
| Web      | Supported (dev / preview; requires `web/sqlite3.wasm` + `web/drift_worker.js`) |

## Architecture overview

Clean Architecture, feature-first:

```
lib/
├── core/                 # Shared kernel
│   ├── constants/
│   ├── domain/           # Entities + repository contracts
│   ├── errors/
│   └── utils/
├── features/             # Vertical slices
│   ├── assets/
│   ├── containers/
│   ├── locations/
│   ├── home/
│   ├── splash/
│   ├── settings/
│   └── about/
│       ├── presentation/
│       ├── application/
│       ├── domain/
│       └── infrastructure/
├── database/             # Drift SQLite + migrations
├── routing/              # GoRouter
├── theme/                # Material 3 tokens (dark-first)
├── services/             # Cross-cutting services
├── shared/               # Providers, shared infrastructure
└── widgets/              # Reusable UI primitives
```

### Layers

| Layer | Responsibility |
|-------|----------------|
| **presentation** | Widgets, pages — no business logic |
| **application** | Use cases / services, Riverpod notifiers |
| **domain** | Entities, value objects, repository interfaces |
| **infrastructure** | Drift DAOs, repository implementations |

### Core domain

The platform is built around generic concepts — never module-specific fields:

`Asset` · `Container` · `Location` · `AssetType` · `Movement` · `Relationship` · `History` · `Tag` · `Metadata` · `Photo` · `AttributeDefinition` · `AttributeValue` · `ControlledValue` · `ExternalIdentifier`

Module-specific data (MTG, jewelry, tools, …) belongs in attribute values (or `Metadata` until those tables persist), not columns on Asset. See [docs/taxonomy.md](../../docs/taxonomy.md).

### Stack

- **Flutter** + Material 3
- **Riverpod** / **hooks_riverpod** + **flutter_hooks**
- **GoRouter**
- **Drift** (SQLite)
- **Freezed** + **json_serializable** + **build_runner**
- **uuid**
- **very_good_analysis**

### Quality

```bash
flutter analyze
flutter test
# Graph UI on a booted simulator (full launch: splash → domain picker → MTG home):
flutter test integration_test/location_graph_test.dart -d "iPhone 17 Pro"

# Recapture docs stills (iPhone 17 Pro simulator):
./tool/capture_ux_stills.sh
```

Widget/UI tests use `test/helpers/compass_test_harness.dart` so they follow the
same launch path as the app (`splash` → domain picker → domain home). Prefer
that harness over asserting `AppConstants.appName` on the inventory screen —
domain home shows the pack display name (e.g. Magic: The Gathering). NFC
hardware still needs a physical iPhone; pairing/UID unit tests run on any host.

## Release automation

Releases run from GitHub Actions (`.github/workflows/mobile-release.yml`). Every push to `dev` that changes app code (anything under `apps/mobile/` except Markdown and `docs/`) starts an **iOS → TestFlight** release automatically. For Android or other options use **Actions → Mobile release → Run workflow**; GitHub only shows that button for workflows on the repository's default branch. It analyzes and tests the app, then uses [fastlane](fastlane/Fastfile) to:

- **iOS:** sign with the Apple Distribution certificate, fetch the App Store profile through the App Store Connect API, build the IPA on a macOS runner and upload it to **TestFlight**.
- **Android:** release-sign an AAB with the upload keystore, attach it to the run as an artifact, and (when `play_upload` is ticked) upload it to the Play **internal** track.
- **Tag** the commit as `mobile-vX.Y.Z+N` with a GitHub pre-release once every requested platform succeeded.

**Build numbers** are bumped automatically and never committed: `N = pubspec build + workflow run number` (or the `build_number` input). Each lane then takes `max(N, latest store build + 1)`, so a manual upload with a higher number can never cause a collision. Bump the marketing version (`0.5.3` part of `version:` in `pubspec.yaml`) by hand when you want a new version name.

### Secrets and variables

Add these under **Settings → Secrets and variables → Actions** (repository secrets, or secrets on the `mobile-release` environment). The jobs run in the `mobile-release` environment, so you can add required reviewers there to gate uploads.

| Name | Kind | Needed for | How to get it |
|------|------|------------|---------------|
| `ASC_KEY_ID` | secret | iOS | App Store Connect → Users and Access → Integrations → App Store Connect API → new key (role **App Manager** or **Admin**). The Key ID. |
| `ASC_ISSUER_ID` | secret | iOS | Issuer ID shown on the same page. |
| `ASC_KEY_P8_BASE64` | secret | iOS | `base64 -i AuthKey_XXXX.p8 \| pbcopy`, or paste the .p8 text itself; both work (the .p8 downloads once only). |
| `IOS_DIST_CERT_P12_BASE64` | secret | iOS | Keychain Access → export your **Apple Distribution** certificate + private key as .p12, then `base64 -i dist.p12 \| pbcopy`. |
| `IOS_DIST_CERT_PASSWORD` | secret | iOS | Password you set when exporting the .p12. |
| `ANDROID_KEYSTORE_BASE64` | secret | Android | `base64 -i upload-keystore.jks \| pbcopy` (create it below). |
| `ANDROID_KEYSTORE_PASSWORD` | secret | Android | Keystore password. |
| `ANDROID_KEY_ALIAS` | secret | Android | Key alias, e.g. `upload`. |
| `ANDROID_KEY_PASSWORD` | secret | Android | Key password (often the same as the keystore password). |
| `PLAY_SERVICE_ACCOUNT_JSON` | secret | Android upload | Google Cloud service account JSON key (raw JSON, not base64) invited in Play Console → Users and permissions with release rights for Compass. Optional unless `play_upload` is ticked; when present it is also used to avoid version-code collisions. |
| `REVENUECAT_APPLE_API_KEY` | secret | optional | Public RevenueCat Apple SDK key (`appl_…`). |
| `REVENUECAT_GOOGLE_API_KEY` | secret | optional | Public RevenueCat Google SDK key (`goog_…`). |
| `COMPASS_SYNC_DEV_SECRET` | secret | optional | Temporary dev sync secret ([environment.md](../../docs/environment.md#testflight--apk-dev-sync-temporary)). Only baked into manual runs with **dev_sync** ticked; automatic builds never get it. Never submit a dev-sync build for review. |
| `COMPASS_API_BASE_URL` | variable | optional | e.g. `https://getcompass.space`. |
| `COMPASS_SYNC_DEV_DEVICE_ID` | variable | optional | Pairs with `COMPASS_SYNC_DEV_SECRET`. |

### One-time setup

**Android upload key** (keep a backup; losing it means a Play key reset):

```bash
keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias upload
```

Enrol the app in Play App Signing, and **upload the first AAB by hand** in Play Console (download it from the workflow run's artifact). The Play API only accepts uploads for an app that already exists with one bundle. Keep `play_release_status` on `draft` until the app has passed Play review once.

To release-sign locally, create `android/key.properties` (gitignored) with `storeFile`, `storePassword`, `keyAlias` and `keyPassword`; `storeFile` is relative to `android/app`. Without it, release builds fall back to the debug key.

**iOS:** the App Store Connect app record for `app.compass.mobile` must exist (it does if you have uploaded via Transporter). The checked-in project keeps automatic signing for local work; the lane switches Runner/Release to manual signing only inside the CI checkout.

### Running lanes locally

```bash
cd apps/mobile
bundle install
bundle exec fastlane ios beta          # needs the ASC_* and IOS_DIST_* env vars
bundle exec fastlane android internal  # needs android/key.properties; PLAY_UPLOAD=true to upload
```

The manual path ([tool/build_ipa.sh](tool/build_ipa.sh) + Transporter) still works as a fallback.

## Notes

- Location graph persists in SQLite (Drift). Search by name shows the physical path.
- Settings → Import CSV accepts Deckbox, Moxfield, Compass, and generic collection CSVs into a chosen container.
- Settings → Export CSV writes a plain Compass-dialect CSV (Path column) for all assets; share via the system sheet.
- Settings → Themes: free Dark / Light / Gray; paid ambience, custom accent, and container Refetch all (see [docs/entitlements.md](docs/entitlements.md)).
- NFC: on a physical iPhone, open a container → Pair NFC (stores chip UID). Home → Scan NFC opens that container. Simulator cannot exercise NFC.
- MTG catalog (Settings): optional Scryfall enrichment. Download local card index (bulk), Match after CSV import, container thumbs + full art on asset detail. Pricing providers are stubbed separately.
- Do not put business logic in widgets.

## UI captures

iPhone 17 Pro stills of the location graph (empty Home → path search → asset
where). Full set: [`docs/images/mobile/`](../../docs/images/mobile/).

### Empty Home

![Empty Home](../../docs/images/mobile/01-empty-home.png)

### Home with a graph

![Home with graph](../../docs/images/mobile/02-home-graph.png)

### Search hit with path

![Search with path](../../docs/images/mobile/03-search-path.png)

### Place

![Place](../../docs/images/mobile/04-place.png)

### Container

![Container](../../docs/images/mobile/05-container.png)

### Asset (where)

![Asset where](../../docs/images/mobile/06-asset-where.png)
