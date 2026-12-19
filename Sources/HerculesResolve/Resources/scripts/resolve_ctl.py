#!/usr/bin/env python3
"""Optional DaVinci Resolve Studio clip transform subprocess.
Reads JSON lines on stdin and applies Pan/Tilt/Rotation/Opacity/Zoom with soft takeover & smoothing.
"""
import json
import math
import os
import select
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

TICK = 1 / 30
ITEM_REFRESH = 0.3
DEFAULTS = {"Opacity": 100.0}


def emit(d):
    print(json.dumps(d), flush=True)


try:
    import DaVinciResolveScript as dvr  # type: ignore
except Exception as e:
    emit({"error": f"Resolve scripting module not found: {e}"})
    sys.exit(1)

resolve = None


def current_item():
    global resolve
    if resolve is None:
        resolve = dvr.scriptapp("Resolve")
    if not resolve:
        raise RuntimeError("Resolve not reachable (needs Resolve Studio + External scripting = Local)")
    proj = resolve.GetProjectManager().GetCurrentProject()
    tl = proj.GetCurrentTimeline() if proj else None
    return tl.GetCurrentVideoItem() if tl else None


def item_key(item):
    try:
        return item.GetUniqueId()
    except Exception:
        return f"{item.GetName()}@{item.GetStart()}"


def read(item, prop):
    v = item.GetProperty(prop)
    try:
        return float(v)
    except (TypeError, ValueError):
        return DEFAULTS.get(prop, 0.0)


buf = b""
targets, engaged, last_knob, applied, warned = {}, {}, {}, {}, set()
zoom_left, zoom_smooth, zoom_cur = 0.0, 0.35, None
item, item_id, item_t = None, None, 0.0

while True:
    busy = bool(targets) or abs(zoom_left) > 1e-4
    ready, _, _ = select.select([0], [], [], TICK if busy else 1.0)
    if ready:
        chunk = os.read(0, 65536)
        if not chunk:
            break
        buf += chunk
        *lines, buf = buf.split(b"\n")
        for ln in lines:
            try:
                m = json.loads(ln)
            except Exception:
                continue
            if m.get("op") == "set":
                targets[m["cid"]] = m
            elif m.get("op") == "zoom":
                zoom_left += math.log(max(1e-6, float(m.get("factor", 1.0))))
                zoom_smooth = float(m.get("smooth", 0.35))
    if not targets and abs(zoom_left) <= 1e-4:
        continue

    try:
        now = time.monotonic()
        if item is None or now - item_t > ITEM_REFRESH:
            new_item, item_t = current_item(), now
            nid = item_key(new_item) if new_item else None
            if nid != item_id:
                engaged.clear()
                last_knob.clear()
                applied.clear()
                warned.clear()
                zoom_cur = None
                item_id = nid
            item = new_item
        if item is None:
            targets.clear()
            zoom_left = 0.0
            continue

        for cid, t in list(targets.items()):
            prop, target = t["prop"], float(t["value"])
            smooth = float(t.get("smooth", 0.35))
            span = float(t.get("range", 1.0)) or 1.0
            if not engaged.get(cid):
                cur = read(item, prop)
                if t.get("pickup", True):
                    prev = last_knob.get(cid)
                    last_knob[cid] = target
                    crossed = prev is not None and (prev - cur) * (target - cur) <= 0
                    if abs(target - cur) > 0.03 * span and not crossed:
                        if cid not in warned:
                            warned.add(cid)
                            emit({"info": f"{prop}: turn knob {'left' if target > cur else 'right'} "
                                          f"to {round(cur, 1)} to take over"})
                        del targets[cid]
                        continue
                engaged[cid] = True
                applied[prop] = cur
            cur = applied.get(prop)
            if cur is None:
                cur = read(item, prop)
            if smooth >= 0.999 or abs(target - cur) < max(1e-3, 0.002 * span):
                new = target
            else:
                new = cur + (target - cur) * smooth
            item.SetProperty(prop, new)
            applied[prop] = new
            if new == target:
                del targets[cid]

        if abs(zoom_left) > 1e-4:
            if zoom_cur is None:
                zoom_cur = read(item, "ZoomX") or 1.0
            step = zoom_left if zoom_smooth >= 0.999 or abs(zoom_left) < 0.002 else zoom_left * zoom_smooth
            zoom_left -= step
            zoom_cur = min(10.0, max(0.05, zoom_cur * math.exp(step)))
            item.SetProperty("ZoomX", zoom_cur)
            item.SetProperty("ZoomY", zoom_cur)
        if abs(zoom_left) <= 1e-4:
            zoom_left, zoom_cur = 0.0, None
    except Exception as e:
        resolve, item = None, None
        targets.clear()
        zoom_left = 0.0
        emit({"error": str(e)})
