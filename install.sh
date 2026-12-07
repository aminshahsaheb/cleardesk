#!/bin/bash
# ClearDesk installer — downloads the latest release and installs it.
#
#   curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/install.sh | bash
#
set -euo pipefail

REPO="aminshahsaheb/cleardesk"
APP="ClearDesk"
URL="https://github.com/$REPO/releases/latest/download/$APP.zip"

if [ "$(uname)" != "Darwin" ]; then
  echo "ClearDesk is for macOS only." >&2
  exit 1
fi

# /Applications if we may write there (admin users), otherwise ~/Applications.
if [ -w /Applications ]; then
  DEST_DIR="/Applications"
else
  DEST_DIR="$HOME/Applications"
  mkdir -p "$DEST_DIR"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "==> Downloading the latest $APP"
curl -fL --progress-bar -o "$TMP/$APP.zip" "$URL"

echo "==> Unpacking"
ditto -x -k "$TMP/$APP.zip" "$TMP/out"
if [ ! -d "$TMP/out/$APP.app" ]; then
  echo "The download doesn't contain $APP.app — aborting." >&2
  exit 1
fi

echo "==> Installing to $DEST_DIR"
pkill -x "$APP" 2>/dev/null || true
pkill -x DesktopToggle 2>/dev/null || true
for DIR in /Applications "$HOME/Applications"; do
  rm -rf "$DIR/$APP.app" "$DIR/DesktopToggle.app" 2>/dev/null || true
done
ditto "$TMP/out/$APP.app" "$DEST_DIR/$APP.app"
xattr -cr "$DEST_DIR/$APP.app" 2>/dev/null || true

open "$DEST_DIR/$APP.app"
echo ""
echo "Done. ClearDesk is installed in $DEST_DIR and keeps itself up to date."
echo "A round button appears at the bottom-right of your screen. Right-click it for options."
