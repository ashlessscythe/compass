# App Store listing

Text that `fastlane ios listing` uploads to App Store Connect with `deliver`.
Edit the files here, open a PR, then run **Actions → App Store listing → Run workflow**
to push them (it never submits for review).

| File | Limit | Shown as |
|------|-------|----------|
| `en-US/name.txt` | 30 | App name |
| `en-US/subtitle.txt` | 30 | Subtitle under the name |
| `en-US/promotional_text.txt` | 170 | Above the description; can change without a new version |
| `en-US/description.txt` | 4000 | Description |
| `en-US/keywords.txt` | 100 | Search keywords, comma separated, no spaces. Words already in the name are indexed anyway |
| `en-US/support_url.txt`, `marketing_url.txt`, `privacy_url.txt` | | Links (pages live in `apps/web`) |
| `review_information/notes.txt` | 4000 | Notes for App Review |
| `primary_category.txt`, `secondary_category.txt`, `copyright.txt` | | Store categories and copyright line |

There is no `release_notes.txt` yet: App Store Connect does not take "What's New" text for an
app's first version. Add `en-US/release_notes.txt` for the second release.

Screenshots are not committed. `tool/capture_store_screenshots.sh` writes them to
`fastlane/screenshots/en-US/` from `integration_test/store_screenshots_test.dart`, which seeds a
sample inventory and walks six screens. CI captures them on every PR that touches the flow and
attaches them to the run as the `app-store-screenshots` artifact.

Set by hand in App Store Connect (not uploaded from here): App Privacy answers, age rating,
pricing and availability, review contact details, and the in-app purchase review screenshots.
