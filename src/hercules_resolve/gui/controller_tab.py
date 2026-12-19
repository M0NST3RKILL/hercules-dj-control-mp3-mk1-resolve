"""Controller tab: picture of the unit, click a control, pick what it does."""
from __future__ import annotations

import copy

from PyQt6.QtCore import Qt
from PyQt6.QtWidgets import (
    QCheckBox,
    QGroupBox,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QListWidgetItem,
    QPushButton,
    QSpinBox,
    QVBoxLayout,
    QWidget,
)

from ..engine import describe_action, parse_int, resolve_binding
from .action_editor import ALLOWED, ActionEditor
from .common import GLOBAL, known_modifiers, scope_table
from .controller_view import DRAWN_IDS, ControllerView, PresetList, short_label
from .presets import PRESET_BY_KEY, PRESETS


# --------------------------------------------------------------------------- #
# Dashboard
# --------------------------------------------------------------------------- #
class ControllerTab(QWidget):
    """Picture of the controller: click a control, then pick what it does."""

    def __init__(self, win):
        super().__init__()
        self.win = win
        self.scope = win.store.profile().get("default_layer", "")
        self.mod = None
        self.sel = None
        self.tr_a, self.tr_b, self.total, self.detected = 1, 2, 8, False
        self.layer_btns: list[QPushButton] = []
        self.mod_btns: list[QPushButton] = []

        root = QVBoxLayout(self)
        root.setContentsMargins(10, 8, 10, 8)
        root.setSpacing(8)

        def caption(text):
            c = QLabel(text)
            c.setProperty("role", "caption")
            return c

        # --- row 1: which layer am I editing? ---
        row1 = QHBoxLayout()
        row1.addWidget(caption("Layer"))
        self.layer_row = QHBoxLayout()
        self.layer_row.setSpacing(6)
        row1.addLayout(self.layer_row)
        row1.addStretch()
        self.follow = QCheckBox("Follow controller")
        self.follow.setToolTip("Switch the view when you change layer or hold a modifier on the controller")
        self.follow.setChecked(True)
        reset_play = QPushButton("Reset play state")
        reset_play.setToolTip("Tell the controller Resolve is stopped (fixes Play/Cue LEDs and the Play button "
                              "if they get out of step)")
        reset_play.clicked.connect(lambda: win.worker.set_playing(False))
        learn = QPushButton("Learn new control…")
        learn.clicked.connect(win.open_learn)
        for w in (self.follow, reset_play, learn):
            row1.addWidget(w)
        root.addLayout(row1)

        # --- row 2: while holding which modifier? + live status ---
        row2 = QHBoxLayout()
        row2.addWidget(caption("Holding"))
        self.mod_row = QHBoxLayout()
        self.mod_row.setSpacing(6)
        row2.addLayout(self.mod_row)
        row2.addStretch()
        self.layer_lbl = QLabel("Controller layer: —")
        self.mod_lbl = QLabel("Holding: nothing")
        for w in (self.layer_lbl, self.mod_lbl):
            w.setProperty("role", "accent")
        row2.addWidget(self.layer_lbl)
        row2.addSpacing(14)
        row2.addWidget(self.mod_lbl)
        root.addLayout(row2)

        # --- body: photo (as wide as it needs) + editor (takes the rest) ---
        body = QHBoxLayout()
        body.setSpacing(16)
        self.view = ControllerView()
        self.view.selected.connect(self.select)
        self.view.preset_dropped.connect(self.assign_preset)
        body.addWidget(self.view, 100)

        side = QWidget()
        side.setMinimumWidth(340)
        sl = QVBoxLayout(side)
        sl.setContentsMargins(0, 0, 0, 0)
        sl.setSpacing(8)
        self.sel_title = QLabel("Click a control on the picture")
        self.sel_title.setProperty("role", "title")
        self.sel_sub = QLabel("")
        self.sel_sub.setProperty("role", "muted")
        self.sel_sub.setWordWrap(True)
        self.sel_now = QLabel("")
        self.sel_now.setWordWrap(True)
        sl.addWidget(self.sel_title)
        sl.addWidget(self.sel_sub)
        sl.addWidget(self.sel_now)
        self.editor = ActionEditor(ALLOWED["button"])
        sl.addWidget(self.editor)
        br = QHBoxLayout()
        self.apply_btn = QPushButton("Apply to this control")
        self.apply_btn.setProperty("role", "primary")
        self.clear_btn = QPushButton("Clear")
        self.apply_btn.clicked.connect(self.apply)
        self.clear_btn.clicked.connect(self.clear)
        self.apply_btn.setEnabled(False)
        self.clear_btn.setEnabled(False)
        br.addWidget(self.apply_btn, 2)
        br.addWidget(self.clear_btn, 1)
        sl.addLayout(br)

        lib = QGroupBox("Action library: double-click, or drag onto the picture")
        ll = QVBoxLayout(lib)
        self.search = QLineEdit()
        self.search.setPlaceholderText("Search actions…")
        self.search.textChanged.connect(self._filter_presets)
        self.presets = PresetList()
        for p in PRESETS:
            it = QListWidgetItem(f"{p['cat']} · {p['title']}")
            it.setData(Qt.ItemDataRole.UserRole, p["key"])
            self.presets.addItem(it)
        self.presets.itemDoubleClicked.connect(
            lambda it: self.assign_preset(self.sel, it.data(Qt.ItemDataRole.UserRole)) if self.sel else None)
        ll.addWidget(self.search)
        ll.addWidget(self.presets)
        sl.addWidget(lib, 1)
        body.addWidget(side, 1)
        root.addLayout(body, 1)

        # --- bottom strip: spare controls + Resolve connection settings ---
        bottom = QHBoxLayout()
        self.other_box = QGroupBox("Other controls")
        self.other_layout = QHBoxLayout(self.other_box)
        bottom.addWidget(self.other_box, 1)

        rb = QGroupBox("Resolve")
        rl = QHBoxLayout(rb)
        self.trk_lbl = QLabel("Tracks: A1 & A2 of 8")
        self.total_spin = QSpinBox()
        self.total_spin.setRange(2, 64)
        self.total_spin.setToolTip("Number of timeline audio tracks (used when auto-detect is off or unavailable)")
        self.auto_cb = QCheckBox("Auto-detect tracks")
        self.auto_cb.setToolTip("Ask Resolve for the track count (needs Resolve Studio with external scripting on)")
        self.page_cb = QCheckBox("Auto layer by page")
        self.page_cb.setToolTip("Switch layers when you change Resolve's page (Edit/Cut/Fairlight). "
                                "Needs Resolve Studio with external scripting on.")
        self.total_spin.valueChanged.connect(self._track_cfg_changed)
        self.auto_cb.toggled.connect(self._track_cfg_changed)
        self.page_cb.toggled.connect(self._page_cfg_changed)
        for w in (self.trk_lbl, QLabel("Total"), self.total_spin, self.auto_cb, self.page_cb):
            rl.addWidget(w)
        bottom.addWidget(rb)
        root.addLayout(bottom)

        self.rebuild()

    # ------------------------------------------------------------------ #
    # helpers
    # ------------------------------------------------------------------ #
    def _layers(self):
        return self.win.store.layer_names()

    def _scope_valid(self):
        return self.scope == GLOBAL or self.scope in self.win.store.profile()["layers"]

    def _mod_arg(self):
        return self.mod if self.scope != GLOBAL else None

    @staticmethod
    def _clear_layout(lay):
        while lay.count():
            w = lay.takeAt(0).widget()
            if w:
                w.deleteLater()

    def _toggle_btn(self, text, checked, fn):
        b = QPushButton(text)
        b.setCheckable(True)
        b.setChecked(checked)
        b.clicked.connect(fn)
        return b

    # ------------------------------------------------------------------ #
    # rebuild / refresh
    # ------------------------------------------------------------------ #
    def rebuild(self):
        store = self.win.store
        prof = store.profile()
        names = self._layers()
        if not self._scope_valid():
            self.scope = names[0]
        mods = known_modifiers(prof)
        if self.mod not in mods:
            self.mod = None

        self._clear_layout(self.layer_row)
        self.layer_btns = []
        for n in names + [GLOBAL]:
            b = self._toggle_btn("Global" if n == GLOBAL else n, n == self.scope,
                                 lambda _, n=n: self._pick_scope(n))
            self.layer_row.addWidget(b)
            self.layer_btns.append(b)
            b.scope_val = n

        self._clear_layout(self.mod_row)
        self.mod_btns = []
        for m in [None] + mods:
            b = self._toggle_btn("Normal" if m is None else m, m == self.mod,
                                 lambda _, m=m: self._pick_mod(m))
            b.mod_val = m
            self.mod_row.addWidget(b)
            self.mod_btns.append(b)
        for b in self.mod_btns:
            b.setEnabled(self.scope != GLOBAL)

        self._clear_layout(self.other_layout)
        for cid, c in store.data["controls"].items():
            if cid in DRAWN_IDS:
                continue
            b = QPushButton(c["label"])
            b.clicked.connect(lambda _, k=cid: self.select(k))
            self.other_layout.addWidget(b)
        self.other_layout.addStretch()

        self.view.set_led_defs({k: (int(v["byte"]), parse_int(v["mask"]))
                                for k, v in store.data.get("leds", {}).items()})
        mc = store.data.get("midi", {})
        for w, f in ((self.total_spin, lambda: self.total_spin.setValue(int(mc.get("total_channels", 8)))),
                     (self.auto_cb, lambda: self.auto_cb.setChecked(bool(mc.get("auto_detect_tracks", True))))):
            w.blockSignals(True)
            f()
            w.blockSignals(False)
        self.page_cb.blockSignals(True)
        self.page_cb.setChecked(bool(prof.get("auto_layer_by_page")))
        self.page_cb.blockSignals(False)
        if self.sel and self.sel not in store.data["controls"]:
            self.sel = None
            self.view.sel = None
            self.apply_btn.setEnabled(False)
            self.clear_btn.setEnabled(False)
        self.refresh()
        if self.sel:
            self._load_editor()

    def _sync_buttons(self):
        for b in self.layer_btns:
            b.setChecked(b.scope_val == self.scope)
        for b in self.mod_btns:
            b.setChecked(b.mod_val == self.mod)
            b.setEnabled(self.scope != GLOBAL)

    def refresh(self):
        store = self.win.store
        prof = store.profile()
        if not self._scope_valid():
            return
        tbl = scope_table(prof, self.scope, self._mod_arg())
        state, tips = {}, {}
        for cid, c in store.data["controls"].items():
            own = tbl.get(cid)
            if own is not None:
                a, kind, src = own, "own", ""
            elif self.scope == GLOBAL:
                a, kind, src = None, "none", ""
            else:
                a, src = resolve_binding(prof, self.scope, [self._mod_arg()] if self._mod_arg() else [], cid)
                kind = "inherited" if a else "none"
            state[cid] = (short_label(a), kind)
            tips[cid] = (f"{c['label']}\nbyte {c['byte']} / {c['mask']}\n{describe_action(a)}"
                         + (f"\n(inherited from {src})" if kind == "inherited" else ""))
        self.view.set_state(state, tips)

    # ------------------------------------------------------------------ #
    # scope / modifier selection
    # ------------------------------------------------------------------ #
    def _pick_scope(self, name):
        self.follow.setChecked(False)
        self.scope = name
        self._sync_buttons()
        self.refresh()
        if self.sel:
            self._load_editor()

    def _pick_mod(self, m):
        self.follow.setChecked(False)
        self.mod = m
        self._sync_buttons()
        self.refresh()
        if self.sel:
            self._load_editor()

    # ------------------------------------------------------------------ #
    # selecting / editing a control
    # ------------------------------------------------------------------ #
    def select(self, cid):
        self.sel = cid
        self.view.sel = cid
        self.view.update()
        self._load_editor()

    def _load_editor(self):
        store = self.win.store
        c = store.data["controls"].get(self.sel)
        if not c or not self._scope_valid():
            return
        prof = store.profile()
        tbl = scope_table(prof, self.scope, self._mod_arg())
        own = tbl.get(self.sel)
        eff, src = (own, "this layer") if own is not None else (
            (None, "") if self.scope == GLOBAL else
            resolve_binding(prof, self.scope, [self._mod_arg()] if self._mod_arg() else [], self.sel))
        where = ("Global" if self.scope == GLOBAL else self.scope) + (f" + {self.mod}" if self._mod_arg() else "")
        self.sel_title.setText(c["label"])
        self.sel_sub.setText(f"{c['type']} · byte {c['byte']} / {c['mask']} · editing: {where}")
        self.sel_now.setText("Now: " + describe_action(eff) + (f"  (from {src})" if own is None and eff else ""))
        self.editor.set_allowed(ALLOWED[c["type"]])
        self.editor.set_action(own)
        self.apply_btn.setEnabled(True)
        self.clear_btn.setEnabled(own is not None)

    def apply(self):
        if not self.sel or not self._scope_valid():
            return
        tbl = scope_table(self.win.store.profile(), self.scope, self._mod_arg())
        tbl[self.sel] = self.editor.action()
        self.win.apply_changes()

    def clear(self):
        if not self.sel or not self._scope_valid():
            return
        scope_table(self.win.store.profile(), self.scope, self._mod_arg()).pop(self.sel, None)
        self.win.apply_changes()

    def assign_preset(self, cid, key):
        p = PRESET_BY_KEY.get(key)
        c = self.win.store.data["controls"].get(cid)
        if not p or not c or not self._scope_valid():
            return
        if p["ctype"] != c["type"]:
            self.sel_now.setText(f"'{p['title']}' is for {p['ctype']} controls, "
                                 f"but {c['label']} is a {c['type']}.")
            return
        scope_table(self.win.store.profile(), self.scope, self._mod_arg())[cid] = copy.deepcopy(p["action"])
        self.sel = cid
        self.view.sel = cid
        self.win.apply_changes()

    def _filter_presets(self, text):
        t = text.lower().strip()
        for i in range(self.presets.count()):
            it = self.presets.item(i)
            it.setHidden(bool(t) and t not in it.text().lower())

    # ------------------------------------------------------------------ #
    # live signals from the engine
    # ------------------------------------------------------------------ #
    def set_layer(self, name):
        self.layer_lbl.setText(f"Controller layer: {name}")
        if self.follow.isChecked() and name in self.win.store.profile()["layers"] and name != self.scope:
            self.scope = name
            self._sync_buttons()
            self.refresh()
            if self.sel:
                self._load_editor()

    def set_mods(self, mods):
        self.mod_lbl.setText("Holding: " + (", ".join(mods) or "nothing"))
        if self.follow.isChecked() and self.scope != GLOBAL:
            new = mods[-1] if mods else None
            if new != self.mod:
                self.mod = new
                self._sync_buttons()
                self.refresh()
                if self.sel:
                    self._load_editor()

    def activity(self, cid, v):
        self.view.set_pressed(cid, bool(v))

    def fader(self, slot, ch, pct):
        if slot < 2:
            self.view.set_pct("vol_a" if slot == 0 else "vol_b", pct)

    def set_leds(self, b0, b1, b2):
        self.view.set_leds(b0, b1, b2)

    def set_tracks(self, a, b):
        self.tr_a, self.tr_b = a, b
        self._update_trk()

    def set_total(self, total, detected):
        self.total, self.detected = total, detected
        self._update_trk()

    def _update_trk(self):
        b = min(self.tr_b, self.total)
        txt = f"A{self.tr_a}" + (f" & A{b}" if b > self.tr_a else "") + f" of {self.total}"
        self.trk_lbl.setText("Tracks: " + txt + (" (from Resolve)" if self.detected else ""))

    def _page_cfg_changed(self, on):
        self.win.store.profile()["auto_layer_by_page"] = bool(on)
        self.win.apply_changes()

    def _track_cfg_changed(self, *_):
        mc = self.win.store.data.setdefault("midi", {})
        mc["total_channels"] = self.total_spin.value()
        mc["auto_detect_tracks"] = self.auto_cb.isChecked()
        self.win.apply_changes()

