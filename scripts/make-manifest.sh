#!/bin/bash
# Writes build/latest.json, the file installed copies read to find out about a new release.
# Run scripts/build.sh first.
#
# Usage:  bash scripts/make-manifest.sh <tag> <owner/repo>     e.g.  bash scripts/make-manifest.sh v1.1.0 aminshahsaheb/cleardesk
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

TAG="${1:?usage: make-manifest.sh <tag> <owner/repo>}"
REPO="${2:?usage: make-manifest.sh <tag> <owner/repo>}"
VERSION="${TAG#v}"
ZIP="build/ClearDesk.zip"

if [ ! -f "$ZIP" ]; then
  echo "$ZIP not found. Run scripts/build.sh first." >&2
  exit 1
fi

MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"
SHA="$(shasum -a 256 "$ZIP" | cut -d' ' -f1)"

cat > build/latest.json <<JSON
{
  "version": "$VERSION",
  "url": "https://github.com/$REPO/releases/download/$TAG/ClearDesk.zip",
  "sha256": "$SHA",
  "minimumSystemVersion": "$MIN_MACOS"
}
JSON

echo "Wrote build/latest.json"
cat build/latest.json
