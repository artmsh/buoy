#!/usr/bin/env bash
# Builds a release binary and wraps it in Buoy.app (ad-hoc signed, for this Mac).
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release
APP="Buoy.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Buoy" "$APP/Contents/MacOS/Buoy"
cp packaging/Info.plist "$APP/Contents/Info.plist"

# The icon is drawn by the app itself, so it always matches the in-app buoy.
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
"$APP/Contents/MacOS/Buoy" --icon "$ICONSET/icon_512x512@2x.png"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z "$((size * 2))" "$((size * 2))" "$ICONSET/icon_512x512@2x.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "Built $PWD/$APP"
