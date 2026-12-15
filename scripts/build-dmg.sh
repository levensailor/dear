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
#   SPARKLE_ED_PRIVATE_KEY: Sparkle EdDSA private key; writes build/appcast.xml for auto update
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:-$(grep MARKETING_VERSION project.yml | head -1 | sed 's/.*"\(.*\)".*/\1/')}"
VERSION="${VERSION#v}"
BUILD="${BUILD_NUMBER:-1}"
TEAM="${APPLE_TEAM_ID:-${DEVELOPMENT_TEAM:-}}"
OUT=build; rm -rf "$OUT"; mkdir -p "$OUT/dmg"
ENT=Dear/Resources/Dear-DMG.entitlements
log() { echo "==> $*"; }

scripts/fetch-sparkle.sh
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
flags=(--force --options runtime --sign "$identity")
[ "$identity" != "-" ] && flags+=(--timestamp)
[ "$identity" != "-" ] && [ -f "${CODESIGN_KEYCHAIN:-}" ] && flags+=(--keychain "$CODESIGN_KEYCHAIN")
sign() {
  local attempt
  for attempt in 1 2 3; do
    codesign "$@" && return 0
    [ "$attempt" -eq 3 ] && return 1
    log "codesign failed (attempt $attempt/3); retrying..."
    sleep 2
  done
}
xattr -cr "$APP"
log "signing with: $([ "$identity" = "-" ] && echo ad-hoc || echo "$identity")"
# Nested code first, inside out. Not --deep: that would give Sparkle's helpers the app's entitlements.
SPK="$APP/Contents/Frameworks/Sparkle.framework"
if [ -d "$SPK" ]; then
  sign "${flags[@]}" "$SPK/Versions/B/XPCServices/Installer.xpc"
  sign "${flags[@]}" --preserve-metadata=entitlements "$SPK/Versions/B/XPCServices/Downloader.xpc"
  sign "${flags[@]}" "$SPK/Versions/B/Autoupdate"
  sign "${flags[@]}" "$SPK/Versions/B/Updater.app"
  sign "${flags[@]}" "$SPK"
fi
sign "${flags[@]}" --entitlements "$ENT" "$APP"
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
  # The upload can sit forever on "initiating connection". Processing after Apple
  # has the file is a separate wait, so a slow check is not uploaded again.
  local attempt output id=""
  for attempt in 1 2 3; do
    if output="$(perl -e 'alarm shift; exec @ARGV or die $!' 120 xcrun notarytool submit "$1" "${auth[@]}" --no-wait --output-format json)"; then
      id="$(printf '%s\n' "$output" | sed -n 's/.*"id" *: *"\([^"]*\)".*/\1/p' | head -1)"
      if [ -n "$id" ]; then
        log "Apple has $(basename "$1") as $id"
        break
      fi
    fi
    log "upload attempt $attempt of $(basename "$1") did not finish"
    sleep 10
    id=""
  done
  if [ -z "$id" ]; then
    echo "notarization failed for $(basename "$1")" >&2
    return 1
  fi
  if ! xcrun notarytool wait "$id" "${auth[@]}" --timeout 8m \
    && ! xcrun notarytool wait "$id" "${auth[@]}" --timeout 6m; then
    echo "notarization failed for $(basename "$1")" >&2
    return 1
  fi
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
  dmg_flags=(--force --timestamp --sign "$identity")
  [ -f "${CODESIGN_KEYCHAIN:-}" ] && dmg_flags+=(--keychain "$CODESIGN_KEYCHAIN")
  sign "${dmg_flags[@]}" "$DMG"
  notarize "$DMG" "$DMG"
  spctl --assess --type open --context context:primary-signature -v "$DMG" || true
fi
log "Built $DMG"

# Auto update feed: sign the DMG with Sparkle's EdDSA key and describe it in appcast.xml (uploaded with the release).
if [ -n "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then
  SIGN_UPDATE=Vendor/Sparkle/bin/sign_update
  sig="$(printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$SIGN_UPDATE" --ed-key-file - "$DMG")"
  case "$sig" in *edSignature=*) ;; *) echo "sign_update failed" >&2; exit 1 ;; esac
  edsig="$(printf '%s' "$sig" | sed -E 's/.*edSignature="([^"]+)".*/\1/')"
  pubkey="$(/usr/libexec/PlistBuddy -c "Print :SUPublicEDKey" "$APP/Contents/Info.plist")"
  swift scripts/verify-update-signature.swift "$pubkey" "$edsig" "$DMG"
  REPO="${GITHUB_REPOSITORY:-levensailor/dear}"
  TAG="v$VERSION"
  notes_html="$(python3 - <<'PY'
import html, pathlib, sys
path = pathlib.Path("RELEASE-NOTES.md")
if not path.is_file():
    sys.exit("RELEASE-NOTES.md is missing")
lines = [line.strip() for line in path.read_text().splitlines() if line.strip()]
if not 3 <= len(lines) <= 8:
    sys.exit(f"RELEASE-NOTES.md must be 3 to 8 lines, found {len(lines)}")
parts = []
for line in lines:
    text = line[2:].strip() if line.startswith("- ") else line
    parts.append("<p>" + html.escape(text).replace("]]>", "]]&gt;") + "</p>")
print("".join(parts))
PY
)"
  APPCAST="$OUT/appcast.xml" NOTES_HTML="$notes_html" VERSION="$VERSION" BUILD="$BUILD" \
    PUBDATE="$(LC_ALL=C date -u "+%a, %d %b %Y %H:%M:%S +0000")" \
    REPO="$REPO" TAG="$TAG" DMG_NAME="$(basename "$DMG")" SIG="$sig" \
    python3 - <<'PY'
import os
from pathlib import Path
repo, tag, dmg, sig = os.environ["REPO"], os.environ["TAG"], os.environ["DMG_NAME"], os.environ["SIG"]
xml = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Dear</title>
    <item>
      <title>Dear {os.environ["VERSION"]}</title>
      <pubDate>{os.environ["PUBDATE"]}</pubDate>
      <sparkle:version>{os.environ["BUILD"]}</sparkle:version>
      <sparkle:shortVersionString>{os.environ["VERSION"]}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>15.0</sparkle:minimumSystemVersion>
      <description><![CDATA[{os.environ["NOTES_HTML"]}]]></description>
      <enclosure url="https://github.com/{repo}/releases/download/{tag}/{dmg}" {sig} type="application/octet-stream"/>
    </item>
  </channel>
</rss>
"""
Path(os.environ["APPCAST"]).write_text(xml)
PY
  log "wrote $OUT/appcast.xml"
else
  log "SPARKLE_ED_PRIVATE_KEY not set: no appcast (installed copies won't see this release as an update)"
fi
