#!/usr/bin/env bash
# Captures the Mac, iPhone, and web apps showing shared/demo-library, in light and dark,
# into site/src/assets/screenshots/ for the marketing site.
#
# Local only: it builds a Debug app under a separate bundle id with no iCloud entitlement,
# so it never opens your real library. The Mac capture needs Screen Recording permission
# for the app running this script (Terminal, for example).
#
# The Mac shot uses the styled Markdown source view; the rendered view is a web view that an
# unsigned Debug build leaves blank.
#
# Usage: scripts/screenshots.sh [mac] [iphone] [web]   (default: all three)
# Env: SCREENSHOT_DIR, DEMO_BUNDLE_ID, SIM_DEVICE, WEB_PORT
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${SCREENSHOT_DIR:-$ROOT/site/src/assets/screenshots}"
DEMO_BUNDLE_ID="${DEMO_BUNDLE_ID:-com.levensailor.dear.demo}"
SIM_DEVICE="${SIM_DEVICE:-iPhone 17}"
WEB_PORT="${WEB_PORT:-4180}"
SCHEMES=(light dark)
WORK="$(mktemp -d "${TMPDIR:-/tmp}/dear-shots.XXXXXX")"
DERIVED="$WORK/DerivedData"
TARGETS=("$@")
[ ${#TARGETS[@]} -eq 0 ] && TARGETS=(mac iphone web)
mkdir -p "$OUT"

log() { echo "==> $*"; }
wants() { local t; for t in "${TARGETS[@]}"; do [ "$t" = "$1" ] && return 0; done; return 1; }

# seed <folder>: copies the demo notes with their dates and pins.
seed() {
  python3 - "$ROOT/shared/demo-library" "$1" <<'PY'
import json, os, shutil, sys
from datetime import datetime
src, dest = sys.argv[1], sys.argv[2]
shutil.rmtree(dest, ignore_errors=True)
manifest = json.load(open(os.path.join(src, "library.json")))
for entry in manifest["notes"]:
    target = os.path.join(dest, entry["path"])
    os.makedirs(os.path.dirname(target), exist_ok=True)
    shutil.copyfile(os.path.join(src, entry["path"]), target)
    stamp = datetime.fromisoformat(entry["modified"].replace("Z", "+00:00")).timestamp()
    os.utime(target, (stamp, stamp))
pins = sorted(entry["path"] for entry in manifest["notes"] if entry["pinned"])
json.dump({"pinned": pins}, open(os.path.join(dest, "_dear.json"), "w"), indent=2)
PY
}

prepare_project() {
  [ -d "$ROOT/Vendor/Sparkle/Sparkle.framework" ] || "$ROOT/scripts/fetch-sparkle.sh"
  (cd "$ROOT" && xcodegen generate >/dev/null)
}

capture_mac() {
  log "building the Mac app (Debug, $DEMO_BUNDLE_ID)"
  xcodebuild -project "$ROOT/Dear.xcodeproj" -scheme Dear -configuration Debug \
    -destination 'platform=macOS' -derivedDataPath "$DERIVED/mac" \
    PRODUCT_BUNDLE_IDENTIFIER="$DEMO_BUNDLE_ID" CODE_SIGNING_ALLOWED=NO build -quiet
  local app="$DERIVED/mac/Build/Products/Debug/Dear.app"
  codesign --force --deep --sign - "$app"
  local finder="$WORK/window-id.swift"
  cat > "$finder" <<'SWIFT'
import CoreGraphics
let pid = Int32(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
func area(_ w: [String: Any]) -> Double {
    guard let b = w[kCGWindowBounds as String] as? [String: Double] else { return 0 }
    return b["Width", default: 0] * b["Height", default: 0]
}
let mine = windows.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
if let id = mine.max(by: { area($0) < area($1) })?[kCGWindowNumber as String] { print(id) }
SWIFT
  for scheme in "${SCHEMES[@]}"; do
    local library="$WORK/mac-$scheme/Library"
    seed "$library"
    log "Mac, $scheme"
    DEAR_DEMO_LIBRARY="$library" "$app/Contents/MacOS/Dear" \
      -themeID "dear-$scheme" -dear.cloudAppearanceOwner demo -renderMarkdown NO -ApplePersistenceIgnoreState YES >/dev/null 2>&1 &
    local pid=$!
    local id=""
    for _ in $(seq 1 30); do
      sleep 1
      id="$(swift "$finder" "$pid" 2>/dev/null || true)"
      [ -n "$id" ] && break
    done
    [ -n "$id" ] || { kill "$pid"; echo "no Mac window appeared" >&2; exit 1; }
    sleep 5
    if ! screencapture -o -x -l "$id" "$OUT/mac-$scheme.png"; then
      kill "$pid"
      echo "screencapture failed: allow Screen Recording for the app running this script" >&2
      echo "(System Settings > Privacy & Security > Screen & System Audio Recording), then run it again." >&2
      exit 1
    fi
    kill "$pid"
    wait "$pid" 2>/dev/null || true
  done
}

capture_iphone() {
  local udid
  udid="$(xcrun simctl list devices available -j | python3 -c "
import json, sys
name = sys.argv[1]
devices = [d for runtime in json.load(sys.stdin)['devices'].values() for d in runtime if d['name'] == name and d['isAvailable']]
print(devices[0]['udid'] if devices else '')
" "$SIM_DEVICE")"
  [ -n "$udid" ] || { echo "no available simulator named $SIM_DEVICE" >&2; exit 1; }
  log "building the iPhone app (Debug, $SIM_DEVICE)"
  xcodebuild -project "$ROOT/Dear.xcodeproj" -scheme Dear -configuration Debug \
    -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$DERIVED/ios" \
    PRODUCT_BUNDLE_IDENTIFIER="$DEMO_BUNDLE_ID" CODE_SIGNING_ALLOWED=NO build -quiet
  local app="$DERIVED/ios/Build/Products/Debug-iphonesimulator/Dear.app"
  xcrun simctl boot "$udid" 2>/dev/null || true
  xcrun simctl bootstatus "$udid" -b >/dev/null
  xcrun simctl install "$udid" "$app"
  xcrun simctl status_bar "$udid" override --time "9:41" --dataNetwork wifi --wifiMode active --wifiBars 3 \
    --cellularMode active --cellularBars 4 --batteryState charged --batteryLevel 100
  local data
  data="$(xcrun simctl get_app_container "$udid" "$DEMO_BUNDLE_ID" data)"
  for scheme in "${SCHEMES[@]}"; do
    local library="$data/Documents/DemoLibrary-$scheme"
    seed "$library"
    log "iPhone, $scheme"
    xcrun simctl ui "$udid" appearance "$scheme"
    xcrun simctl terminate "$udid" "$DEMO_BUNDLE_ID" 2>/dev/null || true
    SIMCTL_CHILD_DEAR_DEMO_LIBRARY="$library" SIMCTL_CHILD_DEAR_DEMO_OPEN="${IPHONE_DEMO_OPEN:-none}" \
      xcrun simctl launch "$udid" "$DEMO_BUNDLE_ID" -themeID "dear-$scheme" -dear.cloudAppearanceOwner demo >/dev/null
    sleep 6
    xcrun simctl io "$udid" screenshot --type=png --mask=alpha "$OUT/iphone-$scheme.png" >/dev/null
  done
  xcrun simctl terminate "$udid" "$DEMO_BUNDLE_ID" 2>/dev/null || true
  xcrun simctl status_bar "$udid" clear
}

capture_web() {
  log "web, light and dark"
  (cd "$ROOT/web" && [ -d node_modules ] || npm ci)
  (cd "$ROOT/web" && VITE_CLOUDKIT_API_TOKEN= npx vite --host 127.0.0.1 --port "$WEB_PORT" --strictPort >"$WORK/vite.log" 2>&1) &
  local server=$!
  trap 'kill $server 2>/dev/null || true' RETURN
  for _ in $(seq 1 30); do curl -fs "http://127.0.0.1:$WEB_PORT/" >/dev/null && break; sleep 1; done
  (cd "$ROOT/web" && node "$ROOT/scripts/screenshots-web.mjs" "http://127.0.0.1:$WEB_PORT" "$OUT")
}

if wants mac || wants iphone; then prepare_project; fi
wants mac && capture_mac
wants iphone && capture_iphone
wants web && capture_web
rm -rf "$WORK"
log "screenshots are in $OUT"
