"""LED tab: LED tester and feedback rules."""
from __future__ import annotations

from PyQt6.QtWidgets import (
    QAbstractItemView,
    QCheckBox,
    QComboBox,
    QGridLayout,
    QGroupBox,
    QHBoxLayout,
    QHeaderView,
    QLabel,
    QLineEdit,
    QMessageBox,
    QPushButton,
    QTableWidget,
    QTableWidgetItem,
    QVBoxLayout,
    QWidget,
)

from ..engine import describe_cond, hex_str, parse_int
from .common import known_modifiers


# --------------------------------------------------------------------------- #
# LED matrix tester + rules
# --------------------------------------------------------------------------- #
class LedTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win = win
        root = QVBoxLayout(self)

        top = QHBoxLayout()
        self.test = QCheckBox("Test mode (override LED rules, drive LEDs from the checkboxes)")
        self.test.toggled.connect(self.push)
        top.addWidget(self.test)
        for text, val in (("All on", 1), ("All off", 0)):
            b = QPushButton(text)
            b.clicked.connect(lambda _, v=val: self.set_all(v))
            top.addWidget(b)
        top.addStretch()
        root.addLayout(top)

        self.boxes: list[list[QCheckBox]] = []
        grid = QGridLayout()
        for byte in range(3):
            grid.addWidget(QLabel(f"b{byte}"), byte, 0)
            row = []
            for col, bit in enumerate(range(7, -1, -1)):
                cb = QCheckBox(f"0x{1 << bit:02X}")
                cb.toggled.connect(self.push)
                grid.addWidget(cb, byte, col + 1)
                row.append(cb)
            self.boxes.append(row)
        gb = QGroupBox("LED bits")
        gb.setLayout(grid)
        root.addWidget(gb)

        nb = QGroupBox("Name the single checked LED")
        nl = QHBoxLayout(nb)
        self.led_id, self.led_label = QLineEdit(), QLineEdit()
        self.led_id.setPlaceholderText("id e.g. rec_a")
        self.led_label.setPlaceholderText("label e.g. Record A")
        save = QPushButton("Save LED")
        save.clicked.connect(self.save_led)
        nl.addWidget(self.led_id)
        nl.addWidget(self.led_label)
        nl.addWidget(save)
        root.addWidget(nb)

        rb = QGroupBox("Feedback rules (LED follows a condition)")
        rl = QVBoxLayout(rb)
        form = QHBoxLayout()
        self.r_led, self.r_kind, self.r_param = QComboBox(), QComboBox(), QComboBox()
        self.r_param.setEditable(True)
        for lbl, k in (
            ("Control held", "control"), ("Playing", "state"), ("Stopped", "stopped"),
            ("Layer active", "layer"), ("Modifier held", "modifier"), ("Always on", "always"),
        ):
            self.r_kind.addItem(lbl, k)
        self.r_kind.currentIndexChanged.connect(self.fill_params)
        self.r_blink = QCheckBox("Blink")
        add = QPushButton("Add rule")
        add.clicked.connect(self.add_rule)
        for w in (QLabel("LED"), self.r_led, QLabel("when"), self.r_kind, self.r_param, self.r_blink, add):
            form.addWidget(w)
        rl.addLayout(form)
        self.rules = QTableWidget(0, 2)
        self.rules.setHorizontalHeaderLabels(["LED", "Condition"])
        self.rules.horizontalHeader().setSectionResizeMode(1, QHeaderView.ResizeMode.Stretch)
        self.rules.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.rules.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.rules.verticalHeader().hide()
        rl.addWidget(self.rules)
        dele = QPushButton("Delete selected rule")
        dele.clicked.connect(self.del_rule)
        rl.addWidget(dele)
        root.addWidget(rb)
        self.rebuild()

    # --- tester ---
    def bytes(self):
        out = []
        for row in self.boxes:
            v = 0
            for col, cb in enumerate(row):
                if cb.isChecked():
                    v |= 1 << (7 - col)
            out.append(v)
        return out

    def push(self, *_):
        self.win.worker.set_led_test(tuple(self.bytes()) if self.test.isChecked() else None)

    def set_all(self, v):
        for row in self.boxes:
            for cb in row:
                cb.blockSignals(True)
                cb.setChecked(bool(v))
                cb.blockSignals(False)
        self.push()

    def save_led(self):
        sel = [(b, 1 << (7 - c)) for b, row in enumerate(self.boxes) for c, cb in enumerate(row) if cb.isChecked()]
        lid = self.led_id.text().strip()
        if len(sel) != 1 or not lid:
            QMessageBox.information(self, "Save LED", "Check exactly one LED bit and enter an id.")
            return
        self.win.store.data.setdefault("leds", {})[lid] = {
            "label": self.led_label.text().strip() or lid, "byte": sel[0][0], "mask": hex_str(sel[0][1])}
        self.win.apply_changes()

    # --- rules ---
    def rebuild(self):
        data = self.win.store.data
        self.r_led.clear()
        for k, v in data.get("leds", {}).items():
            self.r_led.addItem(f"{k} — {v['label']}", k)
        self.fill_params()
        self.refresh_rules()
        for byte, row in enumerate(self.boxes):
            for col, cb in enumerate(row):
                mask = 1 << (7 - col)
                names = [v["label"] for v in data.get("leds", {}).values()
                         if int(v["byte"]) == byte and parse_int(v["mask"]) == mask]
                cb.setText(f"0x{mask:02X}" + (f"  {names[0]}" if names else ""))

    def fill_params(self):
        k = self.r_kind.currentData()
        prof = self.win.store.profile()
        self.r_param.clear()
        if k == "control":
            self.r_param.addItems(list(self.win.store.data["controls"]))
        elif k == "state":
            self.r_param.addItem("is_playing")
        elif k == "layer":
            self.r_param.addItems(list(prof["layers"]))
        elif k == "modifier":
            self.r_param.addItems(known_modifiers(prof))
        self.r_param.setEnabled(k not in ("always", "stopped"))

    def refresh_rules(self):
        rules = self.win.store.profile().get("led_rules", [])
        self.rules.setRowCount(len(rules))
        for r, rule in enumerate(rules):
            self.rules.setItem(r, 0, QTableWidgetItem(rule["led"]))
            cond_text = describe_cond(rule["when"]) + ("  (blinking)" if rule.get("blink") else "")
            self.rules.setItem(r, 1, QTableWidgetItem(cond_text))

    def add_rule(self):
        k, p, led = self.r_kind.currentData(), self.r_param.currentText().strip(), self.r_led.currentData()
        if not led:
            return
        cond = {"always": True} if k == "always" else (
            {"not": {"state": "is_playing"}} if k == "stopped" else {k: p})
        rule = {"led": led, "when": cond}
        if self.r_blink.isChecked():
            rule.update(blink=True, blink_ms=400)
        self.win.store.profile().setdefault("led_rules", []).append(rule)
        self.win.apply_changes()

    def del_rule(self):
        r = self.rules.currentRow()
        rules = self.win.store.profile().get("led_rules", [])
        if 0 <= r < len(rules):
            rules.pop(r)
            self.win.apply_changes()

