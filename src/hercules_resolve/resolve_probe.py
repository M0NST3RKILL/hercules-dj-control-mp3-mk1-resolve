"""Resolve probe - runs as its OWN process (``python -m hercules_resolve.resolve_probe``).

Talks to DaVinci Resolve's scripting API and prints one JSON line every couple of
seconds. Resolve can stall these calls while it is playing back; keeping them in a
separate process means a stalled call can never freeze the controller or the GUI.

Output lines: ``{"tracks": <audio track count or null>, "page": "<page>"}`` or
``{"error": "<message>"}``.
"""
from __future__ import annotations

import json
import sys
import time

from . import resolve_env

POLL_SECONDS = 2.0


def emit(d: dict) -> None:
    print(json.dumps(d), flush=True)


def main() -> int:
    resolve_env.configure()
    try:
        import DaVinciResolveScript as dvr  # type: ignore
    except Exception as e:  # noqa: BLE001 - report anything to the parent
        emit({"error": f"Resolve scripting module not found: {e}"})
        return 1

    resolve = None
    while True:
        try:
            if resolve is None:
                resolve = dvr.scriptapp("Resolve")
            if not resolve:
                raise RuntimeError("Resolve not reachable (needs Studio + External scripting = Local)")
            proj = resolve.GetProjectManager().GetCurrentProject()
            tl = proj.GetCurrentTimeline() if proj else None
            emit({
                "tracks": int(tl.GetTrackCount("audio")) if tl else None,
                "page": resolve.GetCurrentPage(),
            })
        except Exception as e:  # noqa: BLE001
            resolve = None
            emit({"error": str(e)})
        time.sleep(POLL_SECONDS)


if __name__ == "__main__":
    sys.exit(main())
