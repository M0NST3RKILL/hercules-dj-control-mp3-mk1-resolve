"""Hercules DJ Control MP3 -> DaVinci Resolve engine.

HerculesWorker is a QThread that owns the HID device, MIDI ports and keyboard
controller. The GUI never touches them. The GUI talks to the worker through a
thread-safe command queue (request_* methods) and the worker talks back through Qt
signals (queued automatically across threads).
"""
from __future__ import annotations

import json
import os
import queue
import select
import subprocess
import sys
import threading
import time
from dataclasses import dataclass
from typing import Any

from PyQt6.QtCore import QThread, pyqtSignal

from .profile import (  # noqa: F401  (re-exported for the GUI)
    ProfileStore,
    describe_action,
    describe_cond,
    hex_str,
    layer_chain,
    parse_int,
    resolve_binding,
    wrap_delta,
)

try:
    import hid
except ImportError:  # pip install hidapi
    hid = None
try:
    import mido
except ImportError:  # pip install mido python-rtmidi
    mido = None
try:
    from pynput.keyboard import Controller as KeyController
    from pynput.keyboard import Key, KeyCode
except ImportError:  # pip install pynput
    Key = KeyCode = KeyController = None

# --------------------------------------------------------------------------- #
# Output back-ends
# --------------------------------------------------------------------------- #
_KEY_CACHE: dict[str, Any] = {}

# macOS virtual key codes (US layout positions). Sending real key codes, not text characters,
# makes shortcuts with Shift held (e.g. Cmd+Shift+Z) register reliably in apps like Resolve.
MAC_VK = {
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11,
    "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21,
    "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30, "o": 31,
    "u": 32, "[": 33, "i": 34, "p": 35, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
    ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "`": 50,
}


def resolve_key(name: str):
    if name in _KEY_CACHE:
        return _KEY_CACHE[name]
    n = name.strip()
    low = n.lower()
    aliases = {
        "cmd": "cmd", "command": "cmd", "shift": "shift", "ctrl": "ctrl",
        "control": "ctrl", "alt": "alt", "option": "alt", "space": "space",
        "enter": "enter", "return": "enter", "tab": "tab", "esc": "esc",
        "escape": "esc", "delete": "delete", "backspace": "backspace",
        "home": "home", "end": "end", "pageup": "page_up", "pagedown": "page_down",
        "left": "left", "right": "right", "up": "up", "down": "down",
    }
    k = None
    if Key is not None:
        attr = aliases.get(low) or (low if low.startswith("f") and low[1:].isdigit() else None)
        if attr and hasattr(Key, attr):
            k = getattr(Key, attr)
    if k is None and KeyCode is not None and sys.platform == "darwin" and n.lower() in MAC_VK:
        k = KeyCode.from_vk(MAC_VK[n.lower()])
    if k is None and KeyCode is not None:
        k = KeyCode.from_char(n[:1] if len(n) > 1 and low not in aliases else n)
    _KEY_CACHE[name] = k
    return k


class KeyOutput:
    def __init__(self):
        self.kb = KeyController() if KeyController else None

    def tap(self, mods: list[str], key: str, delay: float = 0.0) -> None:
        if not self.kb:
            return
        ms = [resolve_key(m) for m in mods]
        k = resolve_key(key)
        for m in ms:
            self.kb.press(m)
        if delay:
            time.sleep(delay)
        self.kb.press(k)
        if delay:
            time.sleep(delay)
        self.kb.release(k)
        if delay:
            time.sleep(delay)
        for m in reversed(ms):
            self.kb.release(m)
        if delay:
            time.sleep(delay)

    def down(self, mods: list[str], key: str) -> None:
        if self.kb:
            for m in mods:
                self.kb.press(resolve_key(m))
            self.kb.press(resolve_key(key))

    def up(self, mods: list[str], key: str) -> None:
        if self.kb:
            self.kb.release(resolve_key(key))
            for m in reversed(mods):
                self.kb.release(resolve_key(m))


class MidiOutput:
    def __init__(self, cfg: dict, log):
        self.ports = []
        if mido is None:
            log("mido / python-rtmidi not installed - MIDI disabled")
            return
        try:
            self.ports.append(mido.open_output(cfg.get("virtual_port_name", "Hercules Resolve MCU"), virtual=True))
        except Exception as e:
            log(f"Virtual MIDI port error: {e}")
        if cfg.get("use_iac", True):
            for name in mido.get_output_names():
                if "IAC" in name:
                    try:
                        self.ports.append(mido.open_output(name))
                        break
                    except Exception:
                        pass

    def send(self, msg) -> None:
        for p in self.ports:
            try:
                p.send(msg)
            except Exception:
                pass

    def close(self) -> None:
        for p in self.ports:
            try:
                p.close()
            except Exception:
                pass
        self.ports = []


@dataclass
class Ctl:
    id: str
    label: str
    type: str
    byte: int
    mask: int
    wrap: int = 256


MCU_BUTTON_BASE = {"rec": 0, "solo": 8, "mute": 16, "select": 24}


