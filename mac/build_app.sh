#!/bin/bash
# Builds Redline.app: release build, bundle with Info.plist, icon and the repo's index.html, ad-hoc sign.
#   ./build_app.sh            # builds mac/Redline.app
#   ./build_app.sh --install  # also copies it to /Applications (quit Redline first)
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Redline"
BUNDLE_ID="io.github.tilakp.redline"

swift build -c release

APP="$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/release/$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp ../index.html "$APP/Contents/Resources/index.html"   # the same editor as the web version

# Ad-hoc signing is enough: Redline needs no privacy permissions.
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP"
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
    rm -rf "/Applications/$APP"
    cp -R "$APP" "/Applications/$APP"
    echo "Installed to /Applications/$APP"
fi
