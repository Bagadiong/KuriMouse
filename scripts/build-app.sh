#!/bin/bash
# Build KuriMouse.app into ./build and sign it.
# Signing with a stable identity (Apple Development / Developer ID) keeps macOS permissions
# such as Input Monitoring across rebuilds; ad-hoc signing would reset them every build.
#   scripts/build-app.sh            release build
#   scripts/build-app.sh debug      debug build
#   scripts/build-app.sh --install  release build, then copy to /Applications (needed for Start at Login)
#   KURI_SIGN_IDENTITY=<sha1> ...   pick a specific signing identity
set -euo pipefail
cd "$(dirname "$0")/.."

INSTALL=0
if [ "${1:-}" = "--install" ]; then INSTALL=1; shift; fi
CONFIG="${1:-release}"
swift build -c "$CONFIG" --product KuriMouse
BIN="$(swift build -c "$CONFIG" --show-bin-path)"

APP="build/KuriMouse.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/KuriMouse" "$APP/Contents/MacOS/KuriMouse"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

IDENTITY="${KURI_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk '/Developer ID Application|Apple Development/ {print $2; exit}')}"
if [ -n "$IDENTITY" ]; then
    codesign --force --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
else
    echo "warning: no signing identity found; using ad-hoc signature (permissions reset on every build)" >&2
    codesign --force --sign - "$APP"
fi
codesign --verify --strict "$APP"
echo "Built $APP"

if [ "$INSTALL" = 1 ]; then
    DEST="/Applications/KuriMouse.app"
    if [ -d "$DEST" ]; then
        # Only replace a previous KuriMouse, never something else at that path.
        [ "$(defaults read "$DEST/Contents/Info.plist" CFBundleIdentifier 2>/dev/null)" = "com.alitara.kurimouse" ] || { echo "error: $DEST is not KuriMouse; not replacing it" >&2; exit 1; }
        pkill -TERM -f "$DEST/Contents/MacOS/KuriMouse" 2>/dev/null || true
        sleep 1
        rm -rf "$DEST"
    fi
    ditto "$APP" "$DEST"
    echo "Installed $DEST"
fi
