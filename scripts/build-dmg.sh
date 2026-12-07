#!/bin/bash
# Usage: scripts/build-dmg.sh [version]   (default: MARKETING_VERSION from project.yml)
# Produces build/Dear-<version>.dmg.
#
# Env (all optional; without them the app is ad-hoc signed and not notarized):
#   DEVELOPER_ID_IDENTITY   e.g. "Developer ID Application: Name (TEAMID)"
#   Notarization, either:
#     APPLE_ID, APPLE_NOTARIZATION_PASSWORD (app-specific password), APPLE_TEAM_ID
#     AC_API_KEY_ID, AC_API_ISSUER_ID, AC_API_KEY_P8 (base64 .p8)   App Store Connect API key
#   DEVELOPER_ID_PROVISIONING_PROFILE (base64 .provisionprofile) + APPLE_TEAM_ID or DEVELOPMENT_TEAM: enables iCloud sync
#   BUILD_NUMBER
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(grep MARKETING_VERSION project.yml | head -1 | sed 's/.*"\(.*\)".*/\1/')}"
VERSION="${VERSION#v}"
BUILD="${BUILD_NUMBER:-1}"
TEAM="${APPLE_TEAM_ID:-${DEVELOPMENT_TEAM:-}}"
OUT=build; rm -rf "$OUT"; mkdir -p "$OUT/dmg"
ENT=Dear/Resources/Dear-DMG.entitlements
log() { echo "==> $*"; }

xcodegen generate
xcodebuild -project Dear.xcodeproj -scheme Dear -configuration Release \
  -destination 'platform=macOS' -derivedDataPath "$OUT/dd" \
  MARKETING_VERSION="$VERSION" CURRENT_PROJECT_VERSION="$BUILD" DEVELOPMENT_TEAM="$TEAM" CODE_SIGNING_ALLOWED=NO build
APP="$OUT/dd/Build/Products/Release/Dear.app"

identity="-"
[ -n "${DEVELOPER_ID_IDENTITY:-}" ] && identity="$DEVELOPER_ID_IDENTITY"
if [ "$identity" != "-" ] && [ -n "${DEVELOPER_ID_PROVISIONING_PROFILE:-}" ] && [ -n "$TEAM" ]; then
  log "embedding provisioning profile (iCloud enabled)"
  echo "$DEVELOPER_ID_PROVISIONING_PROFILE" | base64 --decode > "$APP/Contents/embedded.provisionprofile"
  ENT="$OUT/Dear-iCloud.entitlements"
  sed "s/__TEAMID__/$TEAM/g" Dear/Resources/Dear-DMG-iCloud.entitlements > "$ENT"
else
  log "no provisioning profile: building without iCloud (notes stay local)"
fi
flags=(--force --deep --options runtime --entitlements "$ENT" --sign "$identity")
[ "$identity" != "-" ] && flags+=(--timestamp)
log "signing with: $([ "$identity" = "-" ] && echo ad-hoc || echo "$identity")"
codesign "${flags[@]}" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

# notarize <file-to-submit> <file-to-staple>
notarize() {
  local auth=()
  if [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_NOTARIZATION_PASSWORD:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ]; then
    auth=(--apple-id "$APPLE_ID" --password "$APPLE_NOTARIZATION_PASSWORD" --team-id "$APPLE_TEAM_ID")
  elif [ -n "${AC_API_KEY_ID:-}" ] && [ -n "${AC_API_ISSUER_ID:-}" ] && [ -n "${AC_API_KEY_P8:-}" ]; then
    local key; key="$(mktemp -t notary).p8"
    echo "$AC_API_KEY_P8" | base64 --decode > "$key"
    auth=(--key "$key" --key-id "$AC_API_KEY_ID" --issuer "$AC_API_ISSUER_ID")
  fi
  if [ "$identity" = "-" ] || [ ${#auth[@]} -eq 0 ]; then
    log "skipping notarization of $(basename "$1") (identity or credentials not configured)"; return 0
  fi
  log "notarizing $(basename "$1")"
  xcrun notarytool submit "$1" "${auth[@]}" --wait
  xcrun stapler staple "$2"
}

if [ "$identity" != "-" ]; then
  ditto -c -k --keepParent "$APP" "$OUT/Dear-notarize.zip"
  notarize "$OUT/Dear-notarize.zip" "$APP"
fi

cp -R "$APP" "$OUT/dmg/"
ln -s /Applications "$OUT/dmg/Applications"
DMG="$OUT/Dear-$VERSION.dmg"
hdiutil create -volname "Dear $VERSION" -srcfolder "$OUT/dmg" -ov -format UDZO "$DMG" >/dev/null
if [ "$identity" != "-" ]; then
  codesign --force --timestamp --sign "$identity" "$DMG"
  notarize "$DMG" "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG" || true
fi
log "Built $DMG"
