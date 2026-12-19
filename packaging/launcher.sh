#!/bin/bash
# Hercules Resolve macOS app launcher.
# Finds Python >= 3.10, sets up a private environment once per app version, then launches the app.
set -uo pipefail

RES="$(cd "$(dirname "$0")/../Resources" && pwd)"
PKG_DIR="$RES/pkg"
DATA="$HOME/Library/Application Support/HerculesResolve"
LOG="$DATA/launch.log"
mkdir -p "$DATA"
export HERCULES_DATA_DIR="$DATA"

dialog() {
    /usr/bin/osascript -e "display dialog \"$1\" with title \"Hercules Resolve\" buttons {\"OK\"} default button 1 ${2:-}" >/dev/null 2>&1
}

PY=""
for c in \
    /opt/homebrew/bin/python3.12 \
    /opt/homebrew/bin/python3.11 \
    /opt/homebrew/bin/python3 \
    /usr/local/bin/python3 \
    /Library/Frameworks/Python.framework/Versions/Current/bin/python3 \
    /usr/bin/python3
do
    if [ -x "$c" ] && "$c" -c 'import sys; sys.exit(0 if (3, 10) <= sys.version_info < (3, 14) else 1)' >/dev/null 2>&1; then
        PY="$c"
        break
    fi
done

# Fallback: accept any Python >= 3.10 if none in the preferred range matched.
if [ -z "$PY" ]; then
    for c in /opt/homebrew/bin/python3 /usr/local/bin/python3 /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/bin/python3; do
        if [ -x "$c" ] && "$c" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 10) else 1)' >/dev/null 2>&1; then
            PY="$c"
            break
        fi
    done
fi

if [ -z "$PY" ]; then
    dialog "Python 3.10+ was not found. Install it with Homebrew (brew install python@3.12) or from python.org/downloads, then open this app again."
    exit 1
fi

APP_VER="$(cat "$RES/VERSION" 2>/dev/null || echo "dev")"
VENV="$DATA/venv"
STAMP="$DATA/.deps_ok_${APP_VER}"

if [ ! -x "$VENV/bin/python" ] || [ ! -f "$STAMP" ]; then
    dialog "First launch (v${APP_VER}): Hercules Resolve is installing its components. This takes a minute or two, and the app opens by itself when it is ready." "giving up after 8"
    rm -rf "$VENV" "$DATA"/.deps_ok*
    {
        echo "=== Setup $(date) using $PY ==="
        "$PY" -m venv "$VENV" &&
        "$VENV/bin/python" -m pip install --upgrade pip &&
        "$VENV/bin/python" -m pip install "$PKG_DIR"
    } >> "$LOG" 2>&1
    if [ $? -ne 0 ]; then
        dialog "Setup failed. Details are in: $LOG"
        exit 1
    fi
    touch "$STAMP"
fi

exec "$VENV/bin/python" -m hercules_resolve >> "$LOG" 2>&1
