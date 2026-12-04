#!/bin/bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
APP_NAME="Apps in Drive"
OUT="$HERE/build/$APP_NAME.app"
VERSION=${APPS_IN_DRIVE_VERSION:-0.0.0}
BUILD=$(date +%Y%m%d%H%M)

cd "$HERE"
swift build -c release --product AppsInDrive
BIN_DIR=$(swift build -c release --product AppsInDrive --show-bin-path)
BIN=$BIN_DIR/AppsInDrive

rm -rf "$OUT"
mkdir -p "$OUT/Contents/MacOS" "$OUT/Contents/Resources"
cp "$BIN" "$OUT/Contents/MacOS/AppsInDrive"
cp "$HERE/../bin/apps-in-drive" "$OUT/Contents/Resources/apps-in-drive"
cp "$HERE/icon/AppIcon.icns" "$OUT/Contents/Resources/AppIcon.icns"
find "$BIN_DIR/AppsInDrive_AppsInDrive.bundle" -maxdepth 3 -type d -name '*.lproj' -exec cp -R {} "$OUT/Contents/Resources/" \;
[ -f "$OUT/Contents/Resources/fr.lproj/Localizable.strings" ] || { echo "build.sh: the French strings were not built" >&2; exit 1; }
mkdir -p "$OUT/Contents/Resources/en.lproj"
cat >"$OUT/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>AppsInDrive</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>io.apps-in-drive.app</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>fr</string></array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
IDENTITY=${APPS_IN_DRIVE_SIGN_IDENTITY:--}
if [ "$IDENTITY" = - ]; then
  codesign --force --sign - "$OUT" >/dev/null
else
  codesign --force --options runtime --timestamp --sign "$IDENTITY" "$OUT" >/dev/null
fi

if [ "${1:-}" = --install ]; then
  DEST="$HOME/Applications/$APP_NAME.app"
  LEGACY="$HOME/Applications/AppDrive.app"
  pkill -x AppsInDrive 2>/dev/null || true
  pkill -x AppDrive 2>/dev/null || true
  mkdir -p "$HOME/Applications"
  rm -rf "$DEST" "$LEGACY"
  ditto "$OUT" "$DEST"
  OUT=$DEST
fi
echo "$OUT"
