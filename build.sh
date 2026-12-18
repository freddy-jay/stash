#!/bin/sh
# Builds Stash.app in this folder. Run: ./build.sh
set -e
cd "$(dirname "$0")"
swift build -c release
APP=Stash.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Stash "$APP/Contents/MacOS/Stash"
cp Resources/Stash.icns "$APP/Contents/Resources/Stash.icns"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>local.stash</string>
    <key>CFBundleName</key><string>Stash</string>
    <key>CFBundleExecutable</key><string>Stash</string>
    <key>CFBundleIconFile</key><string>Stash.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
</dict>
</plist>
PLIST
# Ad hoc by default. Set SIGN_ID to a real identity (security find-identity -p codesigning)
# so macOS keeps the Accessibility permission across rebuilds.
codesign --force --sign "${SIGN_ID:--}" "$APP"
# Tell Launch Services the bundle changed, or Finder and System Settings keep the old icon.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP" || true
echo "Built $APP"
