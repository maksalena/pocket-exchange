#!/bin/zsh
# Generates 6.9" App Store screenshots (1320×2868) on demo data into AppStore/screenshots/6.9-inch.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
NAME="PocketExchange Screenshots"
SHOT_SIM=$(xcrun simctl list devices available | grep "$NAME" | grep -oE '[0-9A-F-]{36}' | head -1 || true)
if [[ -z "$SHOT_SIM" ]]; then
  SHOT_SIM=$(xcrun simctl create "$NAME" "iPhone 17 Pro Max")
fi
xcrun simctl boot "$SHOT_SIM" 2>/dev/null || true
xcrun simctl ui "$SHOT_SIM" appearance light
xcrun simctl status_bar "$SHOT_SIM" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
  --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100

RESULT="$DERIVED/appstore-screenshots.xcresult"
rm -rf "$RESULT"
xcodegen generate --quiet
TEST_RUNNER_APPSTORE_SCREENSHOTS=1 xcodebuild test -project Candle.xcodeproj -scheme Candle \
  -destination "platform=iOS Simulator,id=$SHOT_SIM" -derivedDataPath "$DERIVED/app" \
  -only-testing:CandleUITests/AppStoreScreenshots -resultBundlePath "$RESULT" -quiet

OUT="AppStore/screenshots/6.9-inch"
TMP=$(mktemp -d)
rm -rf "$OUT" && mkdir -p "$OUT"
xcrun xcresulttool export attachments --path "$RESULT" --output-path "$TMP" >/dev/null
python3 - "$TMP" "$OUT" <<'PY'
import json, shutil, sys, os
tmp, out = sys.argv[1], sys.argv[2]
for test in json.load(open(os.path.join(tmp, "manifest.json"))):
    for a in test["attachments"]:
        name = a.get("suggestedHumanReadableName", "")
        if name[:2].isdigit():
            shutil.copy(os.path.join(tmp, a["exportedFileName"]), os.path.join(out, name.split("_")[0] + ".png"))
PY
xcrun simctl status_bar "$SHOT_SIM" clear
ls -1 "$OUT"
