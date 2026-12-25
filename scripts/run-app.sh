#!/bin/zsh
# Installs and launches the built app in the simulator. Extra args go to the app.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
xcrun simctl boot "$SIM_ID" 2>/dev/null || true
APP="$DERIVED/app/Build/Products/Debug-iphonesimulator/Candle.app"
xcrun simctl install "$SIM_ID" "$APP"
xcrun simctl terminate "$SIM_ID" com.maksimova.candle.app 2>/dev/null || true
xcrun simctl launch "$SIM_ID" com.maksimova.candle.app "$@"
