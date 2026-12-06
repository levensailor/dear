#!/bin/bash
# Usage: scripts/build-dmg.sh [version]   (default: MARKETING_VERSION from project.yml)
# Produces build/Dear-<version>.dmg. Unsigned unless SIGN_IDENTITY is set.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(grep MARKETING_VERSION project.yml | head -1 | sed 's/.*"\(.*\)".*/\1/')}"
VERSION="${VERSION#v}"
BUILD="${BUILD_NUMBER:-1}"
OUT=build; rm -rf "$OUT"; mkdir -p "$OUT/dmg"

xcodegen generate
SIGN=(CODE_SIGNING_ALLOWED=NO)
[ -n "${SIGN_IDENTITY:-}" ] && SIGN=(CODE_SIGN_IDENTITY="$SIGN_IDENTITY" CODE_SIGN_STYLE=Manual)
xcodebuild -project Dear.xcodeproj -scheme Dear -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$OUT/dd" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" "${SIGN[@]}" build

APP="$OUT/dd/Build/Products/Release/Dear.app"
# Ad-hoc sign so the bundle is valid on Apple Silicon (right-click > Open on first launch).
[ -z "${SIGN_IDENTITY:-}" ] && codesign --force --deep --sign - "$APP"
cp -R "$APP" "$OUT/dmg/"
ln -s /Applications "$OUT/dmg/Applications"
hdiutil create -volname "Dear $VERSION" -srcfolder "$OUT/dmg" -ov -format UDZO "$OUT/Dear-$VERSION.dmg"
echo "Built $OUT/Dear-$VERSION.dmg"
