#!/bin/bash
# Builds Recast for Windows (x64) and packages build/Recast-Windows.zip
#
# Runs on Windows (Git Bash), macOS or Linux — the .NET SDK can build Windows apps from any OS.
# Requirements: .NET 8 SDK (https://dotnet.microsoft.com/download), curl, unzip, zip.
# Usage:        ./scripts/build-windows.sh          (optional: VERSION=1.2.3 to stamp the version)
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT="$(pwd)"
BUILD="$ROOT/build"
PKG="$BUILD/windows/Recast"
FF_URL="https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl.zip"

command -v dotnet >/dev/null || { echo "✗ .NET 8 SDK not found: https://dotnet.microsoft.com/download" >&2; exit 1; }

# 1. FFmpeg for Windows (static, GPL build with libsnappy for HAP)
mkdir -p vendor
if [ ! -f vendor/ffmpeg-win64.exe ] || [ "${FORCE:-0}" = "1" ]; then
  echo "↓ Downloading FFmpeg for Windows…"
  TMP=$(mktemp -d)
  curl -fL --progress-bar -o "$TMP/ff.zip" "$FF_URL"
  unzip -q -o -j "$TMP/ff.zip" '*/bin/ffmpeg.exe' '*/LICENSE.txt' -d "$TMP"
  mv "$TMP/ffmpeg.exe" vendor/ffmpeg-win64.exe
  mv "$TMP/LICENSE.txt" vendor/FFmpeg-LICENSE.txt
  rm -rf "$TMP"
fi
grep -a -q "Vidvox Hap" vendor/ffmpeg-win64.exe || { echo "✗ FFmpeg build has no HAP encoder" >&2; exit 1; }
echo "✓ FFmpeg for Windows (HAP encoder included)"

# 2. Compile a single self-contained Recast.exe
echo "⚙︎ Compiling Recast.exe…"
rm -rf "$BUILD/windows"
VERSION_ARGS=()
if [ -n "${VERSION:-}" ]; then VERSION_ARGS=("-p:Version=$VERSION"); fi
dotnet publish "$ROOT/windows/Recast.csproj" -c Release -o "$BUILD/windows/publish" --nologo -v quiet "${VERSION_ARGS[@]}"

# 3. Package
mkdir -p "$PKG/ffmpeg"
cp "$BUILD/windows/publish/Recast.exe" "$PKG/"
cp vendor/ffmpeg-win64.exe "$PKG/ffmpeg/ffmpeg.exe"
cp vendor/FFmpeg-LICENSE.txt "$PKG/ffmpeg/"
cp "$ROOT/LICENSE" "$PKG/LICENSE.txt"
cp "$ROOT/windows/README.txt" "$PKG/README.txt"
rm -f "$BUILD/Recast-Windows.zip"
(cd "$BUILD/windows" && zip -q -r -9 "$BUILD/Recast-Windows.zip" Recast)

echo ""
echo "✓ Built $BUILD/Recast-Windows.zip   (upload this to a GitHub release)"
