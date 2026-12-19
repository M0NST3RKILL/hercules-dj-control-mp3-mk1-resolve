"""Unit tests for the profile model, binding resolution, validation and ProfileStore."""
from __future__ import annotations

import copy
import json

import pytest

from hercules_resolve import paths
from hercules_resolve.profile import (
    ProfileError,
    ProfileStore,
    describe_action,
    describe_cond,
    hex_str,
    layer_chain,
    parse_int,
    resolve_binding,
    validate_config,
    wrap_delta,
)


def test_parse_int_and_hex_str():
    assert parse_int(15) == 15
    assert parse_int("0x10") == 16
    assert parse_int("42") == 42
    assert parse_int("not-a-number", 7) == 7
    assert hex_str(0x0F) == "0x0F"
    assert hex_str(0x1FF) == "0xFF"


def test_wrap_delta():
    assert wrap_delta(10, 5) == 5
    assert wrap_delta(5, 10) == -5
    assert wrap_delta(1, 255) == 2
    assert wrap_delta(255, 1) == -2
    assert wrap_delta(128, 0) == 128


def test_layer_chain_and_cycle_guard():
    prof = {
        "layers": {
            "base": {},
            "child": {"inherits": "base"},
            "loop_a": {"inherits": "loop_b"},
            "loop_b": {"inherits": "loop_a"},
        }
    }
    assert layer_chain(prof, "child") == ["child", "base"]
    assert layer_chain(prof, "loop_a") == ["loop_a", "loop_b"]


def test_resolve_binding_priority():
    prof = {
        "global": {"btn": {"type": "key", "key": "g"}},
        "layers": {
            "base": {
                "bindings": {"btn": {"type": "key", "key": "b"}},
                "modifiers": {"MOD1": {"btn": {"type": "key", "key": "m1"}}},
            },
            "child": {
                "inherits": "base",
                "bindings": {"btn": {"type": "key", "key": "c"}},
                "modifiers": {"MOD2": {"btn": {"type": "key", "key": "m2"}}},
            },
        },
    }
    assert resolve_binding(prof, "child", [], "btn") == ({"type": "key", "key": "c"}, "child")
    assert resolve_binding(prof, "child", ["MOD1"], "btn") == ({"type": "key", "key": "m1"}, "base + MOD1")
    # Latest held modifier wins
    assert resolve_binding(prof, "child", ["MOD1", "MOD2"], "btn") == ({"type": "key", "key": "m2"}, "child + MOD2")
    assert resolve_binding(prof, "child", ["MOD2", "MOD1"], "btn") == ({"type": "key", "key": "m1"}, "base + MOD1")
    # Global fallback
    prof["layers"]["base"]["bindings"].clear()
    prof["layers"]["child"]["bindings"].clear()
    assert resolve_binding(prof, "child", [], "btn") == ({"type": "key", "key": "g"}, "Global")


def test_descriptions():
    assert describe_action(None) == "—"
    assert describe_action({"type": "none"}) == "(blocked)"
    assert "Cmd+z" in describe_action({"type": "key", "modifiers": ["cmd"], "key": "z"})
    assert describe_cond({"all": [{"layer": "Edit"}, {"not": {"state": "is_playing"}}]}) == (
        "layer = Edit AND NOT state: is_playing"
    )


def test_shipped_defaults_are_valid():
    data = json.loads(paths.defaults_path().read_text("utf-8"))
    assert validate_config(data) == []


def test_validate_config_errors():
    assert validate_config([])
    assert validate_config({})
    bad = {
        "device": {"vendor_id": "0x06F8"},
        "controls": {"c1": {"type": "bogus", "byte": 1}},
        "profiles": {"p1": {"layers": {}}},
    }
    errs = validate_config(bad)
    assert len(errs) == 2


def test_profile_store_seed_save_and_recovery(tmp_path):
    cfg_path = tmp_path / "profiles.json"
    store = ProfileStore(path=cfg_path)
    assert cfg_path.exists()
    assert store.recovered_from is None

    # Modify and save -> creates backup
    store.data["active_profile"] = store.data["active_profile"]
    store.save()
    assert (tmp_path / "profiles.backup.json").exists()

    # Corrupt file -> recovered cleanly
    cfg_path.write_text("{not json", encoding="utf-8")
    store2 = ProfileStore(path=cfg_path)
    assert store2.recovered_from is not None
    assert store2.recovered_from.exists()
    assert validate_config(store2.data) == []


def test_profile_store_merge_preserves_user_edits(tmp_path):
    dflt = json.loads(paths.defaults_path().read_text("utf-8"))
    user = copy.deepcopy(dflt)
    user["defaults_merged"] = 0
    prof_name = next(iter(user["profiles"]))
    layer_name = next(iter(user["profiles"][prof_name]["layers"]))
    # Customize one binding and delete a control so merge should restore only the missing one
    first_cid = next(iter(user["controls"]))
    user["profiles"][prof_name]["layers"][layer_name]["bindings"][first_cid] = {"type": "key", "key": "custom"}
    dropped_cid = list(user["controls"])[-1]
    del user["controls"][dropped_cid]

    cfg_path = tmp_path / "profiles.json"
    cfg_path.write_text(json.dumps(user), encoding="utf-8")
    store = ProfileStore(path=cfg_path)
    assert store.data["profiles"][prof_name]["layers"][layer_name]["bindings"][first_cid] == {
        "type": "key",
        "key": "custom",
    }
    assert dropped_cid in store.data["controls"]
    assert store.data["defaults_merged"] == dflt["defaults_version"]


def test_profile_store_import_export(tmp_path):
    store = ProfileStore(path=tmp_path / "profiles.json")
    exported = tmp_path / "export.json"
    store.export_to(exported)
    assert exported.exists()

    bad = tmp_path / "bad.json"
    bad.write_text(json.dumps({"only": "nonsense"}), encoding="utf-8")
    with pytest.raises(ProfileError):
        store.import_from(bad)

    store.import_from(exported)
    assert validate_config(store.data) == []
