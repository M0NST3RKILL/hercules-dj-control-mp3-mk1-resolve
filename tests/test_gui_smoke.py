"""Headless smoke tests for the GUI widgets and preset library."""
from __future__ import annotations

import os

import pytest

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")


@pytest.fixture(scope="module")
def qapp():
    from PyQt6.QtWidgets import QApplication

    app = QApplication.instance() or QApplication([])
    yield app


def test_presets_match_allowed_action_types():
    from hercules_resolve.gui.action_editor import ALLOWED, SPECS
    from hercules_resolve.gui.controller_view import short_label
    from hercules_resolve.gui.presets import PRESETS

    assert PRESETS
    for p in PRESETS:
        ctype = p["ctype"]
        atype = p["action"]["type"]
        assert ctype in ALLOWED
        assert atype in ALLOWED[ctype]
        assert atype in SPECS
        assert short_label(p["action"])


def test_action_editor_roundtrip(qapp):
    from hercules_resolve.gui.action_editor import ALLOWED, ActionEditor

    ed = ActionEditor(ALLOWED["button"])
    sample = {"type": "key", "modifiers": ["cmd", "shift"], "key": "z", "mode": "tap", "log": "Redo"}
    ed.set_action(sample)
    out = ed.action()
    assert out["type"] == "key"
    assert set(out["modifiers"]) == {"cmd", "shift"}
    assert out["key"] == "z"
    assert out["log"] == "Redo"


def test_controller_view_loads_photo(qapp):
    from hercules_resolve.gui.controller_view import ControllerView

    view = ControllerView()
    assert view.photo is not None
    assert not view.photo.isNull()
