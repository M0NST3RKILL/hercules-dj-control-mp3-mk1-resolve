"""Generic, spec-driven editor for one binding (action)."""
from __future__ import annotations

from PyQt6.QtWidgets import (
    QCheckBox,
    QComboBox,
    QDialog,
    QDialogButtonBox,
    QFormLayout,
    QHBoxLayout,
    QLineEdit,
    QSpinBox,
    QStackedWidget,
    QVBoxLayout,
    QWidget,
)

MODS = ["cmd", "shift", "ctrl", "alt"]


# --------------------------------------------------------------------------- #
# Action editor: one generic form per action type, driven by SPECS
# kind: text | int(min,max,default) | bool | choice([(label,value)]) | mods
# --------------------------------------------------------------------------- #
SPECS: dict[str, tuple[str, list]] = {
    "none": ("Do nothing / block inherited binding", []),
    "key": ("Keyboard shortcut", [
        ("modifiers", "Modifiers", "mods", None),
        ("key", "Key (e.g. z, space, left, [ )", "text", "space"),
        ("mode", "Mode", "choice", [("Tap", "tap"), ("Hold while pressed", "hold")]),
        ("play_state", "Play LED state", "choice",
         [("No change", ""), ("Toggle playing", "toggle"), ("Set stopped", "stop")]),
        ("log", "Log text", "text", ""),
    ]),
    "jog_scroll": ("Jog / encoder scroll", [
        ("forward", "Forward key", "text", "right"),
        ("backward", "Backward key", "text", "left"),
        ("modifiers", "Always-held modifiers", "mods", None),
        ("ticks_per_step", "Ticks per step (sensitivity)", "int", (1, 64, 1)),
        ("max_repeat", "Max key repeats per poll", "int", (1, 32, 8)),
        ("fast_threshold", "Fast threshold in ticks (0 = off)", "int", (0, 64, 0)),
        ("fast_modifiers", "Modifiers when fast", "mods", None),
        ("multiplier_modifier", "Multiplier modifier name (optional)", "text", ""),
        ("shift_multiplier", "Multiplier while that modifier held", "int", (1, 32, 4)),
        ("invert", "Invert direction", "bool", False),
    ]),
    "mcu_fader": ("MCU fader (pitch-bend + touch)", [
        ("slot", "Strip slot in current bank (0-based)", "int", (0, 7, 0))]),
    "mcu_vpot": ("MCU V-Pot (relative CC)", [
        ("slot", "Strip slot in current bank (0-based)", "int", (0, 7, 0))]),
    "mcu_button": ("MCU strip button", [
        ("kind", "Button", "choice", [("Mute", "mute"), ("Solo", "solo"), ("Rec arm", "rec"), ("Select", "select")]),
        ("slot", "Strip slot in current bank (0-based)", "int", (0, 7, 0)),
        ("log", "Log text", "text", "")]),
    "midi_cc": ("Generic MIDI CC", [
        ("channel", "MIDI channel (1-16)", "int", (1, 16, 1)),
        ("cc", "CC number", "int", (0, 127, 1))]),
    "clip_prop": ("Clip property: knob sets it (Resolve Studio)", [
        ("prop", "Property", "choice", [("Pan", "Pan"), ("Tilt", "Tilt"), ("Rotation", "RotationAngle"),
                                        ("Opacity", "Opacity")]),
        ("min", "Value at minimum", "int", (-100000, 100000, -1000)),
        ("max", "Value at maximum", "int", (-100000, 100000, 1000)),
        ("pickup", "Pickup: knob must reach the clip's value first", "bool", True),
        ("smooth", "Smoothing (100 = instant)", "int", (5, 100, 35)),
        ("title", "Label", "text", "")]),
    "clip_zoom": ("Clip zoom: endless knob (Resolve Studio)", [
        ("factor_pct", "Zoom change per click (%)", "int", (1, 20, 2)),
        ("smooth", "Smoothing (100 = instant)", "int", (5, 100, 35)),
        ("invert", "Invert direction", "bool", False),
        ("title", "Label", "text", "Zoom")]),
    "fader_steps": ("Fader as steps (e.g. timeline zoom)", [
        ("up_key", "Key when moved up / right", "text", "="),
        ("up_modifiers", "Modifiers", "mods", None),
        ("down_key", "Key when moved down / left", "text", "-"),
        ("down_modifiers", "Modifiers", "mods", None),
        ("units_per_step", "Travel per key press (of 255)", "int", (1, 64, 12)),
        ("fit_at_min", "Zoom to fit at the minimum end (Shift+Z)", "bool", False),
        ("invert", "Invert direction", "bool", False),
        ("title", "Label", "text", "Zoom")]),
    "mcu_note": ("MCU transport / automation button", [
        ("note", "MCU note number (0-127)", "int", (0, 127, 94)),
        ("title", "Label", "text", "")]),
    "jog_shuttle": ("Jog shuttle (J/K/L speed)", [
        ("forward", "Forward key", "text", "l"),
        ("backward", "Reverse key", "text", "j"),
        ("stop", "Stop key", "text", "k"),
        ("ticks_per_level", "Ticks per speed step", "int", (1, 32, 2)),
        ("max_level", "Max speed steps", "int", (1, 6, 3)),
        ("idle_ms", "Stop after idle (ms)", "int", (100, 2000, 350)),
        ("title", "Label", "text", "")]),
    "bank": ("Track bank switch", [
        ("direction", "Direction", "choice", [("Next bank ▶", 1), ("◀ Previous bank", -1)])]),
    "layer": ("Layer switch", [
        ("mode", "Mode", "choice", [
            ("Next layer", "next"), ("Previous layer", "prev"), ("Jump to named layer", "set"),
        ]),
        ("name", "Layer name (for 'jump')", "text", "")]),
    "modifier": ("Hold modifier (changes other controls)", [
        ("name", "Modifier name", "text", "TRIM")]),
}

