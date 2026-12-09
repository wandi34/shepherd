#!/usr/bin/env bash
# Builds Shepherd with SwiftPM and wraps the binary into build/Shepherd.app (ad-hoc signed).
set -euo pipefail

CONFIG="${1:-release}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/Shepherd.app"
VERSION="$(sed -n 's/.*static let version = "\(.*\)".*/\1/p' "$ROOT/Sources/ShepherdCore/Models.swift")"

cd "$ROOT"
swift build -c "$CONFIG" --product Shepherd
BIN="$(swift build -c "$CONFIG" --show-bin-path)/Shepherd"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Shepherd"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>         <string>dev.shepherd.Shepherd</string>
    <key>CFBundleName</key>               <string>Shepherd</string>
    <key>CFBundleDisplayName</key>        <string>Shepherd</string>
    <key>CFBundleExecutable</key>         <string>Shepherd</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>CFBundleShortVersionString</key> <string>${VERSION}</string>
    <key>CFBundleVersion</key>            <string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key>     <string>13.0</string>
    <key>LSApplicationCategoryType</key>  <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>    <true/>
    <key>NSHumanReadableCopyright</key>   <string>Copyright © 2026 Andreas Winter. MIT License.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP" >/dev/null
echo "Built $APP ($CONFIG, version $VERSION)"
