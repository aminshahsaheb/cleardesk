#!/bin/bash
# Prints the CHANGELOG.md section of one version, for use as GitHub release notes.
#
# Usage:  bash scripts/release-notes.sh <version>     e.g.  bash scripts/release-notes.sh 1.1.0
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

VERSION="${1:?usage: release-notes.sh <version>}"
VERSION="${VERSION#v}"

NOTES="$(awk -v ver="$VERSION" '
  index($0, "## [" ver "]") == 1 { found = 1; next }
  found && /^## \[/ { exit }
  found { print }
' CHANGELOG.md)"

if [ -z "$(echo "$NOTES" | tr -d '[:space:]')" ]; then
  echo "CHANGELOG.md has no notes for version $VERSION." >&2
  exit 1
fi

echo "$NOTES"
