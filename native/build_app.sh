#!/bin/bash
# Builds "Redline Native.app": release build, bundle with Info.plist and icon, ad-hoc sign.
# It has its own app ID, so it can run next to Redline.app until it can do the same things.
#   ./build_app.sh            # builds native/Redline Native.app
#   ./build_app.sh --install  # also copies it to /Applications (quit Redline Native first)
set -euo pipefail
cd "$(dirname "$0")"

APP="Redline Native.app"
BUNDLE_ID="io.github.tilakp.redline.native"

swift build -c release

# The bundle has three files; a new build writes over them.
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/Redline" "$APP/Contents/MacOS/Redline"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp ../mac/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signing is enough: the app needs no privacy permissions.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    ditto "$APP" "/Applications/$APP"
    echo "Installed to /Applications/$APP"
fi
