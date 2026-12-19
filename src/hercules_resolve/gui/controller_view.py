"""Stream-Deck-style view of the Hercules DJ Control MP3.

ControllerView shows a photo of the unit (controller.jpg) with a clickable hotspot over
every control. Bound controls get a small label showing what they do, pressed controls
light up, the real LED state is mirrored on the photo, and presets dragged from the
PresetList can be dropped onto a control.
"""
from __future__ import annotations

from PyQt6.QtCore import QMimeData, QPointF, QRectF, QSize, Qt, pyqtSignal
from PyQt6.QtGui import QColor, QFont, QFontMetricsF, QPainter, QPainterPath, QPen, QPixmap, QRadialGradient
from PyQt6.QtWidgets import QAbstractItemView, QListWidget, QToolTip, QWidget

from .. import paths
from . import theme

# Coordinates below are in the photo's own space, scaled to a 2135 x 1737 canvas.
W, H = 2135, 1737
# The part of the photo that is actually shown (trims the table surface around the unit).
VIS_X, VIS_Y, VIS_W, VIS_H = 40, 14, 2060, 1713
ASPECT = VIS_W / VIS_H

# (control id, shape, centre x, centre y, width, height). Drawn in order, hit-tested in
# reverse, so later items sit on top of earlier ones (e.g. buttons over the jog wheel).
ITEMS = [
    ("jog_a", "jog", 650, 1255, 590, 590), ("jog_b", "jog", 1500, 1255, 590, 590),
    ("vol_a", "rect", 660, 635, 170, 470), ("vol_b", "rect", 1482, 635, 170, 470),
    ("crossfader", "rect", 1078, 1578, 450, 130),
    ("eq_high_a", "circle", 222, 300, 160, 160), ("rate_a", "circle", 440, 300, 160, 160),
    ("eq_mid_a", "circle", 222, 590, 160, 160), ("eq_low_a", "circle", 222, 850, 160, 160),
    ("rate_b", "circle", 1700, 300, 160, 160), ("eq_high_b", "circle", 1915, 300, 160, 160),
    ("eq_mid_b", "circle", 1915, 585, 160, 160), ("eq_low_b", "circle", 1915, 850, 160, 160),
    ("monitor_a", "circle", 450, 545, 92, 92), ("monitor_b", "circle", 1690, 543, 92, 92),
    ("pitch_down_a", "rect", 408, 850, 76, 150), ("pitch_up_a", "rect", 487, 850, 76, 150),
    ("pitch_down_b", "rect", 1657, 848, 76, 150), ("pitch_up_b", "rect", 1735, 848, 76, 150),
    ("fx3_a", "circle", 680, 278, 88, 88), ("fx2_a", "circle", 792, 298, 88, 88),
    ("fx1_a", "circle", 903, 315, 88, 88),
    ("fx1_b", "circle", 1238, 315, 88, 88), ("fx2_b", "circle", 1350, 297, 88, 88),
    ("fx3_b", "circle", 1463, 277, 88, 88),
    ("layer_a", "rect", 1005, 388, 80, 84), ("layer_b", "rect", 1140, 385, 80, 84),
    ("beatlock_a", "rect", 823, 632, 76, 80), ("beatlock_b", "rect", 1320, 630, 76, 80),
    ("load_a", "rect", 938, 830, 200, 140), ("load_b", "rect", 1210, 830, 200, 140),
    ("sync_a", "rect", 957, 1032, 104, 104), ("sync_b", "rect", 1190, 1032, 104, 104),
    ("prev_a", "rect", 185, 1045, 98, 78), ("next_a", "rect", 290, 1045, 98, 78),
    ("prev_b", "rect", 1858, 1040, 98, 78), ("next_b", "rect", 1963, 1040, 98, 78),
    ("cue_a", "rect", 240, 1295, 150, 240), ("play_a", "rect", 330, 1510, 190, 190),
    ("cue_b", "rect", 1905, 1285, 150, 240), ("play_b", "rect", 1830, 1510, 190, 190),
]
DRAWN_IDS = {i[0] for i in ITEMS}

