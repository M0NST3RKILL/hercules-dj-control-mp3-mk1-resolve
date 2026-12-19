"""Profile data model: plain-JSON configuration, binding resolution and human-readable
descriptions.

This module is deliberately free of Qt / HID / MIDI imports so it can be unit-tested
and reused anywhere. Everything hardware-specific (byte offsets, bitmasks, LED bits) and
every action lives in the profile JSON; the engine only interprets that data.
"""
from __future__ import annotations

import copy
import json
import os
import shutil
import time
from pathlib import Path
from typing import Any

from . import paths


def parse_int(v: Any, default: int = 0) -> int:
    if isinstance(v, int):
        return v
    if isinstance(v, str):
        try:
            return int(v, 0)
        except ValueError:
            return default
    return default


def hex_str(n: int) -> str:
    return f"0x{n & 0xFF:02X}"


def wrap_delta(cur: int, prev: int, modulus: int = 256) -> int:
    """Signed difference of a free-running counter that wraps at `modulus`."""
    d = cur - prev
    half = modulus // 2
    if d > half:
        d -= modulus
    elif d < -half:
        d += modulus
    return d


def layer_chain(profile: dict, layer: str) -> list[str]:
    chain, seen = [], set()
    layers = profile.get("layers", {})
    while layer and layer in layers and layer not in seen:
        chain.append(layer)
        seen.add(layer)
        layer = layers[layer].get("inherits")
    return chain


def resolve_binding(profile: dict, layer: str, mods: list[str], cid: str):
    """Return (action, source_label). Priority: modifier overlays (latest held
    first) > layer bindings (child before parent) > global bindings."""
    layers = profile.get("layers", {})
    chain = layer_chain(profile, layer)
    for m in reversed(list(mods)):
        for ln in chain:
            a = layers[ln].get("modifiers", {}).get(m, {}).get(cid)
            if a is not None:
                return a, f"{ln} + {m}"
    for ln in chain:
        a = layers[ln].get("bindings", {}).get(cid)
        if a is not None:
            return a, ln
    a = profile.get("global", {}).get(cid)
    if a is not None:
        return a, "Global"
    return None, ""


def describe_action(a: dict | None) -> str:
    if not a:
        return "—"
    t = a.get("type")
    if t == "none":
        return "(blocked)"
    if t == "key":
        mods = "+".join(m.capitalize() for m in a.get("modifiers", []))
        k = a.get("key", "?")
        return f"Key {mods + '+' if mods else ''}{k} [{a.get('mode', 'tap')}]"
    if t == "jog_scroll":
        mods = "+".join(a.get("modifiers", []))
        s = f"Scroll {a.get('backward')}/{a.get('forward')}"
        if mods:
            s += f" ({mods})"
        if a.get("fast_threshold"):
            s += f", fast>{a['fast_threshold']}"
        return s
    if t == "mcu_fader":
        return f"MCU fader (slot {a.get('slot', 0) + 1})"
    if t == "mcu_vpot":
        return f"MCU V-Pot (slot {a.get('slot', 0) + 1})"
    if t == "mcu_button":
        return f"MCU {a.get('kind', 'mute')} (slot {a.get('slot', 0) + 1})"
    if t == "midi_cc":
        return f"MIDI CC {a.get('cc', 0)} ch{a.get('channel', 1)}"
    if t == "clip_zoom":
        return "Clip zoom (Resolve scripting)"
    if t == "clip_prop":
        return f"Clip {a.get('prop', 'Pan')} (Resolve scripting)"
    if t == "fader_steps":
        return f"Fader as steps ({a.get('title') or 'keys'})"
    if t == "mcu_note":
        return f"MCU note {a.get('note', 0)}" + (f" ({a['title']})" if a.get("title") else "")
    if t == "jog_shuttle":
        return "Shuttle (J/K/L speed)"
    if t == "bank":
        return "Bank " + ("next ▶" if a.get("direction", 1) > 0 else "◀ previous")
    if t == "layer":
        m = a.get("mode", "next")
        return f"Layer {m}" + (f" → {a.get('name')}" if m == "set" else "")
    if t == "modifier":
        return f"Hold modifier: {a.get('name')}"
    return t or "?"


def describe_cond(c: dict) -> str:
    if "any" in c:
        return " OR ".join(describe_cond(x) for x in c["any"])
    if "all" in c:
        return " AND ".join(describe_cond(x) for x in c["all"])
    if "not" in c:
        return "NOT " + describe_cond(c["not"])
    if "control" in c:
        return f"{c['control']} held"
    if "state" in c:
        return f"state: {c['state']}"
    if "layer" in c:
        return f"layer = {c['layer']}"
    if "modifier" in c:
        return f"modifier {c['modifier']} held"
    if "solo" in c:
        return f"strip slot {int(c['solo']) + 1} soloed"
    if c.get("always"):
        return "always"
    return "?"


# --------------------------------------------------------------------------- #
# Validation
# --------------------------------------------------------------------------- #
def validate_config(data: Any) -> list[str]:
    """Return a list of human-readable problems (empty = usable configuration)."""
    problems: list[str] = []
    if not isinstance(data, dict):
        return ["Top level of the file must be a JSON object."]
    for key in ("device", "controls", "profiles"):
        if not isinstance(data.get(key), dict) or not data[key]:
            problems.append(f"Missing or empty '{key}' section.")
    if problems:
        return problems
    for cid, c in data["controls"].items():
        if not isinstance(c, dict) or c.get("type") not in ("button", "fader", "encoder") or "byte" not in c:
            problems.append(f"Control '{cid}' needs a type (button/fader/encoder) and a byte.")
    for pn, p in data["profiles"].items():
        if not isinstance(p, dict) or not isinstance(p.get("layers"), dict) or not p["layers"]:
            problems.append(f"Profile '{pn}' has no layers.")
    return problems


