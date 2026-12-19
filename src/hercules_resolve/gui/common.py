"""Helpers shared by the GUI tabs."""
from __future__ import annotations

GLOBAL = "Global (all layers)"


def scope_table(profile: dict, scope: str, mod: str | None) -> dict:
    if scope == GLOBAL:
        return profile.setdefault("global", {})
    layer = profile["layers"][scope]
    if mod:
        return layer.setdefault("modifiers", {}).setdefault(mod, {})
    return layer.setdefault("bindings", {})


def known_modifiers(profile: dict) -> list[str]:
    names = []
    tables = [profile.get("global", {})] + [l.get("bindings", {}) for l in profile["layers"].values()]
    for tbl in tables:
        for a in tbl.values():
            if a.get("type") == "modifier" and a.get("name") not in names:
                names.append(a["name"])
    return names

