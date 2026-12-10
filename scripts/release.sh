#!/bin/bash
# Makes a signed, notarized, stapled release zip: dist/Display-Volume-<version>.zip
#
# Needs:
#   - a "Developer ID Application" certificate in your keychain
#     (or set SIGN_IDENTITY to the identity to use)
#   - notarytool credentials saved in the keychain, once:
#       xcrun notarytool store-credentials display-volume \
#         --apple-id you@example.com --team-id TEAMID
#     (or set NOTARY_PROFILE to another saved profile name)
#
# Then publish with:
#   gh release create v<version> dist/Display-Volume-<version>.zip --title "Display Volume <version>"
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
NOTARY_PROFILE="${NOTARY_PROFILE:-display-volume}"
export SIGN_IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -nE 's/.*"(Developer ID Application[^"]*)".*/\1/p' | head -1)}"
if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "No Developer ID Application identity found. Set SIGN_IDENTITY." >&2
  exit 1
fi

./build.sh
APP="build/Display Volume.app"
codesign --verify --strict --verbose=2 "$APP"

mkdir -p dist
ZIP="dist/Display-Volume-$VERSION.zip"
rm -f "$ZIP"

echo "Notarizing ${VERSION}…"
ditto -c -k --keepParent "$APP" "$ZIP"
xcrun notarytool submit "$ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
xcrun stapler staple "$APP"
xcrun stapler validate "$APP"
spctl --assess --type execute --verbose=2 "$APP"

# Zip again so the download carries the stapled ticket.
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
shasum -a 256 "$ZIP" | tee "$ZIP.sha256"
echo "Ready: $ZIP"
