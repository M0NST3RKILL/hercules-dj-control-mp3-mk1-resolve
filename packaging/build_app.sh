#!/bin/bash
# Build dist/Hercules Resolve.app (and optionally a .dmg or install to /Applications).
# Usage:
#   ./packaging/build_app.sh [--dmg] [--install]
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Hercules Resolve"
DIST="$ROOT/dist"
APP="$DIST/${APP_NAME}.app"
VERSION="$(python3 -c 'import tomllib, pathlib; print(tomllib.loads(pathlib.Path("'"$ROOT"'/pyproject.toml").read_text())["project"]["version"])')"

MAKE_DMG=0
INSTALL=0
for arg in "$@"; do
    case "$arg" in
        --dmg) MAKE_DMG=1 ;;
        --install) INSTALL=1 ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

echo "Building ${APP_NAME}.app v${VERSION}..."
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/pkg"

cp "$ROOT/packaging/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/packaging/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
cp "$ROOT/packaging/launcher.sh" "$APP/Contents/MacOS/HerculesResolve"
chmod +x "$APP/Contents/MacOS/HerculesResolve"
printf '%s\n' "$VERSION" > "$APP/Contents/Resources/VERSION"

# Bundle the clean Python package so the launcher can pip-install it on first run.
cp "$ROOT/pyproject.toml" "$ROOT/README.md" "$ROOT/LICENSE" "$APP/Contents/Resources/pkg/"
cp -R "$ROOT/src" "$APP/Contents/Resources/pkg/src"
find "$APP/Contents/Resources/pkg" -name "__pycache__" -prune -exec rm -rf {} +
find "$APP/Contents/Resources/pkg" -name ".DS_Store" -delete

if command -v codesign >/dev/null 2>&1; then
    codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
fi

echo "Built: $APP"

if [ "$MAKE_DMG" -eq 1 ]; then
    DMG="$DIST/Hercules-Resolve-${VERSION}-macOS.dmg"
    STAGE="$(mktemp -d)"
    trap 'rm -rf "$STAGE"' EXIT
    cp -R "$APP" "$STAGE/"
    ln -s /Applications "$STAGE/Applications"
    rm -f "$DMG"
    hdiutil create -volname "$APP_NAME" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
    echo "Built DMG: $DMG"
fi

if [ "$INSTALL" -eq 1 ]; then
    rm -rf "/Applications/${APP_NAME}.app"
    cp -R "$APP" "/Applications/${APP_NAME}.app"
    echo "Installed: /Applications/${APP_NAME}.app"
fi
