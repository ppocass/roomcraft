#!/usr/bin/env bash
set -euo pipefail

BIN_PATH=".build/release/RoomcraftApp"
APP_DIR="dist/Roomcraft.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/RoomcraftApp"

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>RoomcraftApp</string>
    <key>CFBundleIdentifier</key>
    <string>com.ppocass.roomcraft</string>
    <key>CFBundleName</key>
    <string>Roomcraft</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
mkdir -p dist
ditto -c -k --keepParent "$APP_DIR" "dist/Roomcraft-macos-arm64.zip"
