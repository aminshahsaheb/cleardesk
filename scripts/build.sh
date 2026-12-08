#!/bin/bash
# Builds ClearDesk.app (universal: Apple Silicon + Intel) into ./build and zips it.
#
# Usage:  bash scripts/build.sh [version]     e.g.  bash scripts/build.sh 1.2.0   (a leading "v" is ignored)
# Env:    ARCHS="arm64"   build for one architecture only (faster for local testing)
set -euo pipefail

cd "$(dirname "$0")/.." || exit 1

APP_NAME="ClearDesk"
VERSION="${1:-0.0.0-dev}"
VERSION="${VERSION#v}"
ARCHS="${ARCHS:-arm64 x86_64}"
BUILD="build"
APP="$BUILD/$APP_NAME.app"

# One source of truth for the minimum macOS version: Resources/Info.plist.
MIN_MACOS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' Resources/Info.plist)"

echo "==> Building $APP_NAME $VERSION  ($ARCHS, macOS $MIN_MACOS+)"
rm -rf "$BUILD"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

read -r -a ARCH_LIST <<< "$ARCHS"
BINARIES=()
for ARCH in "${ARCH_LIST[@]}"; do
  echo "    compiling for $ARCH"
  swiftc -O -swift-version 5 \
    -module-name "$APP_NAME" \
    -target "$ARCH-apple-macos$MIN_MACOS" \
    Sources/*/*.swift \
    -o "$BUILD/$APP_NAME-$ARCH"
  BINARIES+=("$BUILD/$APP_NAME-$ARCH")
done

if [ "${#BINARIES[@]}" -gt 1 ]; then
  lipo -create "${BINARIES[@]}" -output "$APP/Contents/MacOS/$APP_NAME"
else
  cp "${BINARIES[0]}" "$APP/Contents/MacOS/$APP_NAME"
fi
rm -f "${BINARIES[@]}"

echo "==> Packaging"
sed "s/__VERSION__/$VERSION/g" Resources/Info.plist > "$APP/Contents/Info.plist"
plutil -lint "$APP/Contents/Info.plist"
bash scripts/make-icns.sh assets/icon-1024.png "$APP/Contents/Resources/AppIcon.icns"

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

echo "==> Zipping"
(
  cd "$BUILD" || exit 1
  ditto -c -k --keepParent "$APP_NAME.app" "$APP_NAME.zip"
  shasum -a 256 "$APP_NAME.zip" > "$APP_NAME.zip.sha256"
)

echo "==> Done: $APP  (archs: $(lipo -archs "$APP/Contents/MacOS/$APP_NAME"))"
