#!/bin/zsh
# Runs the XCUITest suite against the app in deterministic demo mode.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
xcodegen generate --quiet
xcodebuild test -project Candle.xcodeproj -scheme Candle -destination "$DEST" -derivedDataPath "$DERIVED/app" "$@"
