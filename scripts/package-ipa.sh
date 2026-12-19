#!/usr/bin/env bash
# Build the standalone Aloha app and package it as
# Aloha-<version>.ipa for TrollStore / sideload signing.
# Same codebase as the plugin; the app target needs no Gnoix host.
#
# The build itself is unsigned (CODE_SIGNING_ALLOWED=NO), but the
# packaged app + widget appex are ad-hoc signed below carrying
# ONLY the App Group entitlement. That signature is a capability
# template, not an identity: iOS will not run it as-is, and every
# installer re-signs on install. It exists because the declared
# capabilities are read out of the code signature:
# - AltStore/SideStore (AltSign, ldid::Entitlements()): with no
#   entitlements blob they never create/assign the App Group,
#   so the widget extension gets no shared container and shows
#   nothing (Jack 2026-12-18, 小组件无效果). With the blob they
#   provision group.com.aloha.music.<TEAMID> and record it in
#   ALTAppGroups, which AlohaWidgetShared resolves at runtime.
# - TrollStore preserves exactly the entitlements the binaries
#   were fakesigned with; unsigned meant no App Group at all.
# The iCloud entitlements in App/Aloha.entitlements are NOT
# carried: they hold an unexpanded $(TeamIdentifierPrefix) and
# a free team cannot provision iCloud — the unsigned IPA never
# presented them to installers either, so nothing regresses.
# LiveContainer guests cannot register app extensions at all
# (SpringBoard never sees the guest), so widgets only appear
# when the IPA is installed directly, not inside LiveContainer.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v xcodebuild >/dev/null 2>&1; then
  echo "error: 'xcodebuild' not found. This script needs macOS + Xcode." >&2
  exit 1
fi

VERSION="$(python3 -c "import json; print(json.load(open('manifest.json'))['version'])")"
# Build number (Jack 2026-12-19): the About page 构建号 must be the
# real CI build, not a hard-coded 1. GitHub Actions sets
# GITHUB_RUN_NUMBER (the Build #N Jack sees); it flows into
# CFBundleVersion via CURRENT_PROJECT_VERSION (App/Info.plist and
# Widgets/Extension/Info.plist both read $(CURRENT_PROJECT_VERSION)).
# Local builds have no run number and keep the default 1.
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-1}"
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
  CURRENT_PROJECT_VERSION="$BUILD_NUMBER" \
  build

APP="$BUILD_DIR/AppDerivedData/Build/Products/Release-iphoneos/Aloha.app"
if [[ ! -d "$APP" ]]; then
  echo "error: Aloha.app not found at $APP" >&2
  exit 1
fi

# The widget extension rides in the app (Embed App Extensions);
# fail loudly rather than ship an IPA without widgets.
APPEX="$APP/PlugIns/AlohaWidgets.appex"
if [[ ! -d "$APPEX" ]]; then
  echo "error: AlohaWidgets.appex not embedded in Aloha.app" >&2
  exit 1
fi

# Ad-hoc sign appex first, then the app, both carrying the App
# Group entitlement (header above). Nested frameworks/dylibs
# are signed plain so the app bundle seal is consistent.
ENT="$BUILD_DIR/widget-entitlements.plist"
cat > "$ENT" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>com.apple.security.application-groups</key>
	<array>
		<string>group.com.aloha.music</string>
	</array>
</dict>
</plist>
EOF
echo "==> Ad-hoc signing AlohaWidgets.appex + Aloha.app (App Group template)..."
if [[ -d "$APP/Frameworks" ]]; then
  find "$APP/Frameworks" -maxdepth 1 \( -name '*.framework' -o -name '*.dylib' \) -print0 |
    while IFS= read -r -d '' nested; do
      codesign --force --sign - --timestamp=none "$nested"
    done
fi
codesign --force --sign - --timestamp=none --entitlements "$ENT" "$APPEX"
codesign --force --sign - --timestamp=none --entitlements "$ENT" "$APP"

# Assert the signature really carries the App Group on both
# sides; shipping without it is the exact 无效果 bug above.
for bundle in "$APP" "$APPEX"; do
  if ! codesign -d --entitlements - "$bundle" 2>/dev/null | grep -q 'group\.com\.aloha\.music'; then
    echo "error: $bundle signature lacks group.com.aloha.music entitlement" >&2
    codesign -d --entitlements - "$bundle" || true
    exit 1
  fi
done
echo "==> App Group entitlement present in app + appex signatures."

OUT="$BUILD_DIR/Aloha-${VERSION}.ipa"
rm -rf "$BUILD_DIR/Payload" "$OUT"
mkdir "$BUILD_DIR/Payload"
cp -R "$APP" "$BUILD_DIR/Payload/"
(cd "$BUILD_DIR" && zip -q -9 -ry "Aloha-${VERSION}.ipa" Payload)
rm -rf "$BUILD_DIR/Payload"
echo "wrote $OUT"
