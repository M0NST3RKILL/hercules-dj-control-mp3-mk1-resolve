#!/usr/bin/env python3
"""Optional DaVinci Resolve Studio probe subprocess.
Prints one JSON line every 2s: {"tracks": <int|null>, "page": "<str>"} or {"error": "<str>"}.
"""
import json
import os
import sys
import time

SUPPORT = os.environ.get(
    "HERCULES_RESOLVE_SUPPORT",
    "/Library/Application Support/Blackmagic Design/DaVinci Resolve",
)
APP = os.environ.get(
    "HERCULES_RESOLVE_APP",
    "/Applications/DaVinci Resolve/DaVinci Resolve.app",
)
os.environ.setdefault("RESOLVE_SCRIPT_API", SUPPORT + "/Developer/Scripting")
os.environ.setdefault("RESOLVE_SCRIPT_LIB", APP + "/Contents/Libraries/Fusion/fusionscript.so")
sys.path.append(os.environ["RESOLVE_SCRIPT_API"] + "/Modules")


def emit(d):
    print(json.dumps(d), flush=True)


try:
    import DaVinciResolveScript as dvr  # type: ignore
except Exception as e:
    emit({"error": f"Resolve scripting module not found: {e}"})
    sys.exit(1)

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
    except Exception as e:
        resolve = None
        emit({"error": str(e)})
    time.sleep(2.0)
