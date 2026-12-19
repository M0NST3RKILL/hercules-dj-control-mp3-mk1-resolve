#!/bin/bash
# Build Universal (arm64 + x86_64) dist/Hercules Resolve.app (and optionally a .dmg or install to /Applications).
# Usage:
#   ./packaging/build_app.sh [--dmg] [--install]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Hercules Resolve"
DIST="$ROOT/dist"
APP="$DIST/${APP_NAME}.app"
VERSION="2.0.0"

MAKE_DMG=0
INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --dmg) MAKE_DMG=1 ;;
        --install) INSTALL=1 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

echo "Building Universal ${APP_NAME}.app v${VERSION} (arm64 + x86_64)..."
cd "$ROOT"
swift build -c release --arch arm64 --arch x86_64

BIN="$ROOT/.build/apple/Products/Release/HerculesResolve"
if [ ! -x "$BIN" ]; then
    BIN="$(swift build -c release --show-bin-path)/HerculesResolve"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$ROOT/packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/packaging/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$BIN" "$APP/Contents/MacOS/HerculesResolve"
chmod +x "$APP/Contents/MacOS/HerculesResolve"

# Bundle resources directly into Contents/Resources so Bundle.main finds them cleanly
cp "$ROOT/Sources/HerculesResolve/Resources/controller.jpg" "$APP/Contents/Resources/"
cp "$ROOT/Sources/HerculesResolve/Resources/icon.png" "$APP/Contents/Resources/"
cp "$ROOT/Sources/HerculesResolve/Resources/profiles.default.json" "$APP/Contents/Resources/"
cp -R "$ROOT/Sources/HerculesResolve/Resources/scripts" "$APP/Contents/Resources/scripts"

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi

echo "Built: $APP ($(du -sh "$APP" | awk '{print $1}'))"
file "$APP/Contents/MacOS/HerculesResolve"

if [ "$MAKE_DMG" -eq 1 ]; then
    DMG="$DIST/Hercules-Resolve-${VERSION}-macOS-Universal.dmg"
    STAGE="$(mktemp -d)"
    trap 'rm -rf "$STAGE"' EXIT
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    rm -f "$DMG"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
    echo "Built DMG: $DMG ($(du -sh "$DMG" | awk '{print $1}'))"
fi

if [ "$INSTALL" -eq 1 ]; then
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "$APP" "/Applications/${APP_NAME}.app"
    echo "Installed: /Applications/${APP_NAME}.app"
fi
