"""Learn dialog: press a control on the unit to capture and bind it."""
from __future__ import annotations

from PyQt6.QtWidgets import (
    QComboBox,
    QDialog,
    QFormLayout,
    QHBoxLayout,
    QLabel,
    QLineEdit,
    QPushButton,
    QVBoxLayout,
)

from ..engine import hex_str, parse_int
from .action_editor import ALLOWED, ActionEditor
from .common import GLOBAL, known_modifiers, scope_table


# --------------------------------------------------------------------------- #
# Learn dialog
# --------------------------------------------------------------------------- #
class LearnDialog(QDialog):
    def __init__(self, win):
        super().__init__(win)
        self.win = win
        self.cap = None
        self.setWindowTitle("Learn / Map Control")
        self.setMinimumWidth(520)
        self.setModal(True)
        lay = QVBoxLayout(self)
        self.status = QLabel("Listening… press a button, move a fader/knob, or spin a jog wheel.\n"
                             "(Controller actions are suspended while this window is open.)")
        self.status.setWordWrap(True)
        self.status.setProperty("role", "lead")
        lay.addWidget(self.status)

        form = QFormLayout()
        self.cid, self.label = QLineEdit(), QLineEdit()
        self.ctype = QComboBox()
        for t in ("button", "fader", "encoder"):
            self.ctype.addItem(t, t)
        self.scope, self.mod = QComboBox(), QComboBox()
        prof = win.store.profile()
        for n in win.store.layer_names():
            self.scope.addItem(n)
        self.scope.addItem(GLOBAL)
        self.scope.setCurrentIndex(max(0, self.scope.findText(win.layer_combo.currentText())))
        self.mod.addItem("(base bindings)", None)
        for m in known_modifiers(prof):
            self.mod.addItem(f"while holding {m}", m)
        form.addRow("Control id", self.cid)
        form.addRow("Label", self.label)
        form.addRow("Control type", self.ctype)
        form.addRow("Bind in", self.scope)
        form.addRow("…with modifier", self.mod)
        lay.addLayout(form)

        self.editor = ActionEditor(ALLOWED["button"])
        lay.addWidget(self.editor)
        self.ctype.currentIndexChanged.connect(lambda: self.editor.set_allowed(ALLOWED[self.ctype.currentData()]))

        row = QHBoxLayout()
        self.relearn = QPushButton("Re-learn")
        self.relearn.clicked.connect(self.reset)
        self.save = QPushButton("Save control + binding")
        self.save.clicked.connect(self.commit)
        self.save.setEnabled(False)
        close = QPushButton("Close")
        close.clicked.connect(self.reject)
        for b in (self.relearn, self.save, close):
            row.addWidget(b)
        lay.addLayout(row)

        win.worker.learn_captured.connect(self.on_capture)
        win.worker.set_learn(True)

    def reset(self):
        self.cap = None
        self.save.setEnabled(False)
        self.status.setText("Listening…")

    def on_capture(self, c: dict):
        if self.cap:
            return
        self.cap = c
        mask = hex_str(c["mask"])
        existing = next((k for k, v in self.win.store.data["controls"].items()
                         if int(v["byte"]) == c["byte"] and parse_int(v["mask"]) == c["mask"]), None)
        extra = f"\nAlready defined as '{existing}' - saving will update its binding." if existing else ""
        self.status.setText(f"Captured {c['kind']}: byte {c['byte']}, mask {mask}{extra}")
        self.ctype.setCurrentIndex(self.ctype.findData(c["kind"]))
        self.cid.setText(existing or f"{c['kind']}_b{c['byte']}_{mask[2:].lower()}")
        self.label.setText(self.win.store.data["controls"][existing]["label"] if existing
                           else f"Learned {c['kind']} byte {c['byte']} {mask}")
        self.cid.setEnabled(existing is None)
        self.save.setEnabled(True)

    def commit(self):
        cid = self.cid.text().strip()
        if not cid or not self.cap:
            return
        ctrls = self.win.store.data["controls"]
        if cid not in ctrls:
            ctrls[cid] = {"label": self.label.text().strip() or cid, "group": "Learned",
                          "type": self.ctype.currentData(), "byte": self.cap["byte"],
                          "mask": hex_str(self.cap["mask"])}
            if self.ctype.currentData() == "encoder":
                ctrls[cid]["wrap"] = 256
        else:
            ctrls[cid]["label"] = self.label.text().strip() or ctrls[cid]["label"]
        a = self.editor.action()
        if a["type"] != "none":
            scope = self.scope.currentText()
            mod = self.mod.currentData() if scope != GLOBAL else None
            scope_table(self.win.store.profile(), scope, mod)[cid] = a
        self.win.apply_changes()
        self.status.setText(f"Saved '{cid}'. Press another control to continue.")
        self.reset()

    def done(self, r):
        try:
            self.win.worker.learn_captured.disconnect(self.on_capture)
        except TypeError:
            pass
        self.win.worker.set_learn(False)
        super().done(r)

