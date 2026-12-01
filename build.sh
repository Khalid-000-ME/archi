#!/bin/bash
# Builds archi.app. Needs only the Command Line Tools (no Xcode).
set -euo pipefail
cd "$(dirname "$0")"

APP="build/archi.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/archi.icns "$APP/Contents/Resources/archi.icns"

echo "Compiling…"
xcrun swiftc \
  -swift-version 5 \
  -O -whole-module-optimization \
  -sdk "$SDK" \
  -target arm64-apple-macos14.0 \
  -module-name Archi \
  -o "$APP/Contents/MacOS/archi" \
  Sources/*.swift

echo "Signing (ad-hoc, sandbox + hardened runtime)…"
codesign --force --sign - \
  --options runtime \
  --entitlements Resources/Archi.entitlements \
  --timestamp=none \
  "$APP"

codesign --verify --strict --verbose=2 "$APP"
# Refresh the downloadable copy in dist/, so the README's link always points
# at the current build.
mkdir -p dist
rm -f dist/archi-macos.zip
ditto -c -k --sequesterRsrc --keepParent "$APP" dist/archi-macos.zip

echo
echo "Built $(cd build && pwd)/archi.app"
du -sh "$APP"
