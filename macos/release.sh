#!/bin/bash
set -euo pipefail

usage() {
  cat <<EOF
Usage: macos/release.sh <version>

Builds "Apps in Drive" at <version> and zips it into macos/build/Apps-in-Drive-<version>.zip.

Signing and notarization run only when their settings are present:
  APPS_IN_DRIVE_SIGN_IDENTITY   Developer ID Application identity (otherwise ad-hoc signed)
  NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER
                                App Store Connect API key used by notarytool (otherwise not notarized)
EOF
}

[ $# -eq 1 ] || { usage >&2; exit 2; }
VERSION=${1#v}
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.]+)?$ ]] || { echo "Not a version: $1" >&2; exit 2; }

HERE=$(cd "$(dirname "$0")" && pwd)
APP=$(APPS_IN_DRIVE_VERSION=$VERSION "$HERE/build.sh" | tail -1)
ZIP="$HERE/build/Apps-in-Drive-$VERSION.zip"

package() {
  rm -f "$ZIP"
  ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
}

package
if [ -n "${NOTARY_KEY_PATH:-}" ]; then
  [ "${APPS_IN_DRIVE_SIGN_IDENTITY:--}" != - ] || { echo "Notarization needs APPS_IN_DRIVE_SIGN_IDENTITY" >&2; exit 1; }
  xcrun notarytool submit "$ZIP" --key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
  xcrun stapler staple "$APP"
  package
  spctl --assess --type execute --verbose "$APP"
fi

codesign --verify --strict --verbose=2 "$APP"
echo "version=$VERSION"
echo "zip=$ZIP"
echo "sha256=$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"