# LEDs that are physically printed on the photo: led id -> (x, y, colour)
LEDS = {
    "fx_a": (910, 423, "#ff2b2b"), "hotcue_a": (860, 467, "#ff3b3b"), "loop_a": (827, 527, "#3cff7a"),
    "fx_b": (1237, 423, "#ff2b2b"), "hotcue_b": (1283, 467, "#ff3b3b"), "loop_b": (1315, 525, "#3cff7a"),
    "beatlock_a": (749, 632, "#ff2b2b"), "beatlock_b": (1393, 632, "#ff2b2b"),
    "pfl_a": (452, 632, "#3cff7a"), "pfl_b": (1692, 630, "#3cff7a"),
}
# LEDs hidden under buttons: shown as a soft glow over the button (led id -> (x, y, radius))
GLOWS = {
    "play_a": (330, 1510, 120), "play_b": (1830, 1510, 120),
    "cue_a": (240, 1295, 130), "cue_b": (1905, 1285, 130),
    "beat_a": (957, 1032, 75), "beat_b": (1190, 1032, 75),
}

SYM = {"cmd": "⌘", "shift": "⇧", "alt": "⌥", "ctrl": "⌃"}
KEYS = {"space": "Space", "home": "Home", "end": "End", "left": "←", "right": "→", "up": "↑",
        "down": "↓", "backspace": "⌫", "delete": "⌦", "enter": "↩", "tab": "⇥", "esc": "⎋"}


def short_label(a) -> str:
    """Compact text shown on a control in the picture."""
    if not a:
        return ""
    t = a.get("type")
    title = a.get("title") or ((a.get("log") or "").split(" (")[0])
    if t == "key":
        mods = "".join(SYM.get(m, m) for m in a.get("modifiers", []))
        key_txt = KEYS.get(a.get("key", ""), a.get("key", "").upper())
        combo = mods + key_txt
        return f"{title}\n{combo}" if title else combo
    if t == "jog_scroll":
        if title:
            return title
        f, mods = a.get("forward"), a.get("modifiers", [])
        if f in ("down", "up"):
            return "Edit points"
        if f in (".", ","):
            return "Nudge"
        return "1 second" if "shift" in mods else "Frame"
    if t == "mcu_fader":
        return f"Fader {a.get('slot', 0) + 1}"
    if t == "mcu_vpot":
        return f"V-Pot {a.get('slot', 0) + 1}"
    if t == "mcu_button":
        return f"{a.get('kind', 'mute').capitalize()} {a.get('slot', 0) + 1}"
    if t == "midi_cc":
        return f"CC {a.get('cc', 0)}"
    if t in ("clip_zoom", "clip_prop"):
        return a.get("title") or {"RotationAngle": "Rotate"}.get(a.get("prop"), a.get("prop", "Zoom"))
    if t == "fader_steps":
        return a.get("title") or "Steps"
    if t == "mcu_note":
        return a.get("title") or f"MCU {a.get('note', 0)}"
    if t == "jog_shuttle":
        return a.get("title") or "Shuttle"
    if t == "bank":
        return "Bank ▶" if a.get("direction", 1) > 0 else "◀ Bank"
    if t == "layer":
        return {"next": "Layer ▶", "prev": "◀ Layer"}.get(a.get("mode"), a.get("name", "Layer"))
    if t == "modifier":
        return f"Hold\n{a.get('name', '')}"
    if t == "none":
        return "blocked"
    return t or ""


