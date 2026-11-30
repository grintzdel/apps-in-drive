#!/bin/bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
OUT="$HERE/build/AppDrive.app"
VERSION=$(date +%Y.%m.%d)

cd "$HERE"
swift build -c release --product AppDrive
BIN=$(swift build -c release --product AppDrive --show-bin-path)/AppDrive

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/AppDrive"
cp "$HERE/../bin/appdrive" "$OUT/Contents/Resources/appdrive"
cat >"$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>AppDrive</string>
  <key>CFBundleIdentifier</key><string>io.appdrive.AppDrive</string>
  <key>CFBundleName</key><string>AppDrive</string>
  <key>CFBundleDisplayName</key><string>AppDrive</string>
  <key>CFBundleDevelopmentRegion</key><string>fr</string>
  <key>CFBundleLocalizations</key><array><string>fr</string></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$OUT" >/dev/null

if [ "${1:-}" = --install ]; then
  DEST="$HOME/Applications/AppDrive.app"
  pkill -x AppDrive 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST"
  ditto "$OUT" "$DEST"
  OUT=$DEST
fi
echo "$OUT"
