#!/bin/bash
# Build a downloadable KuriMouse installer for GitHub Releases:
#   build/release/KuriMouse-<version>.dmg   (universal: Apple Silicon + Intel)
#   build/release/KuriMouse-<version>.dmg.sha256
#
# The app is signed ad-hoc: no personal certificate details end up in the download.
# Without an Apple Developer ID and notarization, macOS asks people to confirm the first
# launch (System Settings -> Privacy & Security -> Open Anyway). See README "Install".
#   KURI_RELEASE_IDENTITY="Developer ID Application: ..." scripts/make-release.sh
# signs with a Developer ID instead (notarize the .dmg afterwards with notarytool).
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(defaults read "$PWD/Resources/Info.plist" CFBundleShortVersionString)"
OUT="build/release"
APP="$OUT/KuriMouse.app"
DMG="$OUT/KuriMouse-$VERSION.dmg"

swift build -c release --product KuriMouse --arch arm64 --arch x86_64
BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/KuriMouse" "$APP/Contents/MacOS/KuriMouse"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xattr -cr "$APP"

IDENTITY="${KURI_RELEASE_IDENTITY:--}"
if [ "$IDENTITY" = "-" ]; then
    codesign --force --options runtime --sign - "$APP"
else
    codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
fi
codesign --verify --strict "$APP"

# Disk image with the app and a shortcut to Applications, so installing is a single drag.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/KuriMouse.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "KuriMouse $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG"
rm -rf "$APP"

(cd "$OUT" && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Built $DMG ($(lipo -archs "$BIN/KuriMouse"))"
cat "$DMG.sha256"
