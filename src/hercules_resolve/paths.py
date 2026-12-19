"""Filesystem locations used by Hercules Resolve (no Qt imports)."""
from __future__ import annotations

import os
import sys
from pathlib import Path

APP_NAME = "Hercules Resolve"
PACKAGE_DIR = Path(__file__).resolve().parent
DATA_RESOURCES = PACKAGE_DIR / "data"


def resource(name: str) -> Path:
    """Path to a file shipped inside the package (icon, photo, default profile)."""
    return DATA_RESOURCES / name


def data_dir() -> Path:
    """Per-user, writable directory (profiles, logs). Created on demand.

    Override with the HERCULES_DATA_DIR environment variable.
    """
    override = os.environ.get("HERCULES_DATA_DIR")
    if override:
        base = Path(override).expanduser()
    elif sys.platform == "darwin":
        base = Path.home() / "Library" / "Application Support" / "HerculesResolve"
    else:
        xdg = os.environ.get("XDG_DATA_HOME")
        base = (Path(xdg) if xdg else Path.home() / ".local" / "share") / "hercules-resolve"
    base.mkdir(parents=True, exist_ok=True)
    return base


def profiles_path() -> Path:
    return data_dir() / "profiles.json"


def defaults_path() -> Path:
    return resource("profiles.default.json")


def log_path() -> Path:
    return data_dir() / "hercules-resolve.log"
