#!/usr/bin/env bash
set -euo pipefail

# Run from any directory; all paths are relative to this package.
PACKAGE_DIR="$(
  CDPATH= cd -- "$(dirname -- "$0")/.." && pwd
)"
cd "$PACKAGE_DIR"

CONFIGURATION=${1:-release}
BUILD_DIR=".build/$CONFIGURATION"
APP_BUNDLE="$BUILD_DIR/SpinloopDesktop.app"
CONTENTS="$APP_BUNDLE/Contents"
RESOURCES="Sources/SpinloopDesktopApp/Resources"

swift build -c "$CONFIGURATION"
rm -rf "$APP_BUNDLE"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BUILD_DIR/SpinloopDesktop" "$CONTENTS/MacOS/SpinloopDesktop"
cp "$RESOURCES/Info.plist" "$CONTENTS/Info.plist"
cp "$RESOURCES/SpinloopIcon.icns" "$CONTENTS/Resources/SpinloopIcon.icns"
printf 'APPL????' > "$CONTENTS/PkgInfo"

printf 'Built %s\n' "$APP_BUNDLE"
