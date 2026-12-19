"""Mapping editor tab: every control in a table."""
from __future__ import annotations

from PyQt6.QtCore import Qt
from PyQt6.QtGui import QColor
from PyQt6.QtWidgets import (
    QAbstractItemView,
    QComboBox,
    QHBoxLayout,
    QHeaderView,
    QInputDialog,
    QLabel,
    QMessageBox,
    QPushButton,
    QTableWidget,
    QTableWidgetItem,
    QVBoxLayout,
    QWidget,
)

from ..engine import describe_action, resolve_binding
from .action_editor import ALLOWED, ActionDialog
from .common import GLOBAL, known_modifiers, scope_table


# --------------------------------------------------------------------------- #
# Mapping editor
# --------------------------------------------------------------------------- #
class MappingTab(QWidget):
    def __init__(self, win):
        super().__init__()
        self.win = win
        root = QVBoxLayout(self)
        bar = QHBoxLayout()
        self.scope = QComboBox()
        self.mod = QComboBox()
        bar.addWidget(QLabel("Edit bindings for:"))
        bar.addWidget(self.scope)
        bar.addWidget(QLabel("while holding:"))
        bar.addWidget(self.mod)
        bar.addStretch()
        for text, fn in (("Add layer…", self.add_layer), ("Delete layer", self.del_layer),
                         ("Learn new control…", win.open_learn)):
            b = QPushButton(text)
            b.clicked.connect(fn)
            bar.addWidget(b)
        root.addLayout(bar)

        self.table = QTableWidget(0, 4)
        self.table.setHorizontalHeaderLabels(["Control", "Hardware", "Type", "Action"])
        self.table.horizontalHeader().setSectionResizeMode(3, QHeaderView.ResizeMode.Stretch)
        self.table.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers)
        self.table.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows)
        self.table.setAlternatingRowColors(True)
        self.table.verticalHeader().hide()
        self.table.doubleClicked.connect(self.edit_row)
        root.addWidget(self.table)

        row = QHBoxLayout()
        for text, fn in (("Edit binding…", self.edit_row), ("Clear binding", self.clear_row)):
            b = QPushButton(text)
            b.clicked.connect(fn)
            row.addWidget(b)
        row.addWidget(QLabel("Grey ↳ rows are inherited from a parent layer / Global."))
        row.addStretch()
        root.addLayout(row)

        self.scope.currentIndexChanged.connect(self._scope_changed)
        self.mod.currentIndexChanged.connect(self.refresh_table)
        self.rebuild()

    def rebuild(self):
        prof = self.win.store.profile()
        cur_scope, cur_mod = self.scope.currentText(), self.mod.currentData()
        self.scope.blockSignals(True)
        self.mod.blockSignals(True)
        self.scope.clear()
        for n in self.win.store.layer_names():
            self.scope.addItem(n)
        self.scope.addItem(GLOBAL)
        i = self.scope.findText(cur_scope)
        self.scope.setCurrentIndex(max(0, i))
        self.mod.clear()
        self.mod.addItem("(nothing — base bindings)", None)
        for m in known_modifiers(prof):
            self.mod.addItem(m, m)
        self.mod.setCurrentIndex(max(0, self.mod.findData(cur_mod)))
        self.scope.blockSignals(False)
        self.mod.blockSignals(False)
        self._scope_changed()

    def _scope_changed(self):
        self.mod.setEnabled(self.scope.currentText() != GLOBAL)
        self.refresh_table()

    def refresh_table(self):
        store = self.win.store
        prof = store.profile()
        scope, mod = self.scope.currentText(), (self.mod.currentData() if self.mod.isEnabled() else None)
        if scope not in prof["layers"] and scope != GLOBAL:
            return
        own = scope_table(prof, scope, mod)
        controls = list(store.data["controls"].items())
        self.table.setRowCount(len(controls))
        for r, (cid, c) in enumerate(controls):
            a = own.get(cid)
            grey = False
            if a is not None:
                text = describe_action(a)
            else:
                a2, src = (None, "") if scope == GLOBAL else resolve_binding(
                    prof, scope, [mod] if mod else [], cid)
                if a2 is None:
                    a2, src = resolve_binding(prof, scope if scope != GLOBAL else "", [], cid)
                text = f"↳ {describe_action(a2)}  ({src})" if a2 else "—"
                grey = True
            items = [c["label"], f"byte {c['byte']} / {c['mask']}", c["type"], text]
            for col, txt in enumerate(items):
                it = QTableWidgetItem(txt)
                it.setData(Qt.ItemDataRole.UserRole, cid)
                if grey and col == 3:
                    it.setForeground(QColor("#7d8088"))
                self.table.setItem(r, col, it)

    def _current(self):
        r = self.table.currentRow()
        return self.table.item(r, 0).data(Qt.ItemDataRole.UserRole) if r >= 0 else None

    def edit_row(self, *_):
        cid = self._current()
        if not cid:
            return
        prof = self.win.store.profile()
        scope, mod = self.scope.currentText(), (self.mod.currentData() if self.mod.isEnabled() else None)
        tbl = scope_table(prof, scope, mod)
        ctype = self.win.store.data["controls"][cid]["type"]
        dlg = ActionDialog(self, f"Binding: {self.win.store.data['controls'][cid]['label']}",
                           ALLOWED[ctype], tbl.get(cid))
        if dlg.exec():
            tbl[cid] = dlg.editor.action()
            self.win.apply_changes()

    def clear_row(self):
        cid = self._current()
        if not cid:
            return
        prof = self.win.store.profile()
        scope, mod = self.scope.currentText(), (self.mod.currentData() if self.mod.isEnabled() else None)
        scope_table(prof, scope, mod).pop(cid, None)
        self.win.apply_changes()

    def add_layer(self):
        name, ok = QInputDialog.getText(self, "New layer", "Layer name:")
        prof = self.win.store.profile()
        if ok and name.strip() and name not in prof["layers"]:
            parent = self.scope.currentText()
            layer = {"bindings": {}, "modifiers": {}}
            if parent in prof["layers"]:
                layer["inherits"] = parent
            prof["layers"][name] = layer
            prof.setdefault("layer_order", []).append(name)
            self.win.apply_changes()
            self.scope.setCurrentIndex(self.scope.findText(name))

    def del_layer(self):
        prof = self.win.store.profile()
        name = self.scope.currentText()
        if name not in prof["layers"] or len(prof["layers"]) <= 1:
            return
        if QMessageBox.question(self, "Delete layer", f"Delete layer '{name}'?") == QMessageBox.StandardButton.Yes:
            del prof["layers"][name]
            prof["layer_order"] = [n for n in prof.get("layer_order", []) if n != name]
            for l in prof["layers"].values():
                if l.get("inherits") == name:
                    l.pop("inherits")
            if prof.get("default_layer") == name:
                prof["default_layer"] = next(iter(prof["layers"]))
            self.win.apply_changes()

