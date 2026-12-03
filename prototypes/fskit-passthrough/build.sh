#!/bin/bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
IDENTITY=${APPS_IN_DRIVE_SIGN_IDENTITY:--}
APP=$HERE/build/FSKitProbe.app
EXT=$APP/Contents/Extensions/Passthrough.appex

rm -rf "$APP"
mkdir -p "$EXT/Contents/MacOS" "$APP/Contents/MacOS"
xcrun swiftc -parse-as-library -application-extension -target arm64-apple-macos26.0 -O \
  "$HERE/Passthrough.swift" -o "$EXT/Contents/MacOS/Passthrough"
xcrun swiftc -target arm64-apple-macos26.0 "$HERE/Host.swift" -o "$APP/Contents/MacOS/FSKitProbe"
cp "$HERE/Passthrough-Info.plist" "$EXT/Contents/Info.plist"
cp "$HERE/Host-Info.plist" "$APP/Contents/Info.plist"
if [ -n "${PROVISIONING_PROFILE:-}" ]; then
  cp "$PROVISIONING_PROFILE" "$EXT/Contents/embedded.provisionprofile"
fi
codesign --force --sign "$IDENTITY" --options runtime --entitlements "$HERE/Passthrough.entitlements" "$EXT"
codesign --force --sign "$IDENTITY" --options runtime "$APP"

if [ "${1:-}" = --install ]; then
  rm -rf "$HOME/Applications/FSKitProbe.app"
  ditto "$APP" "$HOME/Applications/FSKitProbe.app"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R \
    "$HOME/Applications/FSKitProbe.app"
fi
echo "$APP"
