#!/bin/bash
# ClearDesk uninstaller — removes the app and brings your desktop icons back.
#
#   curl -fsSL https://raw.githubusercontent.com/aminshahsaheb/cleardesk/main/uninstall.sh | bash
#
set -uo pipefail

APP="ClearDesk"

pkill -x "$APP" 2>/dev/null || true

# Make sure the desktop icons are visible again.
defaults write com.apple.finder CreateDesktop -bool true
killall Finder 2>/dev/null || true

for DIR in /Applications "$HOME/Applications"; do
  rm -rf "$DIR/$APP.app" 2>/dev/null || true
done
defaults delete io.github.aminshahsaheb.cleardesk 2>/dev/null || true

echo "ClearDesk removed and desktop icons restored."
echo "If you had turned on \"Launch at Login\", also remove ClearDesk from System Settings > General > Login Items."
