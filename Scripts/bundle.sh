#!/usr/bin/env bash
# Builds a release binary and wraps it in Buoy.app.
#
# CODESIGN_IDENTITY: "-" (ad-hoc, the default) or the SHA-1 of a signing
# identity. Scripts/install.sh passes the Mac's Apple Development identity.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP="Buoy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Buoy" "$APP/Contents/MacOS/Buoy"
cp packaging/Info.plist "$APP/Contents/Info.plist"
# Per-language bundle strings (the Reminders permission text); the presence of
# uk.lproj is also what lets macOS draw its own menus in Ukrainian.
cp -R packaging/en.lproj packaging/uk.lproj "$APP/Contents/Resources/"

# Build number = commit count; the commit itself goes in BuoyCommit, which the
# Settings screen shows so you can tell which build is installed.
if git rev-parse --git-dir >/dev/null 2>&1; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $(git rev-list --count HEAD)" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :BuoyCommit string $(git rev-parse --short HEAD)" "$APP/Contents/Info.plist"
fi

# The icon is drawn by the app itself, so it always matches the in-app buoy.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
"$APP/Contents/MacOS/Buoy" --icon "$ICONSET/icon_512x512@2x.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign "${CODESIGN_IDENTITY:--}" "$APP"
echo "Built $PWD/$APP"
