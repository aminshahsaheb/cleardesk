#!/bin/bash
# ClearDesk installer: downloads a release, verifies its checksum and installs it.
#
#   curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/install.sh | bash
#
# To install a specific version:   CLEARDESK_VERSION=v1.1.0 bash install.sh
set -euo pipefail

REPO="aminshahsaheb/cleardesk"
APP="ClearDesk"
TAG="${CLEARDESK_VERSION:-}"

if [ "$(uname)" != "Darwin" ]; then
  echo "ClearDesk is for macOS only." >&2
  exit 1
fi

MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if [ "$MAJOR" -lt 13 ]; then
  echo "ClearDesk needs macOS 13 or newer (this Mac runs $(sw_vers -productVersion))." >&2
  exit 1
fi

if [ -n "$TAG" ]; then
  BASE="https://github.com/$REPO/releases/download/$TAG"
else
  BASE="https://github.com/$REPO/releases/latest/download"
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

echo "==> Downloading ${TAG:-the latest} $APP"
if ! curl -fL --progress-bar -o "$TMP/$APP.zip" "$BASE/$APP.zip"; then
  echo "Download failed. Check your connection, or that the release exists:" >&2
  echo "  https://github.com/$REPO/releases" >&2
  exit 1
fi

if curl -fsSL -o "$TMP/$APP.zip.sha256" "$BASE/$APP.zip.sha256"; then
  if (cd "$TMP" && shasum -a 256 -c "$APP.zip.sha256" >/dev/null 2>&1); then
    echo "==> Checksum verified"
  else
    echo "The download does not match its checksum. Aborting." >&2
    exit 1
  fi
else
  echo "==> No checksum published for this release; skipping verification"
fi

echo "==> Unpacking"
ditto -x -k "$TMP/$APP.zip" "$TMP/out"
if [ ! -d "$TMP/out/$APP.app" ]; then
  echo "The download doesn't contain $APP.app. Aborting." >&2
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
echo "A glass button appears at the bottom-right of your screen. Right-click it for options."
echo "Shortcut: Control-Option-Command-D."
