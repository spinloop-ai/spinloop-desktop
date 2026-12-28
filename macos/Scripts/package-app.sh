#!/usr/bin/env bash
set -euo pipefail

# Run from any directory; all paths are relative to this package.
PACKAGE_DIR="$(
  CDPATH= cd -- "$(dirname -- "$0")/.." && pwd
)"
cd "$PACKAGE_DIR"

CONFIGURATION=${1:-release}
VERSION=${2:-}
BUILD_DIR=".build/$CONFIGURATION"
APP_BUNDLE="$BUILD_DIR/SpinloopDesktop.app"
CONTENTS="$APP_BUNDLE/Contents"
RESOURCES="Sources/SpinloopDesktopApp/Resources"

swift build -c "$CONFIGURATION"
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BUILD_DIR/SpinloopDesktop" "$CONTENTS/MacOS/SpinloopDesktop"
cp "$RESOURCES/Info.plist" "$CONTENTS/Info.plist"
VERSION=${VERSION#v}
if [[ -z "$VERSION" ]]; then
  TAG=$(git -C "$PACKAGE_DIR" describe --tags --exact-match HEAD 2>/dev/null || true)
  VERSION=${TAG#v}
fi
if [[ -z "$VERSION" ]]; then
  VERSION="dev"
fi
plutil -replace CFBundleShortVersionString -string "$VERSION" "$CONTENTS/Info.plist"
cp "$RESOURCES/SpinloopAppIcon.icns" "$CONTENTS/Resources/SpinloopAppIcon.icns"
printf 'APPL????' > "$CONTENTS/PkgInfo"

printf 'Built %s\n' "$APP_BUNDLE"
