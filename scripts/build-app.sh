#!/bin/bash
# Builds dist/Nibmark.app. Set CODESIGN_IDENTITY to sign with your own
# certificate; the default is an ad-hoc signature.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
bin_dir="$(swift build -c release --show-bin-path)"

app="dist/Nibmark.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/Nibmark" "$app/Contents/MacOS/Nibmark"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign "${CODESIGN_IDENTITY:--}" "$app"
echo "Built $app"
