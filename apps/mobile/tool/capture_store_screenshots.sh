#!/usr/bin/env bash
# Capture App Store screenshots from an iOS simulator into fastlane/screenshots/en-US/.
#
#   tool/capture_store_screenshots.sh                 # iPhone 6.9" (iPhone 17 Pro Max)
#   tool/capture_store_screenshots.sh "iPad Pro 13-inch (M5)" ipad13
#
# Args: simulator name (default "iPhone 17 Pro Max"), file prefix (default iphone69).
# integration_test/store_screenshots_test.dart seeds sample data and prints
# <<<STILL:name>>> on each screen; this script takes a simctl screenshot per marker.
set -euo pipefail

DEVICE="${1:-iPhone 17 Pro Max}"
PREFIX="${2:-iphone69}"
MOBILE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${STORE_SHOTS_OUT:-$MOBILE/fastlane/screenshots/en-US}"
LOG="$(mktemp -t compass-store-shots.XXXXXX)"
trap 'rm -f "$LOG"' EXIT

mkdir -p "$OUT"
rm -f "$OUT/${PREFIX}-"*.png

# Exact name first, then the newest runtime's device whose name starts with it.
UDID="$(xcrun simctl list devices available \
  | grep -F "    $DEVICE (" \
  | sed -n 's/.*(\([A-F0-9-]\{36\}\)).*/\1/p' | tail -1)"
if [[ -z "$UDID" ]]; then
  # e.g. "iPad Pro 13-inch (M5)" → any "iPad Pro 13-inch (…)" this Xcode ships.
  UDID="$(xcrun simctl list devices available \
    | grep -F "    ${DEVICE%% (*} (" \
    | sed -n 's/.*(\([A-F0-9-]\{36\}\)).*/\1/p' | tail -1)"
fi
if [[ -z "$UDID" ]]; then
  echo "No available simulator named \"$DEVICE\". Available:" >&2
  xcrun simctl list devices available >&2
  exit 1
fi

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override \
  --time "9:41" \
  --batteryState charged \
  --batteryLevel 100 \
  --cellularMode active \
  --cellularBars 4 \
  --dataNetwork wifi \
  --wifiMode active \
  --wifiBars 3

echo "Capturing $DEVICE ($UDID) → $OUT/${PREFIX}-*.png"

cd "$MOBILE"
flutter test integration_test/store_screenshots_test.dart -d "$UDID" >"$LOG" 2>&1 &
FPID=$!

captured=" "
take() {
  local name="$1"
  [[ "$captured" == *" $name "* ]] && return 0
  sleep 0.8 # let the frame present after the marker
  xcrun simctl io "$UDID" screenshot "$OUT/${PREFIX}-${name}.png" >/dev/null
  captured+="$name "
  echo "Wrote ${PREFIX}-${name}.png"
}
sweep() {
  local marker
  while IFS= read -r marker; do
    marker="${marker#<<<STILL:}"
    take "${marker%>>>}"
  done < <(grep -oE '<<<STILL:[A-Za-z0-9_-]+>>>' "$LOG" 2>/dev/null || true)
}

while kill -0 "$FPID" 2>/dev/null; do
  sweep
  sleep 0.25
done
sweep

status=0
wait "$FPID" || status=$?
if [[ $status -ne 0 ]]; then
  echo "flutter test failed (exit $status). Tail of log:" >&2
  tail -n 60 "$LOG" >&2
  exit "$status"
fi

count="$(ls "$OUT/${PREFIX}-"*.png 2>/dev/null | wc -l | tr -d ' ')"
if [[ "$count" -ne 6 ]]; then
  echo "Expected 6 screenshots, got $count. Log tail:" >&2
  tail -n 60 "$LOG" >&2
  exit 1
fi
echo "Captured $count screenshots for $DEVICE."
