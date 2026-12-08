#!/usr/bin/env bash
set -euo pipefail

BIN_PATH=".build/release/RoomcraftApp"
APP_DIR="dist/Roomcraft.app"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/RoomcraftApp"
cp assets/icon/AppIcon.icns "$APP_DIR/Contents/Resources/AppIcon.icns"
# macOS 26 icon (light, dark, tinted, clear) compiled from assets/icon/Roomcraft.icon by scripts/compile-icone.sh
cp assets/icon/Assets.car "$APP_DIR/Contents/Resources/Assets.car"

# Furniture catalog (index + icons + base pieces, built by tools/catalog-build, published as a GitHub release).
# Without it the app still runs and offers to download it from the furniture panel.
CATALOG_URL="https://github.com/ppocass/roomcraft/releases/download/catalog-base/catalog-base.zip"
if curl -fsSL --retry 3 -o /tmp/catalog-base.zip "$CATALOG_URL"; then
  mkdir -p "$APP_DIR/Contents/Resources/Catalog"
  unzip -q /tmp/catalog-base.zip -d "$APP_DIR/Contents/Resources/Catalog"
  echo "catalog: $(ls "$APP_DIR/Contents/Resources/Catalog/icons"/* | wc -l) icons"
else
  echo "warning: furniture catalog not downloaded ($CATALOG_URL)"
fi

cat > "$APP_DIR/Contents/Info.plist" << 'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>RoomcraftApp</string>
    <key>CFBundleIdentifier</key>
    <string>com.ppocass.roomcraft</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>Roomcraft</string>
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
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key>
            <string>Plan Sweet Home 3D</string>
            <key>CFBundleTypeRole</key>
            <string>Editor</string>
            <key>LSHandlerRank</key>
            <string>Alternate</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>com.eteks.sweethome3d.home</string>
            </array>
        </dict>
    </array>
    <key>UTImportedTypeDeclarations</key>
    <array>
        <dict>
            <key>UTTypeConformsTo</key>
            <array>
                <string>public.data</string>
            </array>
            <key>UTTypeDescription</key>
            <string>Plan Sweet Home 3D</string>
            <key>UTTypeIdentifier</key>
            <string>com.eteks.sweethome3d.home</string>
            <key>UTTypeTagSpecification</key>
            <dict>
                <key>public.filename-extension</key>
                <array>
                    <string>sh3d</string>
                </array>
            </dict>
        </dict>
    </array>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP_DIR"
mkdir -p dist
ditto -c -k --keepParent "$APP_DIR" "dist/Roomcraft-macos-arm64.zip"
