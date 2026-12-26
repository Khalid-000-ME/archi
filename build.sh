#!/bin/bash
# Builds archi.app, universal (Apple silicon + Intel), and packages it.
# Needs only the Command Line Tools (no Xcode).
set -euo pipefail
cd "$(dirname "$0")"

APP="build/archi.app"
SDK="$(xcrun --sdk macosx --show-sdk-path)"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/slices
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/archi.icns "$APP/Contents/Resources/archi.icns"

# One slice per architecture, then lipo them together, so the app runs on both
# Apple silicon and Intel Macs.
for arch in arm64 x86_64; do
  echo "Compiling ${arch}…"
  xcrun swiftc \
    -swift-version 5 \
    -O -whole-module-optimization \
    -sdk "$SDK" \
    -target "$arch-apple-macos14.0" \
    -module-name Archi \
    -o "build/slices/archi-$arch" \
    Sources/*.swift
done

lipo -create build/slices/archi-arm64 build/slices/archi-x86_64 \
  -output "$APP/Contents/MacOS/archi"
rm -rf build/slices
echo "Architectures: $(lipo -archs "$APP/Contents/MacOS/archi")"

echo "Signing (ad-hoc, sandbox + hardened runtime)…"
codesign --force --sign - \
  --options runtime \
  --entitlements Resources/Archi.entitlements \
  --timestamp=none \
  "$APP"

codesign --verify --strict --verbose=2 "$APP"

# The downloadable copies in dist/, so the README's links always point at the
# current build.
mkdir -p dist
rm -f dist/archi-macos.zip dist/archi.dmg
ditto -c -k --sequesterRsrc --keepParent "$APP" dist/archi-macos.zip

echo "Building the disk image…"
STAGE="$(mktemp -d)"
ditto "$APP" "$STAGE/archi.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname archi -srcfolder "$STAGE" \
  -format UDZO -ov dist/archi.dmg
rm -rf "$STAGE"

echo
echo "Built $(cd build && pwd)/archi.app"
du -h "$APP/Contents/MacOS/archi" dist/archi.dmg dist/archi-macos.zip
