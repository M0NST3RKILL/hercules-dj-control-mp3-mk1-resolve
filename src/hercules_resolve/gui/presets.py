"""Library of ready-made actions that can be dropped onto a control."""
from __future__ import annotations


# --------------------------------------------------------------------------- #
# Preset library
# --------------------------------------------------------------------------- #
def _key(cat, title, key, mods=(), **extra):
    a = {"type": "key", "key": key, "title": title, **extra}
    if mods:
        a["modifiers"] = list(mods)
    return (cat, title, "button", a)


PRESETS_RAW = [
    # Playback
    _key("Playback", "Play / Pause", "space", play_state="toggle"),
    _key("Playback", "Stop → Start", "home", play_state="stop"),
    _key("Playback", "Go to end", "end"),
    _key("Playback", "Play reverse (J)", "j"),
    _key("Playback", "Stop (K)", "k", play_state="stop"),
    _key("Playback", "Play forward (L)", "l"),
    _key("Playback", "Previous edit", "up"),
    _key("Playback", "Next edit", "down"),
    # Editing
    _key("Edit", "Undo", "z", ["cmd"]),
    _key("Edit", "Redo", "z", ["cmd", "shift"]),
    _key("Edit", "Split clip", "b", ["cmd"]),
    _key("Edit", "Ripple delete left", "[", ["shift"]),
    _key("Edit", "Ripple delete right", "]", ["shift"]),
    _key("Edit", "Delete", "backspace"),
    _key("Edit", "Cut", "x", ["cmd"]),
    _key("Edit", "Copy", "c", ["cmd"]),
    _key("Edit", "Paste", "v", ["cmd"]),
    _key("Edit", "Save", "s", ["cmd"]),
    # Marking
    _key("Marking", "Mark in", "i"),
    _key("Marking", "Mark out", "o"),
    _key("Marking", "Clear in/out", "x", ["alt"]),
    _key("Marking", "Mark clip", "x"),
    _key("Marking", "Add marker", "m"),
    # Tools & view
    _key("Tools", "Selection tool", "a"),
    _key("Tools", "Blade tool", "b"),
    _key("Tools", "Trim tool", "t"),
    _key("Tools", "Snapping", "n"),
    _key("View", "Zoom in", "=", ["cmd"]),
    _key("View", "Zoom out", "-", ["cmd"]),
    _key("View", "Fit timeline", "z", ["shift"]),
    # Controller
    ("Controller", "Next layer", "button", {"type": "layer", "mode": "next"}),
    ("Controller", "Previous layer", "button", {"type": "layer", "mode": "prev"}),
    ("Controller", "Next track bank", "button", {"type": "bank", "direction": 1}),
    ("Controller", "Previous track bank", "button", {"type": "bank", "direction": -1}),
    ("Controller", "Hold modifier: TRIM", "button", {"type": "modifier", "name": "TRIM"}),
    ("Controller", "Hold modifier: JUMP", "button", {"type": "modifier", "name": "JUMP"}),
]
PRESETS_RAW += [
    # Blackmagic Speed Editor / Cut Page keyboard style edit functions
    _key("Speed Editor", "Insert", "f9"),
    _key("Speed Editor", "Overwrite", "f10"),
    _key("Speed Editor", "Replace", "f11"),
    _key("Speed Editor", "Smart insert", "f9", ["shift"]),
    _key("Speed Editor", "Ripple overwrite", "f10", ["shift"]),
    _key("Speed Editor", "Fit to fill", "f11", ["shift"]),
    _key("Speed Editor", "Place on top", "f12"),
    _key("Speed Editor", "Append at end", "f12", ["shift"]),
    _key("Speed Editor", "Source / Timeline", "q"),
    _key("Speed Editor", "Match frame", "f"),
    _key("Speed Editor", "Dynamic trim", "w"),
    _key("Speed Editor", "Default transition", "t", ["cmd"]),
    _key("Speed Editor", "Add flag", "g"),
    _key("Speed Editor", "Loop playback", "/", ["cmd"]),
    _key("Speed Editor", "Play around", "/"),
    # Page switching (like the page buttons on Blackmagic keyboards)
    _key("Pages", "Media page", "2", ["shift"]),
    _key("Pages", "Cut page", "3", ["shift"]),
    _key("Pages", "Edit page", "4", ["shift"]),
    _key("Pages", "Fusion page", "5", ["shift"]),
    _key("Pages", "Color page", "6", ["shift"]),
    _key("Pages", "Fairlight page", "7", ["shift"]),
    _key("Pages", "Deliver page", "8", ["shift"]),
    # Colour page
    _key("Color", "Add serial node", "s", ["alt"]),
    _key("Color", "Add parallel node", "p", ["alt"]),
    _key("Color", "Grab still", "g", ["cmd", "alt"]),
]
# Fairlight console (Mackie Control transport / automation / navigation buttons)
for _n, _t in ((91, "Rewind"), (92, "Fast fwd"), (93, "Stop"), (94, "Play"), (95, "Record"), (86, "Cycle"),
               (74, "Auto: Read"), (75, "Auto: Write"), (76, "Auto: Trim"), (77, "Auto: Touch"),
               (78, "Auto: Latch"), (46, "Bank ◀ (Resolve)"), (47, "Bank ▶ (Resolve)"),
               (48, "Channel ◀"), (49, "Channel ▶"), (50, "Flip")):
    PRESETS_RAW.append(("Fairlight console", _t, "button", {"type": "mcu_note", "note": _n, "title": _t}))
