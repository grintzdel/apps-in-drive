#!/bin/bash
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
CHROME=${CHROME:-"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

node "$HERE/draw.mjs"
SET="$WORK/AppIcon.iconset"
mkdir -p "$SET"

render() {
  local svg=$1 px=$2 out=$3
  printf '<html><body style="margin:0;background:transparent"><img src="file://%s" width="%s" height="%s"></body></html>' \
    "$HERE/$svg" "$px" "$px" >"$WORK/page.html"
  "$CHROME" --headless=new --disable-gpu --hide-scrollbars --user-data-dir="$WORK/profile" \
    --default-background-color=00000000 --force-device-scale-factor=1 --window-size="$px,$px" \
    --screenshot="$out" "file://$WORK/page.html" >/dev/null 2>&1
}

render AppIcon-small.svg 16 "$SET/icon_16x16.png"
render AppIcon-small.svg 32 "$SET/icon_16x16@2x.png"
render AppIcon-small.svg 32 "$SET/icon_32x32.png"
render AppIcon-small.svg 64 "$SET/icon_32x32@2x.png"
render AppIcon.svg 128 "$SET/icon_128x128.png"
render AppIcon.svg 256 "$SET/icon_128x128@2x.png"
render AppIcon.svg 256 "$SET/icon_256x256.png"
render AppIcon.svg 512 "$SET/icon_256x256@2x.png"
render AppIcon.svg 512 "$SET/icon_512x512.png"
render AppIcon.svg 1024 "$SET/icon_512x512@2x.png"
iconutil -c icns "$SET" -o "$HERE/AppIcon.icns"
echo "$HERE/AppIcon.icns"
