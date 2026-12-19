"""Unit tests for the Resolve clip controller (pickup, smoothing, zoom)."""
from __future__ import annotations

import json

from hercules_resolve.resolve_ctl import ClipController


class FakeItem:
    def __init__(self, uid: str, props: dict[str, float]):
        self.uid = uid
        self.props = dict(props)

    def GetUniqueId(self):
        return self.uid

    def GetProperty(self, prop: str):
        return self.props.get(prop, 0.0)

    def SetProperty(self, prop: str, value: float):
        self.props[prop] = value


class FakeDvr:
    def __init__(self, item: FakeItem):
        self.item = item

    def scriptapp(self, _name):
        item = self.item

        class TL:
            def GetCurrentVideoItem(self):
                return item

        class Proj:
            def GetCurrentTimeline(self):
                return TL()

        class PM:
            def GetCurrentProject(self):
                return Proj()

        class Resolve:
            def GetProjectManager(self):
                return PM()

        return Resolve()


def _line(d: dict) -> bytes:
    return (json.dumps(d) + "\n").encode()


def test_pickup_waits_until_knob_reaches_clip_value():
    item = FakeItem("clip-1", {"Pan": 0.0})
    ctl = ClipController(FakeDvr(item))

    # Knob far from 0.0 -> must NOT jump the clip
    ctl.feed(_line({"op": "set", "cid": "k1", "prop": "Pan", "value": 500.0, "range": 2000, "pickup": True}))
    ctl.step()
    assert item.props["Pan"] == 0.0

    # Knob crosses 0.0 -> engages and moves toward target
    ctl.feed(_line({"op": "set", "cid": "k1", "prop": "Pan", "value": -50.0, "range": 2000, "pickup": True,
                    "smooth": 1.0}))
    ctl.step()
    assert item.props["Pan"] == -50.0


def test_smoothing_glides_to_target():
    item = FakeItem("clip-1", {"Pan": 0.0})
    ctl = ClipController(FakeDvr(item))

    ctl.feed(_line({"op": "set", "cid": "k1", "prop": "Pan", "value": 100.0, "range": 2000,
                    "pickup": False, "smooth": 0.5}))
    ctl.step()
    assert item.props["Pan"] == 50.0
    ctl.step()
    assert item.props["Pan"] == 75.0


def test_zoom_accumulates_and_clamps():
    item = FakeItem("clip-1", {"ZoomX": 1.0, "ZoomY": 1.0})
    ctl = ClipController(FakeDvr(item))

    ctl.feed(_line({"op": "zoom", "factor": 2.0, "smooth": 1.0}))
    ctl.step()
    assert round(item.props["ZoomX"], 3) == 2.0
    assert round(item.props["ZoomY"], 3) == 2.0

    ctl.feed(_line({"op": "zoom", "factor": 100.0, "smooth": 1.0}))
    ctl.step()
    assert item.props["ZoomX"] == 10.0
