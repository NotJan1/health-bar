#!/bin/bash
#
# Assembles HealthBar.app from the SwiftPM build product.
#
# SwiftUI's MenuBarExtra will not install a status item for a bare executable —
# it needs a real bundle with an Info.plist and a bundle identifier. So even
# during development the app has to be run from the .app, not from
# .build/debug/HealthBar.
#
#   ./scripts/build-app.sh          debug build, fast, for iteration
#   ./scripts/build-app.sh release  optimised build for daily use
#
set -euo pipefail

CONFIG="${1:-debug}"
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/build/Health Bar.app"
BUNDLE_ID="com.healthbar.HealthBar"

# Before the version lookup: git describe has to read this repository, not
# whichever one the script happened to be called from.
cd "$ROOT"

# Derived from the git tag so a release and the version inside the bundle can
# never disagree. Override for one-off builds with VERSION=1.2.3 ./build-app.sh
if [ -z "${VERSION:-}" ]; then
  # `|| true` matters: with `set -e` and pipefail, finding no tag would abort
  # the script here instead of reaching the fallback.
  VERSION="$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')" || true
  # Untagged working build — deliberately not 1.0, so a dev build is never
  # mistaken for a release.
  [ -z "$VERSION" ] && VERSION="0.0.0"
fi

echo "==> swift build -c $CONFIG"
swift build -c "$CONFIG" --product HealthBar

BINARY="$ROOT/.build/$CONFIG/HealthBar"
if [ ! -f "$BINARY" ]; then
  echo "error: built binary not found at $BINARY" >&2
  exit 1
fi

echo "==> assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/HealthBar"

# Icon is optional: the app builds and runs without one (macOS shows a generic
# icon). Generate it with ./scripts/make-icon.sh <image>.
ICON_ENTRY=""
if [ -f "$ROOT/Resources/AppIcon.icns" ]; then
  cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
  ICON_ENTRY="    <key>CFBundleIconFile</key>       <string>AppIcon</string>"
  echo "==> bundled AppIcon.icns"
else
  echo "==> no Resources/AppIcon.icns (run scripts/make-icon.sh to add one)"
fi

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Display name carries the space; the executable filename cannot. -->
    <key>CFBundleName</key>            <string>Health Bar</string>
    <key>CFBundleDisplayName</key>     <string>Health Bar</string>
    <key>CFBundleExecutable</key>      <string>HealthBar</string>
    <key>CFBundleIdentifier</key>      <string>$BUNDLE_ID</string>
$ICON_ENTRY
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleVersion</key>         <string>$VERSION</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <!-- Menu bar accessory: no Dock icon, no app menu. -->
    <key>LSUIElement</key>             <true/>
    <key>NSHighResolutionCapable</key> <true/>
</dict>
</plist>
PLIST

# Ad-hoc signature. Enough to run locally without a password prompt; no
# Developer ID or notarisation, which this app doesn't need for personal use.
echo "==> codesign (ad-hoc)"
codesign --force --sign - --timestamp=none "$APP"

echo "==> verifying"
codesign --verify --verbose "$APP" 2>&1 | sed 's/^/    /'

echo
echo "Built: $APP"
echo "Run:   open \"$APP\""
