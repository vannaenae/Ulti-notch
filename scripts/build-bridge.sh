#!/bin/bash
# Builds the Now Playing bridge into a folder. Usage: build-bridge.sh <output folder>
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
mkdir -p "$1"
# Built from a clean environment: Xcode's build settings would otherwise leak into clang.
env -i PATH=/usr/bin:/bin ${DEVELOPER_DIR:+DEVELOPER_DIR="$DEVELOPER_DIR"} xcrun --sdk macosx clang \
  -dynamiclib -fobjc-arc -O2 -Wall -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
  -fvisibility=hidden -framework Foundation -o "$1/libUltiMedia.dylib" "$here/Bridge/UltiMedia.m"
cp "$here/Bridge/media-bridge.pl" "$1/"
codesign --force --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$1/libUltiMedia.dylib"
