#!/usr/bin/env bash
# Build the standalone Aloha app (unsigned) and package it as
# Aloha-<version>.ipa for LiveContainer / sideload signing.
# Same codebase as the plugin; the app target needs no Gnoix host.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: 'xcodebuild' not found. This script needs macOS + Xcode." >&2
  exit 1
fi

VERSION="$(python3 -c "import json; print(json.load(open('manifest.json'))['version'])")"
BUILD_DIR="$(pwd)/build"
mkdir -p "$BUILD_DIR"

echo "==> Building Aloha.app (iOS, generic, unsigned)..."
xcodebuild \
  -project Aloha.xcodeproj \
  -scheme Aloha \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "$BUILD_DIR/AppDerivedData" \
  CODE_SIGNING_ALLOWED=NO \
  build

APP="$BUILD_DIR/AppDerivedData/Build/Products/Release-iphoneos/Aloha.app"
if [[ ! -d "$APP" ]]; then
  echo "error: Aloha.app not found at $APP" >&2
  exit 1
fi

# The widget extension rides in the app (Embed App Extensions);
# fail loudly rather than ship an IPA without widgets.
if [[ ! -d "$APP/PlugIns/AlohaWidgets.appex" ]]; then
  echo "error: AlohaWidgets.appex not embedded in Aloha.app" >&2
  exit 1
fi

OUT="$BUILD_DIR/Aloha-${VERSION}.ipa"
rm -rf "$BUILD_DIR/Payload" "$OUT"
mkdir "$BUILD_DIR/Payload"
cp -R "$APP" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -qry "Aloha-${VERSION}.ipa" Payload)
rm -rf "$BUILD_DIR/Payload"
echo "wrote $OUT"
