#!/bin/zsh
# Generates the Xcode project and builds the app for the simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
xcodegen generate --quiet
xcodebuild build -project Candle.xcodeproj -scheme Candle -destination "$DEST" -derivedDataPath "$DERIVED/app" -quiet "$@"