PRESETS_RAW.append(("Jog", "Shuttle (spin to speed up, stop = stop)", "encoder",
                    {"type": "jog_shuttle", "forward": "l", "backward": "j", "stop": "k",
                     "ticks_per_level": 2, "max_level": 3, "idle_ms": 350, "title": "Shuttle"}))
for _s in (0, 1):
    for _k in ("mute", "solo", "select", "rec"):
        PRESETS_RAW.append(("Fairlight", f"{_k.capitalize()} strip {_s + 1}", "button",
                            {"type": "mcu_button", "kind": _k, "slot": _s}))
PRESETS_RAW += [
    ("Jog", "Frame scrub (fast = Shift)", "encoder",
     {"type": "jog_scroll", "forward": "right", "backward": "left", "ticks_per_step": 1,
      "max_repeat": 8, "fast_threshold": 4, "fast_modifiers": ["shift"], "title": "Frame"}),
    ("Jog", "One second per tick", "encoder",
     {"type": "jog_scroll", "forward": "right", "backward": "left", "modifiers": ["shift"],
      "ticks_per_step": 1, "max_repeat": 4, "title": "1 second"}),
    ("Jog", "Jump between edits", "encoder",
     {"type": "jog_scroll", "forward": "down", "backward": "up", "ticks_per_step": 3,
      "max_repeat": 2, "title": "Edit points"}),
    ("Jog", "Nudge clip", "encoder",
     {"type": "jog_scroll", "forward": ".", "backward": ",", "ticks_per_step": 1, "max_repeat": 8,
      "fast_threshold": 4, "fast_modifiers": ["shift"], "title": "Nudge"}),
    ("Fairlight", "V-Pot strip 1", "encoder", {"type": "mcu_vpot", "slot": 0}),
    ("Fairlight", "V-Pot strip 2", "encoder", {"type": "mcu_vpot", "slot": 1}),
    ("Timeline", "Timeline zoom (move fader: in / out)", "fader",
     {"type": "fader_steps", "up_key": "=", "up_modifiers": ["cmd"], "down_key": "-", "down_modifiers": ["cmd"],
      "units_per_step": 12, "fit_at_min": True, "title": "Zoom"}),
    ("Clip", "Clip pan (knob)", "fader",
     {"type": "clip_prop", "prop": "Pan", "min": -1000, "max": 1000, "pickup": True, "smooth": 35, "title": "Pan"}),
    ("Clip", "Clip tilt (knob)", "fader",
     {"type": "clip_prop", "prop": "Tilt", "min": -1000, "max": 1000, "pickup": True, "smooth": 35, "title": "Tilt"}),
    ("Clip", "Clip rotation (knob)", "fader",
     {"type": "clip_prop", "prop": "RotationAngle", "min": -180, "max": 180,
      "pickup": True, "smooth": 35, "title": "Rotate"}),
    ("Clip", "Clip opacity (knob)", "fader",
     {"type": "clip_prop", "prop": "Opacity", "min": 0, "max": 100, "pickup": True, "smooth": 35, "title": "Opacity"}),
    ("Clip", "Clip zoom (endless knob)", "encoder",
     {"type": "clip_zoom", "factor_pct": 2, "smooth": 35, "title": "Zoom"}),
    ("Fairlight", "Fader strip 1", "fader", {"type": "mcu_fader", "slot": 0}),
    ("Fairlight", "Fader strip 2", "fader", {"type": "mcu_fader", "slot": 1}),
]

PRESETS = [{"key": f"p{i}", "cat": c, "title": t, "ctype": ct, "action": a}
           for i, (c, t, ct, a) in enumerate(PRESETS_RAW)]
PRESET_BY_KEY = {p["key"]: p for p in PRESETS}
