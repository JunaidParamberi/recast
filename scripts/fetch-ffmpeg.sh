#!/bin/bash
# Downloads the static FFmpeg builds (with HAP support) that Recast bundles.
# Builds come from https://ffmpeg.martin-riedl.de (static, Apple Silicon + Intel, built with libsnappy for HAP).
# Files are saved to ./vendor and are not committed to git.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p vendor

fetch() {
  local arch="$1" out="$2"
  if [ -x "vendor/$out" ] && [ "${FORCE:-0}" != "1" ]; then
    echo "✓ vendor/$out already present (set FORCE=1 to re-download)"
    return
  fi
  echo "↓ Downloading FFmpeg for $arch…"
  local tmp
  tmp=$(mktemp -d)
  curl -fL --progress-bar -o "$tmp/ffmpeg.zip" \
    "https://ffmpeg.martin-riedl.de/redirect/latest/macos/$arch/release/ffmpeg.zip"
  unzip -q -o "$tmp/ffmpeg.zip" -d "$tmp"
  mv "$tmp/ffmpeg" "vendor/$out"
  chmod 755 "vendor/$out"
  rm -rf "$tmp"
  if ! strings "vendor/$out" | grep -q "Vidvox Hap"; then
    echo "✗ vendor/$out does not include the HAP encoder" >&2
    exit 1
  fi
  echo "✓ vendor/$out (HAP encoder included)"
}

fetch arm64 ffmpeg-arm64
fetch amd64 ffmpeg-x86_64
