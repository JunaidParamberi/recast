#!/bin/bash
# Builds Recast.app (universal: Apple Silicon + Intel) and a shareable Recast.zip in ./build
#
# Requirements: macOS 13+, Xcode or the Command Line Tools (xcode-select --install).
# Usage:        ./scripts/build.sh                  (optional: VERSION=1.2.3 to stamp the version)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUILD="$ROOT/build"
APP="$BUILD/Recast.app"
MIN_MACOS="13.0"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "✗ Swift compiler not found. Install the Command Line Tools first:  xcode-select --install" >&2
  exit 1
fi

"$ROOT/scripts/fetch-ffmpeg.sh"

echo "⚙︎ Compiling…"
TMP=$(mktemp -d)
for arch in arm64 x86_64; do
  echo "   • $arch"
  xcrun swiftc -O -parse-as-library \
    -target "$arch-apple-macos$MIN_MACOS" \
    -o "$TMP/Recast-$arch" "$ROOT/Sources/main.swift" -framework AppKit
done

echo "📦 Assembling Recast.app…"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "$TMP/Recast-arm64" "$TMP/Recast-x86_64" -output "$APP/Contents/MacOS/Recast"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/"
cp "$ROOT/vendor/ffmpeg-arm64" "$ROOT/vendor/ffmpeg-x86_64" "$APP/Contents/Resources/"
cp "$ROOT/LICENSE" "$APP/Contents/Resources/LICENSE.txt"
chmod 755 "$APP/Contents/MacOS/Recast" "$APP/Contents/Resources/ffmpeg-arm64" "$APP/Contents/Resources/ffmpeg-x86_64"
rm -rf "$TMP"

# Ad-hoc signature so the bundle is consistently signed (this is not Apple notarization).
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || echo "! codesign skipped"

echo "🗜  Creating Recast.zip…"
rm -f "$BUILD/Recast.zip"
(cd "$BUILD" && ditto -c -k --keepParent Recast.app Recast.zip)

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
echo ""
echo "✓ Recast $VERSION built"
echo "  App: $APP"
echo "  Zip: $BUILD/Recast.zip   (upload this to a GitHub release)"
