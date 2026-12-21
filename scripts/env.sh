# Shared settings for local scripts.
SIM_ID="${SIM_ID:-725379FC-3BFA-49E5-BCCE-0A2D59C35530}"   # iPhone 16 Pro, iOS 18.2
DEST="${DEST:-platform=iOS Simulator,id=$SIM_ID}"   # CI overrides with a simulator name
DERIVED="${DERIVED:-$HOME/Library/Developer/Xcode/DerivedData/Candle-cli}"
