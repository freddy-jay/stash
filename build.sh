#!/bin/sh
# Builds Stash.app in this folder. Run: ./build.sh
#
# Optional settings:
#   SIGN_ID    codesigning identity (security find-identity -v -p codesigning). Signs with the
#              hardened runtime, which notarization needs, and macOS keeps the Accessibility
#              permission across rebuilds. Without it the app is signed ad hoc.
#   VERSION    version shown to users, for example 1.2.0 (default 0.1)
#   BUILD      build number (default 1)
#   UNIVERSAL  1 builds for Apple silicon and Intel
set -e
cd "$(dirname "$0")"
if [ "$UNIVERSAL" = 1 ]; then
    set -- -c release --arch arm64 --arch x86_64
else
    set -- -c release
fi
swift build "$@"
BIN="$(swift build "$@" --show-bin-path)/Stash"
APP=Stash.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Stash"
cp Resources/Stash.icns "$APP/Contents/Resources/Stash.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>io.github.freddy-jay.stash</string>
    <key>CFBundleName</key><string>Stash</string>
    <key>CFBundleExecutable</key><string>Stash</string>
    <key>CFBundleIconFile</key><string>Stash.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION:-0.1}</string>
    <key>CFBundleVersion</key><string>${BUILD:-1}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
plutil -lint "$APP/Contents/Info.plist" >/dev/null
if [ -n "$SIGN_ID" ]; then
    codesign --force --options runtime --timestamp --sign "$SIGN_ID" "$APP"
else
    codesign --force --sign - "$APP"
fi
# Tell Launch Services the bundle changed, or Finder and System Settings keep the old icon.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true
echo "Built $APP"