# --------------------------------------------------------------------------- #
# The worker
# --------------------------------------------------------------------------- #
class HerculesWorker(QThread):
    log_event = pyqtSignal(str)
    connection_changed = pyqtSignal(bool, str)
    fader_moved = pyqtSignal(int, int, int)       # slot, channel(0-based), percent
    tracks_changed = pyqtSignal(int, int)         # first, last (1-based)
    track_total_changed = pyqtSignal(int, bool)   # total tracks, detected from Resolve?
    raw_packet = pyqtSignal(bytes)                # throttled raw HID report
    layer_changed = pyqtSignal(str)
    modifiers_changed = pyqtSignal(list)
    control_activity = pyqtSignal(str, int)       # control id, 1/0 (buttons)
    leds_changed = pyqtSignal(int, int, int)
    learn_captured = pyqtSignal(dict)             # {kind, byte, mask}

    def __init__(self, cfg: dict, parent=None):
        super().__init__(parent)
        self._cmds: queue.Queue = queue.Queue()
        self._running = True
        self.keys: KeyOutput | None = None
        self.midi: MidiOutput | None = None
        self.dev = None
        self.grabbed: list = []
        self.fb_ports: list = []
        self._fb: queue.Queue = queue.Queue()
        self._fb_logged = 0
        self.connected = False

        self.learn = False
        self.output_enabled = True
        self.led_test: tuple | None = None

        self.profile_name = None
        self.layer = ""
        self.held_mods: list[str] = []
        self.bank_offset = 0
        self.detected_tracks: int | None = None
        self.auto_tracks = True
        self.cfg_total = 8
        self.is_playing = False
        self.solo: dict[int, bool] = {}
        self.shuttle: dict[str, dict] = {}
        self.an_acc: dict[str, int] = {}
        self._ctl_proc = None
        self._ctl_retry = 0.0
        self._ctl_warned = False
        self._clip_pending: dict[str, dict] = {}
        self._clip_last = 0.0
        self._probe_proc = None

        self.btn_state: dict[str, bool] = {}
        self.stuck: set | None = None
        self.active: dict[str, dict] = {}
        self.enc_prev: dict[str, int] = {}
        self.enc_acc: dict[str, int] = {}
        self.an_prev: dict[str, int] = {}
        self.touched: dict[int, list] = {}        # slot -> [channel, last_time]
        self.fader_log: dict[int, float] = {}
        self.prev_leds: list[int] | None = None

        self._raw_pending: bytes | None = None
        self._raw_last_sent: bytes | None = None
        self._raw_last_time = 0.0
        self._learn_base: bytes | None = None
        self._amb: dict[int, dict] = {}
        self._an: dict[int, dict] = {}
        self._cool: dict[int, float] = {}
        self._next_connect = 0.0

        self._apply_cfg(cfg)

    # ------------------------- thread-safe API (GUI side) ------------------ #
    def reload(self, cfg: dict) -> None:
        self._cmds.put(("reload", cfg))

    def request_layer(self, name: str) -> None:
        self._cmds.put(("layer", name))

    def set_learn(self, on: bool) -> None:
        self._cmds.put(("learn", bool(on)))

    def set_playing(self, on: bool) -> None:
        self._cmds.put(("playing", bool(on)))

    def set_output(self, on: bool) -> None:
        self._cmds.put(("output", bool(on)))

    def set_led_test(self, leds: tuple | None) -> None:
        self._cmds.put(("led_test", leds))

    def stop(self) -> None:
        self._running = False

    # ------------------------- config ------------------------------------- #
    def _apply_cfg(self, cfg: dict) -> None:
        self._release_all()
        self.cfg = cfg
        d = cfg["device"]
        self.vid = parse_int(d["vendor_id"])
        self.pid = parse_int(d["product_id"])
        self.report_id = parse_int(d.get("input_report_id", 1), 1)
        self.led_report_id = parse_int(d.get("led_report_id", 1), 1)
        self.min_len = int(d.get("min_packet_len", 18))
        self.poll = float(d.get("poll_interval_ms", 2)) / 1000.0
        self.tap_delay = float(d.get("tap_delay_ms", 15)) / 1000.0
        self.grab_others = bool(d.get("grab_other_interfaces", True))

        m = cfg.get("midi", {})
        self.bank_size = int(m.get("bank_size", 2))
        self.cfg_total = int(m.get("total_channels", 8))
        self.auto_tracks = bool(m.get("auto_detect_tracks", True))
        self.touch_base = int(m.get("fader_touch_note_base", 104))
        self.release_s = float(m.get("fader_release_ms", 150)) / 1000.0

        lc = cfg.get("learn", {})
        self.l_btn = tuple(lc.get("button_range", [1, 5]))
        self.l_an = tuple(lc.get("analog_range", [5, 20]))
        self.l_amb = set(lc.get("ambiguous_bytes", [5]))
        self.l_min = int(lc.get("min_changes", 6))

        self.controls = [
            Ctl(cid, c.get("label", cid), c["type"], int(c["byte"]), parse_int(c.get("mask", 0xFF), 0xFF),
                int(c.get("wrap", 256)))
            for cid, c in cfg["controls"].items()
        ]
        self.buttons = [c for c in self.controls if c.type == "button"]
        self.analogs = [c for c in self.controls if c.type == "fader"]
        self.encoders = [c for c in self.controls if c.type == "encoder"]
        self.led_defs = {k: (int(v["byte"]), parse_int(v["mask"])) for k, v in cfg.get("leds", {}).items()}

        name = cfg.get("active_profile")
        if name not in cfg["profiles"]:
            name = next(iter(cfg["profiles"]))
        switched = name != self.profile_name
        self.profile_name = name
        self.profile = cfg["profiles"][name]
        layers = self.profile["layers"]
        if switched or self.layer not in layers:
            self.layer = self.profile.get("default_layer") or next(iter(layers))
        self.held_mods = []
        self.active = {}
        self.prev_leds = None
        self.layer_changed.emit(self.layer)
        self.modifiers_changed.emit([])
        self._emit_tracks()

    # ------------------------- track count / banks ------------------------- #
    @property
    def total_ch(self) -> int:
        if self.auto_tracks and self.detected_tracks:
            return self.detected_tracks
        return self.cfg_total

    def _max_offset(self) -> int:
        return max(0, ((self.total_ch - 1) // self.bank_size) * self.bank_size)

    def _check_bank_bounds(self) -> None:
        if self.bank_offset > self._max_offset():
            self.bank_offset = self._max_offset()
            self._emit_tracks()

    def _track_probe(self) -> None:
        """Background thread that supervises ``hercules_resolve.resolve_probe``, a separate process that
        asks Resolve for the audio track count and current page. It is a separate process
        on purpose: Resolve can stall scripting calls during playback, and that must never
        be able to freeze this app."""
        retry_at, warned, last_page = 0.0, False, None
        while self._running:
            now = time.monotonic()
            want_pages = bool(self.profile.get("auto_layer_by_page"))
            want = self.auto_tracks or want_pages
            proc = self._probe_proc
            if not want and proc is not None:
                proc.kill()
                self._probe_proc = proc = None
            if want and proc is None and now >= retry_at:
                try:
                    self._probe_proc = proc = subprocess.Popen(
                        [sys.executable, "-m", "hercules_resolve.resolve_probe"],
                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                        text=True, bufsize=1)
                except Exception:
                    retry_at = now + 30
            if proc is None:
                time.sleep(0.5)
                continue
            if proc.poll() is not None:
                self._probe_proc = None
                retry_at = now + 30
                continue
            try:
                ready, _, _ = select.select([proc.stdout], [], [], 1.0)
                line = proc.stdout.readline() if ready else ""
                data = json.loads(line) if line.strip() else {}
            except Exception:
                continue
            if "error" in data:
                if not warned:
                    warned = True
                    self._log("Resolve scripting unavailable (needs Resolve Studio + External scripting "
                              "enabled) - using manual track count, no auto layer switching")
                continue
            n = data.get("tracks")
            if self.auto_tracks and n and n != self.detected_tracks:
                self.detected_tracks = int(n)
                self._log(f"Resolve timeline has {n} audio tracks")
                self._emit_tracks()
            page = data.get("page")
            if want_pages and page and page != last_page:
                last_page = page
                layer = self.profile.get("page_layers", {}).get(page)
                if layer in self.profile["layers"]:
                    self._cmds.put(("layer", layer))
                    self._log(f"Resolve page: {page} -> layer {layer}")

    # ------------------------- logging / state ----------------------------- #
    def _log(self, msg: str) -> None:
        self.log_event.emit(f"[{time.strftime('%H:%M:%S')}] {msg}")

    def _emit_tracks(self) -> None:
        self.tracks_changed.emit(self.bank_offset + 1, self.bank_offset + self.bank_size)
        self.track_total_changed.emit(self.total_ch, bool(self.auto_tracks and self.detected_tracks))

    def _set_layer(self, name: str) -> None:
        if name in self.profile["layers"] and name != self.layer:
            self.layer = name
            self.layer_changed.emit(name)
            self._log(f"Layer: {name}")

    def _release_all(self) -> None:
        keys = getattr(self, "keys", None)
        for a in list(getattr(self, "active", {}).values()):
            if a and a.get("type") == "key" and a.get("mode") == "hold" and keys:
                keys.up(a.get("modifiers", []), a.get("key", ""))
        if hasattr(self, "active"):
            self.active = {}

    # ------------------------- commands ------------------------------------ #
    def _drain_commands(self) -> None:
        while True:
            try:
                cmd, arg = self._cmds.get_nowait()
            except queue.Empty:
                return
            if cmd == "reload":
                self._apply_cfg(arg)
            elif cmd == "layer":
                self._set_layer(arg)
            elif cmd == "output":
                self.output_enabled = arg
                self._log("Output to Resolve: " + ("ON" if arg else "PAUSED"))
                if not arg:
                    self._release_all()
            elif cmd == "playing":
                self.is_playing = bool(arg)
                self._log("Play state set to " + ("playing" if arg else "stopped"))
            elif cmd == "led_test":
                self.led_test = arg
            elif cmd == "learn":
                self.learn = arg
                self._learn_base = None
                self._amb.clear()
                self._an.clear()
                self._cool.clear()
                self._log("Learn mode " + ("ON (actions suspended)" if arg else "OFF"))

    # ------------------------- HID connection ------------------------------ #
    def _connect(self) -> bool:
        if hid is None:
            self.connection_changed.emit(False, "hidapi not installed (pip install hidapi)")
            return False
        try:
            devs = hid.enumerate(self.vid, self.pid)
            if not devs:
                self.connection_changed.emit(False, "Controller not found")
                return False
            target = next((d for d in devs if d.get("interface_number") == 0 or
                           (d.get("usage_page") == 1 and d.get("usage") == 4)), devs[0])
            dev = hid.device()
            dev.open_path(target["path"])
            dev.set_nonblocking(True)
        except Exception as e:
            self.connection_changed.emit(False, f"Open failed: {e}")
            return False
        self._log("HID interfaces: " + "; ".join(
            f"if{d.get('interface_number')} page={d.get('usage_page')} usage={d.get('usage')}"
            + (" [reading]" if d["path"] == target["path"] else "") for d in devs))
        # The controller also presents a HID mouse (Load A/B = clicks, joystick = cursor).
        # Opening the other interfaces and never reading them stops macOS from using them.
        self.grabbed = []
        if self.grab_others:
            for d in devs:
                if d["path"] == target["path"]:
                    continue
                try:
                    g = hid.device()
                    g.open_path(d["path"])
                    self.grabbed.append(g)
                    self._log(
                        f"Claimed interface page={d.get('usage_page')} "
                        f"usage={d.get('usage')} (blocks OS mouse input)"
                    )
                except Exception as ex:
                    self._log(f"Could not claim interface page={d.get('usage_page')} usage={d.get('usage')}: {ex}")
        self.dev = dev
        self.connected = True
        self.enc_prev.clear()
        self.an_prev.clear()
        self.btn_state.clear()
        self.stuck = None
        self.prev_leds = None
        self.connection_changed.emit(True, "Connected")
        self._log("Bridge online - controller connected")
        return True

    def _disconnect(self, reason: str = "Disconnected") -> None:
        for g in self.grabbed:
            try:
                g.close()
            except Exception:
                pass
        self.grabbed = []
        if self.dev is not None:
            try:
                self.dev.close()
            except Exception:
                pass
        if self.connected:
            self._log(reason)
        self.dev = None
        self.connected = False
        self.connection_changed.emit(False, reason)

    def _read_packets(self) -> list[bytes]:
        pkts = []
        while True:
            raw = self.dev.read(64)
            if not raw:
                break
            if len(raw) >= self.min_len and raw[0] == self.report_id:
                pkts.append(bytes(raw))
        return pkts

    # ------------------------- main loop ----------------------------------- #
    def run(self) -> None:
        self.keys = KeyOutput()
        self.midi = MidiOutput(self.cfg.get("midi", {}), self._log)
        self._open_feedback()
        threading.Thread(target=self._track_probe, daemon=True).start()
        if KeyController is None:
            self._log("pynput not installed - keyboard output disabled")
        self._log(f"Engine started. Profile '{self.profile_name}', layer '{self.layer}'")
        self.layer_changed.emit(self.layer)
        self.modifiers_changed.emit([])
        self._emit_tracks()
        try:
            while self._running:
                self._drain_commands()
                now = time.monotonic()

                if self.dev is None:
                    if now >= self._next_connect:
                        if not self._connect():
                            self._next_connect = now + 1.0
                    time.sleep(0.02)
                    continue

                try:
                    packets = self._read_packets()
                except Exception as e:
                    self._disconnect(f"Read error: {e}")
                    continue

                self._check_fader_release(now)
                self._drain_feedback()
                self._check_bank_bounds()
                self._check_shuttle(now)
                self._flush_clip(now)
                if packets:
                    padded = [p.ljust(24, b"\0") for p in packets]
                    self._process(padded, packets[-1], now)
                self._flush_raw(now)
                self._flush_learn(now)
                self._update_leds()
                if not packets:
                    time.sleep(self.poll)
        finally:
            self._release_all()
            for _slot, (ch, _) in list(self.touched.items()):
                self._midi_send("note_off", note=self.touch_base + ch, velocity=0)
            if self.dev is not None:
                self._send_leds([0, 0, 0])
                try:
                    self.dev.close()
                except Exception:
                    pass
            for g in self.grabbed:
                try:
                    g.close()
                except Exception:
                    pass
            if self._ctl_proc is not None:
                try:
                    self._ctl_proc.kill()
                except Exception:
                    pass
            if self._probe_proc is not None:
                try:
                    self._probe_proc.kill()
                except Exception:
                    pass
            for p in self.fb_ports:
                try:
                    p.close()
                except Exception:
                    pass
            if self.midi:
                self.midi.close()

    # ------------------------- packet processing --------------------------- #
    def _process(self, packets: list[bytes], raw_latest: bytes, now: float) -> None:
        latest = packets[-1]
        self._raw_pending = raw_latest

        # Buttons already reading "pressed" at connect (e.g. a bit that idles high)
        # are ignored until they have been seen released once.
        if self.stuck is None:
            first = packets[0]
            self.stuck = {c.id for c in self.buttons if first[c.byte] & c.mask}
            if self.stuck:
                self._log("Ignoring controls that read as held at connect: " + ", ".join(sorted(self.stuck)))

        for pkt in packets:
            if self.learn:
                self._learn_feed(pkt, now)
            for c in self.buttons:
                st = bool(pkt[c.byte] & c.mask)
                if c.id in self.stuck:
                    if not st:
                        self.stuck.discard(c.id)
                    continue
                if st != self.btn_state.get(c.id, False):
                    self.btn_state[c.id] = st
                    self._button_event(c, st)

        for c in self.encoders:
            net = 0
            for pkt in packets:
                v = pkt[c.byte]
                p = self.enc_prev.get(c.id)
                if p is not None and v != p:
                    net += wrap_delta(v, p, c.wrap)
                self.enc_prev[c.id] = v
            if net and not self.learn:
                self._encoder_event(c, net)

        for c in self.analogs:
            v = latest[c.byte] & c.mask
            p = self.an_prev.get(c.id)
            self.an_prev[c.id] = v
            if p is not None and p != v and not self.learn:
                self._analog_event(c, v, now, p)

    def _flush_raw(self, now: float) -> None:
        if self._raw_pending is not None and now - self._raw_last_time > 0.033:
            if self._raw_pending != self._raw_last_sent:
                self.raw_packet.emit(self._raw_pending)
                self._raw_last_sent = self._raw_pending
            self._raw_pending = None
            self._raw_last_time = now

    # ------------------------- action dispatch ----------------------------- #
    def _resolve(self, cid: str) -> dict | None:
        a, _ = resolve_binding(self.profile, self.layer, self.held_mods, cid)
        return a

    def _button_event(self, c: Ctl, pressed: bool) -> None:
        self.control_activity.emit(c.id, 1 if pressed else 0)
        if self.learn:
            return
        if pressed:
            a = self._resolve(c.id)
            if not a or a.get("type") == "none":
                return
            self.active[c.id] = a
            self._do_press(a)
        else:
            a = self.active.pop(c.id, None)
            if a:
                self._do_release(a)

    def _do_press(self, a: dict) -> None:
        t = a.get("type")
        if t == "key":
            if a.get("play_state") == "toggle":
                self.is_playing = not self.is_playing
            elif a.get("play_state") == "stop":
                self.is_playing = False
            if self.output_enabled and self.keys and a.get("key"):
                try:
                    if a.get("mode") == "hold":
                        self.keys.down(a.get("modifiers", []), a["key"])
                    else:
                        self.keys.tap(a.get("modifiers", []), a["key"], self.tap_delay)
                except Exception as e:
                    self._log(f"Key error: {e}")
            if a.get("log"):
                self._log(f"Action: {a['log']}")
        elif t == "mcu_button":
            note = MCU_BUTTON_BASE.get(a.get("kind", "mute"), 16) + self.bank_offset + int(a.get("slot", 0))
            if a.get("kind") == "solo":
                ch = self.bank_offset + int(a.get("slot", 0))
                self.solo[ch] = not self.solo.get(ch, False)
            if self.output_enabled:
                self._midi_send("note_on", note=note, velocity=127)
            if a.get("log"):
                self._log(f"Action: {a['log']}")
        elif t == "mcu_note":
            if self.output_enabled:
                self._midi_send("note_on", note=int(a.get("note", 0)), velocity=127)
            if a.get("log"):
                self._log(f"Action: {a['log']}")
        elif t == "bank":
            self._cycle_bank(int(a.get("direction", 1)))
        elif t == "layer":
            names = list(self.profile.get("layer_order") or self.profile["layers"].keys())
            names = [n for n in names if n in self.profile["layers"]] or list(self.profile["layers"])
            mode = a.get("mode", "next")
            if mode == "set":
                self._set_layer(a.get("name", ""))
            elif self.layer in names:
                i = names.index(self.layer)
                self._set_layer(names[(i + (1 if mode == "next" else -1)) % len(names)])
        elif t == "modifier":
            name = a.get("name", "")
            if name and name not in self.held_mods:
                self.held_mods.append(name)
                self.modifiers_changed.emit(list(self.held_mods))

    def _do_release(self, a: dict) -> None:
        t = a.get("type")
        if t == "key" and a.get("mode") == "hold" and self.keys:
            self.keys.up(a.get("modifiers", []), a.get("key", ""))
        elif t == "mcu_button":
            note = MCU_BUTTON_BASE.get(a.get("kind", "mute"), 16) + self.bank_offset + int(a.get("slot", 0))
            if self.output_enabled:
                self._midi_send("note_off", note=note, velocity=0)
        elif t == "mcu_note":
            if self.output_enabled:
                self._midi_send("note_off", note=int(a.get("note", 0)), velocity=0)
        elif t == "modifier":
            name = a.get("name", "")
            if name in self.held_mods:
                self.held_mods.remove(name)
                self.modifiers_changed.emit(list(self.held_mods))

    def _cycle_bank(self, direction: int) -> None:
        new = min(max(self.bank_offset + direction * self.bank_size, 0), self._max_offset())
        if new == self.bank_offset:
            self._log("Already at the " + ("last" if direction > 0 else "first") + " bank")
            return
        self.bank_offset = new
        self._emit_tracks()
        last = min(self.bank_offset + self.bank_size, self.total_ch)
        self._log(f"Active Tracks: A{self.bank_offset + 1}" +
                  (f" & A{last}" if last > self.bank_offset + 1 else "") + f" of {self.total_ch}")

    # ---- encoders ---- #
    def _encoder_event(self, c: Ctl, delta: int) -> None:
        a = self._resolve(c.id)
        if not a:
            return
        t = a.get("type")
        if t == "jog_scroll":
            self._jog_scroll(c.id, a, delta)
        elif t == "jog_shuttle":
            self._shuttle(c.id, a, delta)
        elif t == "clip_zoom":
            self._clip_zoom(c.id, a, delta)
        elif t == "mcu_vpot" and self.output_enabled:
            ch = self.bank_offset + int(a.get("slot", 0))
            if ch < self.total_ch:
                mag = min(abs(delta), 63)
                self._midi_send("control_change", channel=0, control=16 + ch,
                                value=mag if delta > 0 else 64 + mag)
        elif t == "midi_cc" and self.output_enabled:
            mag = min(abs(delta), 63)
            self._midi_send("control_change", channel=int(a.get("channel", 1)) - 1,
                            control=int(a.get("cc", 0)), value=64 + (mag if delta > 0 else -mag))
        elif t == "key" and self.output_enabled and self.keys and a.get("key"):
            for _ in range(min(abs(delta), 8)):
                self.keys.tap(a.get("modifiers", []), a["key"])

    def _shuttle(self, cid: str, a: dict, delta: int) -> None:
        """Speed-Editor-style shuttle: spinning ramps J/L speed, stopping the wheel stops playback."""
        st = self.shuttle.setdefault(cid, {"level": 0, "acc": 0, "last": 0.0, "a": a})
        st["a"], st["last"] = a, time.monotonic()
        st["acc"] += delta
        tpl = max(1, int(a.get("ticks_per_level", 2)))
        steps = int(st["acc"] / tpl)
        st["acc"] -= steps * tpl
        if not steps:
            return
        ml = int(a.get("max_level", 3))
        old = st["level"]
        new = max(-ml, min(ml, old + steps))
        if new == old:
            return
        st["level"] = new
        self.is_playing = new != 0
        if not (self.output_enabled and self.keys):
            return
        fwd, back, stop = a.get("forward", "l"), a.get("backward", "j"), a.get("stop", "k")
        try:
            if new == 0 or (old != 0 and (old > 0) != (new > 0)):
                self.keys.tap([], stop)
                old = 0
            if new > 0:
                key = fwd if new > old else back
            elif new < 0:
                key = back if new < old else fwd
            else:
                key = None
            for _ in range(abs(new - old) if key else 0):
                self.keys.tap([], key)
        except Exception as ex:
            self._log(f"Key error: {ex}")

    def _check_shuttle(self, now: float) -> None:
        for st in self.shuttle.values():
            if st["level"] != 0 and now - st["last"] > int(st["a"].get("idle_ms", 350)) / 1000.0:
                st["level"], st["acc"] = 0, 0
                self.is_playing = False
                if self.output_enabled and self.keys:
                    self.keys.tap([], st["a"].get("stop", "k"))

    def _jog_scroll(self, cid: str, a: dict, delta: int) -> None:
        if a.get("invert"):
            delta = -delta
        acc = self.enc_acc.get(cid, 0) + delta
        tps = max(1, int(a.get("ticks_per_step", 1)))
        steps = int(acc / tps)
        self.enc_acc[cid] = acc - steps * tps
        if steps == 0 or not self.output_enabled or not self.keys:
            return
        mm = a.get("multiplier_modifier")
        mag = abs(steps) * (int(a.get("shift_multiplier", 1)) if mm and mm in self.held_mods else 1)
        key = a.get("forward") if steps > 0 else a.get("backward")
        if not key:
            return
        mods = list(a.get("modifiers", []))
        thr = a.get("fast_threshold") or None
        if thr and mag > thr:
            mods += [m for m in a.get("fast_modifiers", []) if m not in mods]
            count = 1
        else:
            count = min(mag, int(a.get("max_repeat", 8)))
        try:
            for _ in range(count):
                self.keys.tap(mods, key)          # no sleeps: zero added latency
        except Exception as e:
            self._log(f"Key error: {e}")
            return
        # Frame-stepping in Resolve pauses playback, so keep our idea of "playing" in step with it
        if count and self.is_playing and a.get("pauses_play", True):
            self.is_playing = False
            self._log("Jog paused playback")

    # ---- analog ---- #
    def _analog_event(self, c: Ctl, v: int, now: float, prev: int | None = None) -> None:
        a = self._resolve(c.id)
        if not a:
            return
        t = a.get("type")
        if t == "mcu_fader":
            self._mcu_fader(int(a.get("slot", 0)), v, now)
        elif t == "fader_steps":
            self._fader_steps(c.id, a, v, prev)
        elif t == "clip_prop":
            self._clip_prop(c.id, a, v)
        elif t == "midi_cc" and self.output_enabled:
            self._midi_send("control_change", channel=int(a.get("channel", 1)) - 1,
                            control=int(a.get("cc", 0)), value=v >> 1)

    # ------------------------- clip transform via Resolve scripting -------- #
    def _ctl_send(self, msg: dict) -> None:
        now = time.monotonic()
        proc = self._ctl_proc
        if proc is None or proc.poll() is not None:
            if now < self._ctl_retry:
                return
            try:
                proc = subprocess.Popen(
                    [sys.executable, "-m", "hercules_resolve.resolve_ctl"],
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
                os.set_blocking(proc.stdin.fileno(), False)     # never let a busy Resolve block us
            except Exception:
                self._ctl_retry = now + 5
                return
            self._ctl_proc = proc
            threading.Thread(target=self._ctl_reader, args=(proc,), daemon=True).start()
        try:
            proc.stdin.write((json.dumps(msg) + "\n").encode())
        except BrokenPipeError:
            self._ctl_proc, self._ctl_retry = None, now + 3
        except Exception:
            pass          # pipe full: Resolve is busy (e.g. playing); this update is dropped

    def _ctl_reader(self, proc) -> None:
        for line in iter(proc.stdout.readline, b""):
            try:
                d = json.loads(line)
            except Exception:
                continue
            if "info" in d:
                self._log("Clip control: " + str(d["info"]))
            elif "error" in d and not self._ctl_warned:
                self._ctl_warned = True
                self._log("Clip control: " + str(d["error"]))

    def _queue_clip(self, cid: str, msg: dict) -> None:
        old = self._clip_pending.get(cid)
        if old and old["op"] == "zoom" and msg["op"] == "zoom":
            old["factor"] *= msg["factor"]
        else:
            self._clip_pending[cid] = msg

    def _flush_clip(self, now: float) -> None:
        if self._clip_pending and now - self._clip_last >= 0.04:
            for msg in self._clip_pending.values():
                self._ctl_send(msg)
            self._clip_pending.clear()
            self._clip_last = now

    def _clip_zoom(self, cid: str, a: dict, delta: int) -> None:
        if not self.output_enabled:
            return
        if a.get("invert"):
            delta = -delta
        factor = (1.0 + float(a.get("factor_pct", 2)) / 100.0) ** delta
        self._queue_clip(cid, {"op": "zoom", "factor": factor, "smooth": float(a.get("smooth", 35)) / 100.0})

    def _clip_prop(self, cid: str, a: dict, v: int) -> None:
        if not self.output_enabled:
            return
        lo, hi = float(a.get("min", -1000)), float(a.get("max", 1000))
        val = lo + (hi - lo) * (v / 255.0)
        if a.get("prop") in ("Pan", "Tilt", "RotationAngle") and abs(v - 127.5) <= 6:
            val = 0.0                                   # centre detent = neutral
        self._queue_clip(cid, {"op": "set", "cid": cid, "prop": a.get("prop", "Pan"), "value": round(val, 3),
                               "range": abs(hi - lo) or 1.0, "pickup": bool(a.get("pickup", True)),
                               "smooth": float(a.get("smooth", 35)) / 100.0})

    def _fader_steps(self, cid: str, a: dict, v: int, prev: int | None) -> None:
        """Use a fader like a stepped control: every `units_per_step` of travel sends one key
        press (e.g. timeline zoom in/out). Optionally jumps to 'fit' at the minimum end."""
        if prev is None or not (self.output_enabled and self.keys):
            return
        try:
            if a.get("fit_at_min") and v <= 2 < prev:
                self.an_acc[cid] = 0
                self.keys.tap(["shift"], "z")             # Resolve: Zoom to Fit
                return
            delta = -(v - prev) if a.get("invert") else (v - prev)
            acc = self.an_acc.get(cid, 0) + delta
            ups = max(1, int(a.get("units_per_step", 12)))
            steps = int(acc / ups)
            self.an_acc[cid] = acc - steps * ups
            if not steps:
                return
            if steps > 0:
                key, mods = a.get("up_key", "="), a.get("up_modifiers", ["cmd"])
            else:
                key, mods = a.get("down_key", "-"), a.get("down_modifiers", ["cmd"])
            for _ in range(min(abs(steps), 8)):
                self.keys.tap(list(mods), key)
        except Exception as ex:
            self._log(f"Key error: {ex}")

    def _mcu_fader(self, slot: int, v255: int, now: float) -> None:
        ch = self.bank_offset + slot
        if ch >= self.total_ch or not self.output_enabled:
            return
        if slot not in self.touched:
            self._midi_send("note_on", note=self.touch_base + ch, velocity=127)
            self.touched[slot] = [ch, now]
        v14 = int(v255 / 255.0 * 16383)
        self._midi_send("pitchwheel", channel=ch, pitch=v14 - 8192)
        self.touched[slot][1] = now
        if now - self.fader_log.get(slot, 0.0) > 0.2:
            self.fader_log[slot] = now
            self.fader_moved.emit(slot, ch, int(v255 / 255.0 * 100))

    def _check_fader_release(self, now: float) -> None:
        for slot in list(self.touched):
            ch, last = self.touched[slot]
            if now - last > self.release_s:
                self._midi_send("note_off", note=self.touch_base + ch, velocity=0)
                del self.touched[slot]

    def _midi_send(self, kind: str, **kw) -> None:
        if self.midi and mido is not None:
            self.midi.send(mido.Message(kind, **kw))

    # ------------------------- MIDI feedback from Resolve ------------------ #
    def _open_feedback(self) -> None:
        if mido is None:
            return
        m = self.cfg.get("midi", {})
        name = m.get("feedback_port_name", "Hercules Resolve MCU In")

        def mk(tag):
            return lambda msg: self._fb.put((tag, msg))

        try:
            self.fb_ports.append(mido.open_input(name, virtual=True, callback=mk("virtual")))
            self._log(f"Listening for Resolve feedback on virtual port '{name}'")
        except Exception as ex:
            self._log(f"Feedback port error: {ex}")
        if m.get("use_iac", True):
            for n in mido.get_input_names():
                if "IAC" in n:
                    try:
                        self.fb_ports.append(mido.open_input(n, callback=mk("iac")))
                        self._log(f"Listening for Resolve feedback on '{n}'")
                        break
                    except Exception:
                        pass

    def _drain_feedback(self) -> None:
        while True:
            try:
                tag, msg = self._fb.get_nowait()
            except queue.Empty:
                return
            if msg.type in ("note_on", "note_off") and msg.note in (93, 94):
                on = msg.type == "note_on" and msg.velocity > 0
                playing = self.is_playing
                if msg.note == 94:          # MCU Play LED
                    playing = on
                elif on:                    # MCU Stop LED
                    playing = False
                if playing != self.is_playing:
                    self.is_playing = playing
                    self._log("Resolve feedback: " + ("playing" if playing else "stopped"))
            elif (tag == "virtual" and msg.type in ("note_on", "note_off") and 8 <= msg.note <= 15):
                # MCU solo LED for strip (note-8); IAC is skipped because our own presses loop back there
                on = msg.type == "note_on" and msg.velocity > 0
                if self.solo.get(msg.note - 8, False) != on:
                    self.solo[msg.note - 8] = on
                    self._log(f"Resolve feedback: strip {msg.note - 7} solo {'on' if on else 'off'}")
            elif (self._fb_logged < 8 and msg.type != "pitchwheel"
                  and not (msg.type in ("note_on", "note_off") and (msg.note < 32 or 104 <= msg.note < 112))):
                self._fb_logged += 1
                self._log(f"MIDI in: {msg}")

    # ------------------------- LEDs ---------------------------------------- #
    def _eval(self, c: dict) -> bool:
        if "any" in c:
            return any(self._eval(x) for x in c["any"])
        if "all" in c:
            return all(self._eval(x) for x in c["all"])
        if "not" in c:
            return not self._eval(c["not"])
        if "control" in c:
            return self.btn_state.get(c["control"], False)
        if "state" in c:
            return bool(getattr(self, c["state"], False))
        if "layer" in c:
            return self.layer == c["layer"]
        if "modifier" in c:
            return c["modifier"] in self.held_mods
        if "solo" in c:      # solo state of strip slot N in the current bank
            return self.solo.get(self.bank_offset + int(c["solo"]), False)
        return bool(c.get("always"))

    def _update_leds(self) -> None:
        if self.led_test is not None:
            target = list(self.led_test)
        else:
            target = [0, 0, 0]
            now = time.monotonic()
            for rule in self.profile.get("led_rules", []):
                d = self.led_defs.get(rule.get("led"))
                if d and self._eval(rule.get("when", {})):
                    if rule.get("blink") and int(now / (float(rule.get("blink_ms", 400)) / 1000.0)) % 2:
                        continue
                    target[d[0]] |= d[1]
        if target != self.prev_leds:
            self.prev_leds = target
            self._send_leds(target)
            self.leds_changed.emit(*target)

    def _send_leds(self, b: list[int]) -> None:
        if self.dev is None:
            return
        try:
            self.dev.write([self.led_report_id, b[0], b[1], b[2]])
        except Exception:
            try:
                self.dev.write([0x00, b[0], b[1], b[2]])
            except Exception:
                pass

    # ------------------------- learn mode ---------------------------------- #
    def _learn_feed(self, pkt: bytes, now: float) -> None:
        base = self._learn_base
        self._learn_base = pkt
        if base is None:
            return
        known_enc = {c.byte for c in self.encoders}
        for i in range(1, min(len(pkt), 24)):
            old, new = base[i], pkt[i]
            if old == new or now < self._cool.get(i, 0.0):
                continue
            if i in self.l_amb:
                st = self._amb.setdefault(i, {"vals": {old}, "last": now, "first": (old, new)})
                st["vals"].add(new)
                st["last"] = now
            elif self.l_btn[0] <= i <= self.l_btn[1]:
                rise = new & ~old & 0xFF
                for bit in range(8):
                    if rise & (1 << bit):
                        self.learn_captured.emit({"kind": "button", "byte": i, "mask": 1 << bit})
            elif self.l_an[0] <= i <= self.l_an[1]:
                st = self._an.setdefault(i, {"n": 0, "wrap": False, "last": now})
                st["n"] += 1
                st["last"] = now
                if abs(new - old) > 100:
                    st["wrap"] = True
                if st["n"] >= self.l_min:
                    kind = "encoder" if (st["wrap"] or i in known_enc) else "fader"
                    self.learn_captured.emit({"kind": kind, "byte": i, "mask": 0xFF})
                    self._an.pop(i, None)
                    self._cool[i] = now + 1.0

    def _flush_learn(self, now: float) -> None:
        if not self.learn:
            return
        for i, st in list(self._amb.items()):
            if now - st["last"] < 0.3:
                continue
            old, new = st["first"]
            rise = new & ~old & 0xFF
            if len(st["vals"]) <= 2 and rise and bin(rise).count("1") == 1:
                self.learn_captured.emit({"kind": "button", "byte": i, "mask": rise})
            elif len(st["vals"]) > 2:
                self.learn_captured.emit({"kind": "fader", "byte": i, "mask": 0xFF})
                self._cool[i] = now + 1.0
            del self._amb[i]
        for i, st in list(self._an.items()):
            if now - st["last"] > 1.0:
                del self._an[i]
