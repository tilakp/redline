#!/bin/bash
# Builds Redline.app: release build, bundle with Info.plist and icon, ad-hoc sign.
#   ./build_app.sh            # builds mac/Redline.app
#   ./build_app.sh --install  # also copies it to /Applications (quit Redline first)
set -euo pipefail
cd "$(dirname "$0")"

APP="Redline.app"
BUNDLE_ID="io.github.tilakp.redline"

swift build -c release

# The bundle has three files; a new build writes over them.
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
rm -f "$APP/Contents/Resources/index.html"   # from a version before December 2026: not part of this app
cp ".build/release/Redline" "$APP/Contents/MacOS/Redline"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signing is enough: the app needs no privacy permissions.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    ditto "$APP" "/Applications/$APP"
    rm -f "/Applications/$APP/Contents/Resources/index.html"   # as above, else the signature does not match
    echo "Installed to /Applications/$APP"
fi
