"""macOS integration: privacy permissions and System Settings shortcuts.

Everything degrades to "unknown" (``None``) on other platforms or if PyObjC is missing.
"""
from __future__ import annotations

import subprocess
import sys

ACCESSIBILITY_URL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
INPUT_MONITORING_URL = "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"


def is_macos() -> bool:
    return sys.platform == "darwin"


def accessibility_trusted(prompt: bool = False) -> bool | None:
    """True if this process may post keyboard events (needed to send shortcuts to Resolve).

    With ``prompt=True`` macOS shows its standard "wants to control this computer" dialog.
    Returns None when the state cannot be determined.
    """
    if not is_macos():
        return None
    try:
        from ApplicationServices import AXIsProcessTrustedWithOptions, kAXTrustedCheckOptionPrompt
        return bool(AXIsProcessTrustedWithOptions({kAXTrustedCheckOptionPrompt: bool(prompt)}))
    except Exception:  # noqa: BLE001 - PyObjC missing or API changed
        return None


def open_settings(url: str) -> None:
    if is_macos():
        subprocess.Popen(["open", url])
