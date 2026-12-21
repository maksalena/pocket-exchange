#!/bin/zsh
# Runs all CandleKit unit + snapshot tests on the simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/env.sh
cd Packages/CandleKit
xcodebuild test -scheme CandleKit -destination "$DEST" -derivedDataPath "$DERIVED/pkg" "$@"
