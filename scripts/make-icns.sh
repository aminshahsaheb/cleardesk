#!/bin/bash
# Turns a 1024x1024 PNG into a macOS .icns file.
# Usage: bash scripts/make-icns.sh assets/icon-1024.png build/AppIcon.icns
set -euo pipefail

SRC="${1:?usage: make-icns.sh <source.png> <output.icns>}"
OUT="${2:?usage: make-icns.sh <source.png> <output.icns>}"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SET="$TMP/AppIcon.iconset"
mkdir -p "$SET"

for SIZE in 16 32 128 256 512; do
  DOUBLE=$((SIZE * 2))
  sips -z "$SIZE" "$SIZE" "$SRC" --out "$SET/icon_${SIZE}x${SIZE}.png" >/dev/null
  sips -z "$DOUBLE" "$DOUBLE" "$SRC" --out "$SET/icon_${SIZE}x${SIZE}@2x.png" >/dev/null
done

iconutil -c icns "$SET" -o "$OUT"