ALLOWED = {
    "button": ["key", "layer", "bank", "modifier", "mcu_button", "mcu_note", "none"],
    "fader": ["mcu_fader", "fader_steps", "clip_prop", "midi_cc", "none"],
    "encoder": ["jog_scroll", "jog_shuttle", "clip_zoom", "mcu_vpot", "midi_cc", "key", "none"],
}


class ActionEditor(QWidget):
    def __init__(self, allowed=None):
        super().__init__()
        lay = QVBoxLayout(self)
        lay.setContentsMargins(0, 0, 0, 0)
        self.combo = QComboBox()
        self.stack = QStackedWidget()
        self.pages: dict[str, tuple[QWidget, dict]] = {}
        for t, (_, fields) in SPECS.items():
            page, widgets = self._build_page(fields)
            self.pages[t] = (page, widgets)
            self.stack.addWidget(page)
        lay.addWidget(self.combo)
        lay.addWidget(self.stack)
        self.combo.currentIndexChanged.connect(self._on_type)
        self.set_allowed(allowed or list(SPECS))

    def _build_page(self, fields):
        page = QWidget()
        form = QFormLayout(page)
        widgets = {}
        for key, label, kind, extra in fields:
            if kind == "text":
                w = QLineEdit(str(extra or ""))
            elif kind == "int":
                lo, hi, dv = extra
                w = QSpinBox()
                w.setRange(lo, hi)
                w.setValue(dv)
            elif kind == "bool":
                w = QCheckBox()
                w.setChecked(bool(extra))
            elif kind == "choice":
                w = QComboBox()
                for lbl, val in extra:
                    w.addItem(lbl, val)
            else:  # mods
                w = QWidget()
                h = QHBoxLayout(w)
                h.setContentsMargins(0, 0, 0, 0)
                for m in MODS:
                    h.addWidget(QCheckBox(m))
            widgets[key] = (kind, w)
            form.addRow(label, w)
        return page, widgets

    def set_allowed(self, types):
        self.combo.blockSignals(True)
        self.combo.clear()
        for t in types:
            self.combo.addItem(SPECS[t][0], t)
        self.combo.blockSignals(False)
        self._on_type()

    def _on_type(self):
        t = self.combo.currentData()
        if t:
            self.stack.setCurrentWidget(self.pages[t][0])

    def set_action(self, a):
        a = a or {"type": "none"}
        t = a.get("type", "none")
        i = self.combo.findData(t)
        if i < 0:
            return
        self.combo.setCurrentIndex(i)
        for key, (kind, w) in self.pages[t][1].items():
            if key not in a:
                continue
            v = a[key]
            if kind == "text":
                w.setText(str(v))
            elif kind == "int":
                w.setValue(int(v or 0))
            elif kind == "bool":
                w.setChecked(bool(v))
            elif kind == "choice":
                w.setCurrentIndex(max(0, w.findData(v)))
            else:
                for cb in w.findChildren(QCheckBox):
                    cb.setChecked(cb.text() in v)

    def action(self) -> dict:
        t = self.combo.currentData()
        out: dict = {"type": t}
        for key, (kind, w) in self.pages[t][1].items():
            if kind == "text":
                v = w.text().strip()
                if v == "" and key not in ("key", "name"):
                    continue
            elif kind == "int":
                v = w.value()
            elif kind == "bool":
                v = w.isChecked()
            elif kind == "choice":
                v = w.currentData()
                if v == "":
                    continue
            else:
                v = [cb.text() for cb in w.findChildren(QCheckBox) if cb.isChecked()]
            out[key] = v
        return out


class ActionDialog(QDialog):
    def __init__(self, parent, title, allowed, action):
        super().__init__(parent)
        self.setWindowTitle(title)
        self.setMinimumWidth(460)
        lay = QVBoxLayout(self)
        self.editor = ActionEditor(allowed)
        self.editor.set_action(action)
        lay.addWidget(self.editor)
        bb = QDialogButtonBox(QDialogButtonBox.StandardButton.Ok | QDialogButtonBox.StandardButton.Cancel)
        bb.accepted.connect(self.accept)
        bb.rejected.connect(self.reject)
        lay.addWidget(bb)

