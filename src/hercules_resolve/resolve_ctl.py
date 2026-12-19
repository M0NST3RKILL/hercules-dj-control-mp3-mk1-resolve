"""Clip controller - runs as its OWN process (``python -m hercules_resolve.resolve_ctl``).

Reads JSON lines on stdin and applies them to the clip under the playhead through
Resolve's scripting API::

    {"op": "set", "cid": "eq_high_a", "prop": "Pan", "value": 120.0, "range": 2000,
     "pickup": true, "smooth": 0.35}
    {"op": "zoom", "factor": 1.04, "smooth": 0.35}

* Pickup (soft takeover): a knob that sends absolute positions does nothing until it
  reaches (or crosses) the clip's current value, then it takes over. Pickup is reset
  whenever the playhead lands on a different clip.
* Smoothing: values glide towards the target a fraction at a time instead of jumping.

Resolve can stall scripting calls while it plays back. Being a separate process, a
stall only delays these updates; it can never freeze the controller or the GUI.
"""
from __future__ import annotations

import json
import math
import os
import select
import sys
import time

from . import resolve_env

TICK = 1 / 30           # smoothing / update rate
ITEM_REFRESH = 0.3      # how often to re-check which clip is under the playhead
DEFAULTS = {"Opacity": 100.0}


def emit(d: dict) -> None:
    print(json.dumps(d), flush=True)


class ClipController:
    def __init__(self, dvr) -> None:
        self.dvr = dvr
        self.resolve = None
        self.buf = b""
        self.targets: dict[str, dict] = {}   # cid -> latest knob message waiting to be applied
        self.engaged: dict[str, bool] = {}   # cid -> has this knob picked up the clip's value yet?
        self.last_knob: dict[str, float] = {}  # cid -> previous knob target (to detect crossing)
        self.applied: dict[str, float] = {}  # prop -> value we last wrote
        self.warned: set[str] = set()
        self.zoom_left, self.zoom_smooth, self.zoom_cur = 0.0, 0.35, None   # zoom_left is in log space
        self.item, self.item_id, self.item_t = None, None, 0.0

    # --- Resolve access ---------------------------------------------------- #
    def current_item(self):
        if self.resolve is None:
            self.resolve = self.dvr.scriptapp("Resolve")
        if not self.resolve:
            raise RuntimeError("Resolve not reachable (needs Resolve Studio + External scripting = Local)")
        proj = self.resolve.GetProjectManager().GetCurrentProject()
        tl = proj.GetCurrentTimeline() if proj else None
        return tl.GetCurrentVideoItem() if tl else None

    @staticmethod
    def item_key(item) -> str:
        try:
            return item.GetUniqueId()
        except Exception:  # noqa: BLE001
            return f"{item.GetName()}@{item.GetStart()}"

    @staticmethod
    def read(item, prop: str) -> float:
        v = item.GetProperty(prop)
        try:
            return float(v)
        except (TypeError, ValueError):
            return DEFAULTS.get(prop, 0.0)

    # --- input -------------------------------------------------------------- #
    @property
    def busy(self) -> bool:
        return bool(self.targets) or abs(self.zoom_left) > 1e-4

    def feed(self, chunk: bytes) -> None:
        self.buf += chunk
        *lines, self.buf = self.buf.split(b"\n")
        for ln in lines:
            try:
                m = json.loads(ln)
            except ValueError:
                continue
            if m.get("op") == "set":
                self.targets[m["cid"]] = m
            elif m.get("op") == "zoom":
                self.zoom_left += math.log(max(1e-6, float(m.get("factor", 1.0))))
                self.zoom_smooth = float(m.get("smooth", 0.35))

    # --- one smoothing tick --------------------------------------------------- #
    def step(self) -> None:
        try:
            self._step()
        except Exception as e:  # noqa: BLE001 - Resolve went away / API error
            self.resolve, self.item = None, None
            self.targets.clear()
            self.zoom_left = 0.0
            emit({"error": str(e)})

    def _step(self) -> None:
        now = time.monotonic()
        if self.item is None or now - self.item_t > ITEM_REFRESH:
            new_item, self.item_t = self.current_item(), now
            nid = self.item_key(new_item) if new_item else None
            if nid != self.item_id:                 # different clip: every knob must pick up again
                self.engaged.clear()
                self.last_knob.clear()
                self.applied.clear()
                self.warned.clear()
                self.zoom_cur = None
                self.item_id = nid
            self.item = new_item
        item = self.item
        if item is None:                            # no clip under the playhead
            self.targets.clear()
            self.zoom_left = 0.0
            return

        for cid, t in list(self.targets.items()):
            prop, target = t["prop"], float(t["value"])
            smooth = float(t.get("smooth", 0.35))
            span = float(t.get("range", 1.0)) or 1.0
            if not self.engaged.get(cid):
                cur = self.read(item, prop)
                if t.get("pickup", True):
                    prev = self.last_knob.get(cid)
                    self.last_knob[cid] = target
                    crossed = prev is not None and (prev - cur) * (target - cur) <= 0
                    if abs(target - cur) > 0.03 * span and not crossed:
                        if cid not in self.warned:
                            self.warned.add(cid)
                            emit({"info": f"{prop}: turn the knob {'left' if target > cur else 'right'} "
                                          f"until it reaches the clip's value ({round(cur, 1)}) to take over"})
                        del self.targets[cid]
                        continue
                self.engaged[cid] = True
                self.applied[prop] = cur
            cur = self.applied.get(prop)
            if cur is None:
                cur = self.read(item, prop)
            if smooth >= 0.999 or abs(target - cur) < max(1e-3, 0.002 * span):
                new = target
            else:
                new = cur + (target - cur) * smooth
            item.SetProperty(prop, new)
            self.applied[prop] = new
            if new == target:
                del self.targets[cid]

        if abs(self.zoom_left) > 1e-4:
            if self.zoom_cur is None:
                self.zoom_cur = self.read(item, "ZoomX") or 1.0
            step = (self.zoom_left if self.zoom_smooth >= 0.999 or abs(self.zoom_left) < 0.002
                    else self.zoom_left * self.zoom_smooth)
            self.zoom_left -= step
            self.zoom_cur = min(10.0, max(0.05, self.zoom_cur * math.exp(step)))
            item.SetProperty("ZoomX", self.zoom_cur)
            item.SetProperty("ZoomY", self.zoom_cur)
        if abs(self.zoom_left) <= 1e-4:
            self.zoom_left, self.zoom_cur = 0.0, None


def main() -> int:
    resolve_env.configure()
    try:
        import DaVinciResolveScript as dvr  # type: ignore
    except Exception as e:  # noqa: BLE001
        emit({"error": f"Resolve scripting module not found: {e}"})
        return 1

    ctl = ClipController(dvr)
    while True:
        ready, _, _ = select.select([0], [], [], TICK if ctl.busy else 1.0)
        if ready:
            chunk = os.read(0, 65536)
            if not chunk:
                return 0                            # parent closed the pipe
            ctl.feed(chunk)
        if ctl.busy:
            ctl.step()


if __name__ == "__main__":
    sys.exit(main())
