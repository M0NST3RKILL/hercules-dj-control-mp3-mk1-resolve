"""Byte inspector tab: raw HID input report, live."""
from __future__ import annotations

from PyQt6.QtCore import Qt, QTimer
from PyQt6.QtWidgets import (
    QFrame,
    QGridLayout,
    QHBoxLayout,
    QLabel,
    QPushButton,
    QVBoxLayout,
    QWidget,
)

from .theme import mono


# --------------------------------------------------------------------------- #
# Byte inspector
# --------------------------------------------------------------------------- #
class ByteCell(QFrame):
    def __init__(self, idx):
        super().__init__()
        lay = QVBoxLayout(self)
        lay.setContentsMargins(6, 4, 6, 4)
        lay.setSpacing(0)
        self.idx = QLabel(f"raw[{idx}]")
        self.idx.setProperty("role", "tiny")
        self.hex = QLabel("--")
        self.hex.setFont(mono(18))
        self.bin = QLabel("--------")
        self.bin.setFont(mono(10))
        for w in (self.idx, self.hex, self.bin):
            w.setAlignment(Qt.AlignmentFlag.AlignCenter)
            lay.addWidget(w)
        self.value = None
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(lambda: self._paint(False))
        self._paint(False)

    def _paint(self, hot):
        self.setStyleSheet("ByteCell{background:%s;border:1px solid #44474e;border-radius:4px}"
                           % ("#6b4a12" if hot else "#232529"))

    def set_value(self, v):
        self.hex.setText(f"{v:02X}")
        self.bin.setText(f"{v:08b}")
        if self.value is not None and v != self.value:
            self._paint(True)
            self.timer.start(350)
        self.value = v


class InspectorTab(QWidget):
    def __init__(self, win):
        super().__init__()
        root = QVBoxLayout(self)
        head = QHBoxLayout()
        head.addWidget(QLabel("Live HID input report (raw[0] = report ID). Changed bytes flash amber."))
        head.addStretch()
        b = QPushButton("Learn / Map Control…")
        b.clicked.connect(win.open_learn)
        head.addWidget(b)
        root.addLayout(head)
        grid = QGridLayout()
        self.cells = []
        for i in range(24):
            c = ByteCell(i)
            self.cells.append(c)
            grid.addWidget(c, i // 6, i % 6)
            if i >= 18:
                c.hide()
        root.addLayout(grid)
        root.addStretch()

    def on_raw(self, data: bytes):
        n = min(max(18, len(data)), 24)
        for i, c in enumerate(self.cells):
            c.setVisible(i < n)
            if i < len(data):
                c.set_value(data[i])

