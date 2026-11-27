#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

APP_NAME="MiddleScroll"
APP_DIR="build/${APP_NAME}.app"
MACOS_DIR="${APP_DIR}/Contents/MacOS"
RESOURCES_DIR="${APP_DIR}/Contents/Resources"

if [ ! -f "Resources/AppIcon.icns" ] || [ "Scripts/GenerateIcon.swift" -nt "Resources/AppIcon.icns" ]; then
    ICONSET_DIR="build/AppIcon.iconset"
    rm -rf "$ICONSET_DIR"
    swiftc -O -parse-as-library -module-cache-path /tmp/swift-module-cache -framework Cocoa Scripts/GenerateIcon.swift -o /tmp/generate_icon
    /tmp/generate_icon "$ICONSET_DIR"
    iconutil -c icns "$ICONSET_DIR" -o Resources/AppIcon.icns
    rm -rf "$ICONSET_DIR"
fi

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

swiftc -O \
    -module-cache-path /tmp/swift-module-cache \
    -framework Cocoa \
    -framework CoreGraphics \
    -framework ApplicationServices \
    -framework ServiceManagement \
    Sources/Settings.swift \
    Sources/AnchorOverlayWindow.swift \
    Sources/ScrollEngine.swift \
    Sources/AppDelegate.swift \
    Sources/main.swift \
    -o "${MACOS_DIR}/${APP_NAME}"

cp Resources/Info.plist "${APP_DIR}/Contents/Info.plist"
cp Resources/AppIcon.icns "${RESOURCES_DIR}/AppIcon.icns"

codesign --force --deep --sign - "$APP_DIR"
touch "$APP_DIR"

echo "Built ${APP_DIR} successfully."