class ControllerView(QWidget):
    selected = pyqtSignal(str)
    preset_dropped = pyqtSignal(str, str)      # control id, preset key

    def __init__(self):
        super().__init__()
        self.setMinimumSize(520, 430)
        self._s = 0.3
        self.setMouseTracking(True)
        self.setAcceptDrops(True)
        self.state: dict[str, tuple[str, str]] = {}   # cid -> (label, kind: own/inherited/none)
        self.tips: dict[str, str] = {}
        self.led_defs: dict[str, tuple[int, int]] = {}
        self.lit: set[str] = set()
        self.pressed: set[str] = set()
        self.pct: dict[str, int] = {}
        self.sel: str | None = None
        self.hover: str | None = None
        img = paths.resource("controller.jpg")
        self.photo = QPixmap(str(img)) if img.exists() else None

    # ---- data in ----
    def set_state(self, state, tips):
        self.state, self.tips = state, tips
        self.update()

    def set_led_defs(self, defs):
        self.led_defs = defs
        self.update()

    def set_leds(self, b0, b1, b2):
        b = (b0, b1, b2)
        self.lit = {k for k, (byte, mask) in self.led_defs.items() if b[byte] & mask}
        self.update()

    def set_pressed(self, cid, on):
        (self.pressed.add if on else self.pressed.discard)(cid)
        self.update()

    def set_pct(self, cid, pct):
        self.pct[cid] = pct
        self.update()

    # ---- geometry ----
    def _geom(self):
        s = min(self.width() / VIS_W, self.height() / VIS_H)
        return s, (self.width() - VIS_W * s) / 2 - VIS_X * s, (self.height() - VIS_H * s) / 2 - VIS_Y * s

    def sizeHint(self):
        return QSize(820, int(820 / ASPECT))

    def resizeEvent(self, e):
        # keep the widget as wide as the picture needs and no wider, so spare room goes to the side panel
        mw = int(self.height() * ASPECT) + 2
        if self.maximumWidth() != mw:
            self.setMaximumWidth(mw)
        super().resizeEvent(e)

    def item_at(self, pos):
        s, ox, oy = self._geom()
        x, y = (pos.x() - ox) / s, (pos.y() - oy) / s
        for cid, shape, cx, cy, w, h in reversed(ITEMS):
            if abs(x - cx) > w / 2 or abs(y - cy) > h / 2:
                continue
            if shape in ("jog", "circle") and ((x - cx) / (w / 2)) ** 2 + ((y - cy) / (h / 2)) ** 2 > 1:
                continue
            return cid
        return None

    # ---- painting ----
    def paintEvent(self, _):
        p = QPainter(self)
        p.setRenderHints(QPainter.RenderHint.Antialiasing | QPainter.RenderHint.SmoothPixmapTransform)
        p.fillRect(self.rect(), QColor(theme.BG))
        s, ox, oy = self._geom()
        p.translate(ox, oy)
        p.scale(s, s)
        self._s = s
        vis = QRectF(VIS_X, VIS_Y, VIS_W, VIS_H)
        p.setPen(Qt.PenStyle.NoPen)
        for i in range(8):                      # soft drop shadow so the photo reads as a card
            p.setBrush(QColor(0, 0, 0, 15))
            p.drawRoundedRect(vis.adjusted(-i * 6, -i * 6 + 12, i * 6, i * 6 + 12), 84 + i * 6, 84 + i * 6)
        clip = QPainterPath()
        clip.addRoundedRect(vis, 80, 80)
        p.save()
        p.setClipPath(clip)
        if self.photo is not None and not self.photo.isNull():
            p.drawPixmap(QRectF(0, 0, W, H), self.photo, QRectF(self.photo.rect()))
        else:
            p.fillRect(vis, QColor("#2a2c30"))
        p.restore()
        self._leds(p)
        for it in ITEMS:
            self._spot(p, *it)
        for it in ITEMS:
            self._pill(p, *it)
        p.end()

    def _leds(self, p):
        p.setPen(Qt.PenStyle.NoPen)
        for lid, (x, y, col) in LEDS.items():
            if lid in self.lit:
                g = QRadialGradient(QPointF(x, y), 46)
                c = QColor(col)
                g.setColorAt(0.0, c.lighter(160))
                g.setColorAt(0.35, c)
                c0 = QColor(col)
                c0.setAlpha(0)
                g.setColorAt(1.0, c0)
                p.setBrush(g)
                p.drawEllipse(QPointF(x, y), 46, 46)
            else:            # cover the lit LED printed on the photo
                p.setBrush(QColor(22, 22, 24, 225))
                p.drawEllipse(QPointF(x, y), 27, 27)
        for lid, (x, y, r) in GLOWS.items():
            if lid in self.lit:
                g = QRadialGradient(QPointF(x, y), r)
                g.setColorAt(0.0, QColor(255, 176, 40, 190))
                g.setColorAt(1.0, QColor(255, 176, 40, 0))
                p.setBrush(g)
                p.drawEllipse(QPointF(x, y), r, r)

    def _spot(self, p, cid, shape, cx, cy, w, h):
        _, kind = self.state.get(cid, ("", "none"))
        r = QRectF(cx - w / 2, cy - h / 2, w, h)
        fill, line, width = Qt.GlobalColor.transparent, QColor(255, 255, 255, 40), 2
        if kind != "none":
            line = QColor(255, 255, 255, 90)
        if cid == self.hover:
            fill, line, width = QColor(255, 255, 255, 45), QColor(255, 255, 255, 200), 3
        if cid in self.pressed:
            fill, line, width = QColor(255, 170, 40, 150), QColor(255, 200, 90, 255), 4
        if cid == self.sel:
            fill = QColor(74, 163, 255, 55) if cid not in self.pressed else fill
            line, width = QColor(74, 163, 255, 255), 7
        p.setPen(QPen(line, width))
        p.setBrush(fill)
        if shape in ("jog", "circle"):
            p.drawEllipse(r)
        else:
            p.drawRoundedRect(r, 16, 16)

    def _pill(self, p, cid, shape, cx, cy, w, h):
        text, kind = self.state.get(cid, ("", "none"))
        if kind == "none" or not text:
            return
        if cid in self.pct:
            text += f"\n{self.pct[cid]}%"
        s = self._s or 0.3
        f = QFont()
        f.setPixelSize(max(1, int((13 if shape == "jog" else 11) / s)))
        f.setBold(True)
        fm = QFontMetricsF(f)
        pad = 7 / s
        maxw = max(w * 1.3, 66 / s)
        lines = [fm.elidedText(l, Qt.TextElideMode.ElideRight, maxw - 2 * pad) for l in text.split("\n")]
        pw = max(fm.horizontalAdvance(l) for l in lines) + 2 * pad
        ph = fm.height() * len(lines) + 5 / s
        box = QRectF(cx - pw / 2, cy - ph / 2, pw, ph)
        own = kind == "own"
        p.setPen(QPen(QColor(255, 255, 255, 120 if own else 60), 1 / s))
        p.setBrush(QColor(14, 16, 20, 232 if own else 150))
        p.drawRoundedRect(box, 5 / s, 5 / s)
        p.setFont(f)
        p.setPen(QColor("#ffffff") if own else QColor("#aeb2ba"))
        p.drawText(box, int(Qt.AlignmentFlag.AlignCenter.value), "\n".join(lines))

    # ---- interaction ----
    def mousePressEvent(self, e):
        cid = self.item_at(e.position())
        if cid:
            self.selected.emit(cid)

    def mouseMoveEvent(self, e):
        cid = self.item_at(e.position())
        if cid != self.hover:
            self.hover = cid
            self.update()
        if cid:
            QToolTip.showText(e.globalPosition().toPoint(), self.tips.get(cid, cid), self)
        else:
            QToolTip.hideText()

    def leaveEvent(self, _):
        self.hover = None
        self.update()

    def dragEnterEvent(self, e):
        if e.mimeData().hasText():
            e.acceptProposedAction()

    def dragMoveEvent(self, e):
        cid = self.item_at(e.position())
        if cid != self.hover:
            self.hover = cid
            self.update()
        e.acceptProposedAction()

    def dropEvent(self, e):
        cid = self.item_at(e.position())
        if cid and e.mimeData().hasText():
            self.preset_dropped.emit(cid, e.mimeData().text())
            e.acceptProposedAction()
        self.hover = None
        self.update()


class PresetList(QListWidget):
    """Library of ready-made actions; entries can be dragged onto the controller."""

    def __init__(self):
        super().__init__()
        self.setDragEnabled(True)
        self.setDragDropMode(QAbstractItemView.DragDropMode.DragOnly)

    def mimeData(self, items):
        md = QMimeData()
        if items:
            md.setText(items[0].data(Qt.ItemDataRole.UserRole))
        return md

