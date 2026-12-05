#!/bin/zsh
# Builds Focus (Release) and installs it to /Applications, then opens it.
# Usage: ./scripts/install.sh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_DIR="$ROOT/FocusApp"
BUILD="$APP_DIR/build"

cd "$APP_DIR"
if command -v xcodegen >/dev/null; then
  xcodegen generate --quiet
fi

echo "Building Focus…"
xcodebuild -project Focus.xcodeproj -scheme Focus -configuration Release \
  -derivedDataPath "$BUILD/DerivedData" build -quiet

echo "Installing to /Applications…"
osascript -e 'tell application "Focus" to quit' >/dev/null 2>&1 || true
pkill -x Focus >/dev/null 2>&1 || true
sleep 1
rm -rf /Applications/Focus.app
cp -R "$BUILD/DerivedData/Build/Products/Release/Focus.app" /Applications/

open /Applications/Focus.app
echo "Done. Focus is in your menu bar."