# --------------------------------------------------------------------------- #
# Profile store (plain JSON on disk, atomic saves)
# --------------------------------------------------------------------------- #
class ProfileError(Exception):
    """A profile file could not be used."""


class ProfileStore:
    """Loads, merges, validates and saves the user's configuration.

    * A missing file is seeded from the shipped defaults.
    * A corrupt file is moved aside (``profiles.corrupt-<time>.json``) and replaced by
      the defaults instead of crashing the app.
    """

    def __init__(self, path: Path | str | None = None, defaults: Path | str | None = None):
        self.path = Path(path) if path else paths.profiles_path()
        self.defaults_path = Path(defaults) if defaults else paths.defaults_path()
        self.data: dict = {}
        self.recovered_from: Path | None = None   # set if a corrupt file was replaced
        self.path.parent.mkdir(parents=True, exist_ok=True)
        if not self.path.exists():
            shutil.copy2(self.defaults_path, self.path)
        try:
            self.load()
        except (ValueError, OSError, ProfileError):
            self.recovered_from = self.path.with_name(f"profiles.corrupt-{time.strftime('%Y%m%d-%H%M%S')}.json")
            shutil.move(self.path, self.recovered_from)
            shutil.copy2(self.defaults_path, self.path)
            self.load()
        if self.merge_new_defaults():
            self.save()

    # ----------------------------------------------------------------- #
    def _defaults(self) -> dict:
        return json.loads(self.defaults_path.read_text("utf-8"))

    def merge_new_defaults(self) -> bool:
        """Add controls/layers/bindings introduced by a newer release, once per
        defaults_version. Never overwrites anything already in the user's file."""
        try:
            dflt = self._defaults()
        except (OSError, ValueError):
            return False
        dv = int(dflt.get("defaults_version", 0))
        d = self.data
        if int(d.get("defaults_merged", 0)) >= dv:
            return False
        for sect in ("device", "midi", "learn", "controls", "leds"):
            for k, v in dflt.get(sect, {}).items():
                d.setdefault(sect, {}).setdefault(k, copy.deepcopy(v))
        for pn, dp in dflt.get("profiles", {}).items():
            if pn not in d["profiles"]:
                d["profiles"][pn] = copy.deepcopy(dp)
                continue
            up = d["profiles"][pn]
            for k, v in dp.get("global", {}).items():
                up.setdefault("global", {}).setdefault(k, copy.deepcopy(v))
            for k in ("page_layers", "auto_layer_by_page"):
                if k in dp:
                    up.setdefault(k, copy.deepcopy(dp[k]))
            for ln, dl in dp.get("layers", {}).items():
                if ln not in up["layers"]:
                    up["layers"][ln] = copy.deepcopy(dl)
                    up.setdefault("layer_order", []).append(ln)
                    continue
                ul = up["layers"][ln]
                for cid, a in dl.get("bindings", {}).items():
                    ul.setdefault("bindings", {}).setdefault(cid, copy.deepcopy(a))
                for m, tbl in dl.get("modifiers", {}).items():
                    for cid, a in tbl.items():
                        ul.setdefault("modifiers", {}).setdefault(m, {}).setdefault(cid, copy.deepcopy(a))
            rules = up.setdefault("led_rules", [])
            for r in dp.get("led_rules", []):
                if r not in rules:
                    rules.append(copy.deepcopy(r))
        d["defaults_merged"] = dv
        return True

    # ----------------------------------------------------------------- #
    def load(self) -> None:
        data = json.loads(self.path.read_text("utf-8"))
        problems = validate_config(data)
        if problems:
            raise ProfileError("; ".join(problems))
        self.data = data

    def _backup(self) -> None:
        if self.path.exists():
            shutil.copy2(self.path, self.path.with_name("profiles.backup.json"))

    def save(self) -> None:
        self._backup()
        tmp = self.path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self.data, indent=2, ensure_ascii=False), "utf-8")
        os.replace(tmp, self.path)

    def restore_defaults(self) -> None:
        self._backup()
        shutil.copy2(self.defaults_path, self.path)
        self.load()

    # ----------------------------------------------------------------- #
    def export_to(self, dest: Path | str) -> None:
        Path(dest).write_text(json.dumps(self.data, indent=2, ensure_ascii=False), "utf-8")

    def import_from(self, src: Path | str) -> None:
        """Replace the configuration with another file. Raises ProfileError if unusable;
        the current configuration is kept as profiles.backup.json."""
        try:
            data = json.loads(Path(src).read_text("utf-8"))
        except (OSError, ValueError) as e:
            raise ProfileError(f"Could not read file: {e}") from e
        problems = validate_config(data)
        if problems:
            raise ProfileError("\n".join(problems))
        self.data = data
        self.merge_new_defaults()
        self.save()

    # ----------------------------------------------------------------- #
    def profile(self, name: str | None = None) -> dict:
        name = name or self.data.get("active_profile")
        profiles = self.data["profiles"]
        return profiles.get(name) or next(iter(profiles.values()))

    def layer_names(self, name: str | None = None) -> list[str]:
        p = self.profile(name)
        order = [n for n in p.get("layer_order", []) if n in p["layers"]]
        return order + [n for n in p["layers"] if n not in order]
