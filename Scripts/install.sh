#!/usr/bin/env bash
# Builds Buoy.app, signs it with the Mac's Apple Development identity and puts
# it in /Applications, restarting the app if it was running.
#
#   ./Scripts/install.sh
#   BUOY_INSTALL_DIR=~/Applications ./Scripts/install.sh
#
# A stable signing identity matters here: macOS ties the Reminders permission
# to the app's code identity, and an ad-hoc signature changes with every build,
# so each install would ask again. The designated requirement of an Apple
# Development signature pins the certificate's common name, which stays the
# same across builds and across certificate renewals.
set -euo pipefail
cd "$(dirname "$0")/.."

DEST="${BUOY_INSTALL_DIR:-/Applications}"
TARGET="${DEST:?}/Buoy.app"

# By SHA-1: the login keychain holds two certificates with the same name, and
# codesign refuses an ambiguous name.
if [ -z "${CODESIGN_IDENTITY:-}" ]; then
  CODESIGN_IDENTITY="$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')"
fi
if [ -z "$CODESIGN_IDENTITY" ]; then
  echo "::warning::No Apple Development identity found: this build is ad-hoc signed and will ask for Reminders access again."
  CODESIGN_IDENTITY=-
fi

CODESIGN_IDENTITY="$CODESIGN_IDENTITY" ./Scripts/bundle.sh
codesign --verify --strict Buoy.app

# Match the installed binary's path, so a self-test or a development build
# running from elsewhere is left alone.
RUNNING_PATTERN="^$TARGET/Contents/MacOS/Buoy"
was_running=false
if pgrep -f "$RUNNING_PATTERN" >/dev/null; then
  was_running=true
  # Every change is already on disk (atomic writes on each action), so a plain
  # terminate loses at most a reply that was still streaming.
  pkill -TERM -f "$RUNNING_PATTERN" || true
  for _ in $(seq 1 50); do
    pgrep -f "$RUNNING_PATTERN" >/dev/null || break
    sleep 0.2
  done
fi

# Copy beside the target first, then swap, so a failed copy leaves the old app.
rm -rf "$TARGET.new"
ditto Buoy.app "$TARGET.new"
rm -rf "$TARGET"
mv "$TARGET.new" "$TARGET"

if $was_running; then
  open -g "$TARGET"
fi

version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$TARGET/Contents/Info.plist")"
commit="$(/usr/libexec/PlistBuddy -c 'Print :BuoyCommit' "$TARGET/Contents/Info.plist" 2>/dev/null || echo unknown)"
signed_by="$(codesign -dvv "$TARGET" 2>&1 | sed -n 's/^Authority=//p' | head -1)"
echo "Installed $TARGET: build $version ($commit), signed by ${signed_by:-ad-hoc}, restarted=$was_running"
