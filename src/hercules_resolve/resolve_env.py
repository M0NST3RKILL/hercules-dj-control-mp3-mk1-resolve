"""Locate DaVinci Resolve's Python scripting API (no Qt imports).

Used by the helper processes ``resolve_probe`` and ``resolve_ctl``. Every location can
be overridden with environment variables:

* ``RESOLVE_SCRIPT_API`` / ``RESOLVE_SCRIPT_LIB`` - the standard Blackmagic variables
* ``HERCULES_RESOLVE_SUPPORT`` - Resolve's "Application Support" folder
* ``HERCULES_RESOLVE_APP`` - the DaVinci Resolve.app bundle
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

DEFAULT_SUPPORT = "/Library/Application Support/Blackmagic Design/DaVinci Resolve"
DEFAULT_APP = "/Applications/DaVinci Resolve/DaVinci Resolve.app"
LIB_RELATIVE = "Contents/Libraries/Fusion/fusionscript.so"


def configure() -> dict[str, str]:
    """Set the environment Resolve's scripting module expects and extend sys.path.

    Returns the values that were configured.
    """
    support = os.environ.get("HERCULES_RESOLVE_SUPPORT", DEFAULT_SUPPORT)
    app = os.environ.get("HERCULES_RESOLVE_APP", DEFAULT_APP)
    api = f"{support}/Developer/Scripting"
    os.environ.setdefault("RESOLVE_SCRIPT_API", api)
    os.environ.setdefault("RESOLVE_SCRIPT_LIB", f"{app}/{LIB_RELATIVE}")
    modules = str(Path(os.environ["RESOLVE_SCRIPT_API"]) / "Modules")
    if modules not in sys.path:
        sys.path.append(modules)
    return {"api": os.environ["RESOLVE_SCRIPT_API"], "lib": os.environ["RESOLVE_SCRIPT_LIB"]}


def resolve_installed() -> bool:
    """True if the scripting library of a DaVinci Resolve install can be found."""
    cfg = configure()
    return Path(cfg["lib"]).exists()
