#!/bin/bash
# Downloads Sparkle (auto update) into Vendor/Sparkle once, verified against a pinned SHA-256.
# A direct download is much faster and more reliable than a Swift package checkout of Sparkle's repository.
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION=2.10.1
SHA256=1a856d2a9edb8e628de88121d7be04cf0e2167f8641650b78fca00b14244cf27
DEST=Vendor/Sparkle
if [ -d "$DEST/Sparkle.framework" ] && [ "$(cat "$DEST/VERSION" 2>/dev/null)" = "$VERSION" ]; then exit 0; fi
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
curl -fsSL --retry 3 -m 300 -o "$tmp/sparkle.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$VERSION/Sparkle-$VERSION.tar.xz"
echo "$SHA256  $tmp/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null || { echo "Sparkle download failed its checksum" >&2; exit 1; }
rm -rf "$DEST"; mkdir -p "$DEST"
tar -xJf "$tmp/sparkle.tar.xz" -C "$DEST" Sparkle.framework bin LICENSE
echo "$VERSION" > "$DEST/VERSION"
echo "==> Sparkle $VERSION in $DEST"
