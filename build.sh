#!/bin/bash
# Builds build/Display Volume.app.  ./build.sh install  also copies it to ~/Applications.
#
# Signing: uses $SIGN_IDENTITY if set, otherwise the first "Apple Development"
# identity, otherwise ad-hoc. Use a real identity: macOS ties the Accessibility
# grant to the signature, and an ad-hoc signature changes on every build, so you
# would have to allow access again after each rebuild.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DisplayVolume"

APP="build/Display Volume.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DisplayVolume"
cp Resources/Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | sed -nE 's/.*"(Apple Development[^"]*)".*/\1/p' | head -1)}"
IDENTITY="${IDENTITY:--}"
# A secure timestamp is required for notarization; ad-hoc signatures can't have one.
TIMESTAMP=--timestamp
[[ "$IDENTITY" == "-" ]] && TIMESTAMP=--timestamp=none
codesign --force --options runtime $TIMESTAMP --sign "$IDENTITY" "$APP"
echo "Built $APP (signed: $IDENTITY)"

if [[ "${1:-}" == "install" ]]; then
  mkdir -p ~/Applications
  pkill -x DisplayVolume 2>/dev/null || true
  rm -rf ~/Applications/"Display Volume.app"
  cp -R "$APP" ~/Applications/
  echo "Installed to ~/Applications/Display Volume.app"
  open ~/Applications/"Display Volume.app"
fi
