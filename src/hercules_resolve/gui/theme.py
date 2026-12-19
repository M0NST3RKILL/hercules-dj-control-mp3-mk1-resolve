"""Look and feel: a consistent dark Fusion theme, defined once."""
from __future__ import annotations

from PyQt6.QtGui import QColor, QFont, QPalette
from PyQt6.QtWidgets import QApplication

# --- palette ---------------------------------------------------------------- #
BG = "#1e1f22"
SURFACE = "#26282c"
SURFACE_2 = "#2a2c31"
SURFACE_3 = "#232529"
RAISED = "#33363c"
BORDER = "#44474e"
BORDER_SOFT = "#33353a"
TEXT = "#d8dadf"
MUTED = "#8a8d94"
ACCENT = "#e8a33d"
ACCENT_BLUE = "#4aa3ff"
OK = "#4cc26a"
BAD = "#d9534f"

MONO_FAMILY = "Menlo"


def mono(size: int = 12) -> QFont:
    f = QFont(MONO_FAMILY, size)
    f.setStyleHint(QFont.StyleHint.Monospace)
    return f


QSS = f"""
QWidget{{font-size:13px}}
QMainWindow, QDialog{{background:{BG}}}
QToolTip{{background:{SURFACE_2};color:{TEXT};border:1px solid {BORDER};padding:4px}}

QTabWidget::pane{{border:1px solid {BORDER_SOFT};top:-1px}}
QTabBar::tab{{padding:8px 18px;background:{SURFACE};border:1px solid {BORDER_SOFT};border-bottom:0;
    margin-right:2px;border-top-left-radius:5px;border-top-right-radius:5px}}
QTabBar::tab:selected{{background:#3a3d44;color:#fff;border-top:2px solid {ACCENT}}}
QTabBar::tab:hover:!selected{{background:{RAISED}}}

QPushButton{{background:{RAISED};border:1px solid {BORDER};padding:6px 12px;border-radius:5px}}
QPushButton:hover{{background:#3f424a}}
QPushButton:pressed{{background:#2c2e33}}
QPushButton:checked{{background:{ACCENT};color:#111;border-color:{ACCENT}}}
QPushButton:disabled{{color:{MUTED};background:{SURFACE};border-color:{BORDER_SOFT}}}
QPushButton:focus{{border-color:{ACCENT_BLUE}}}
QPushButton[role="primary"]{{background:{ACCENT};color:#111;border-color:{ACCENT};font-weight:600}}
QPushButton[role="primary"]:hover{{background:#f0b252}}

QTableWidget{{gridline-color:{BORDER_SOFT};background:{SURFACE_3};alternate-background-color:#272a2e;
    selection-background-color:#4a3a1c;selection-color:#fff}}
QHeaderView::section{{background:{SURFACE_2};padding:5px;border:0;border-bottom:1px solid {BORDER_SOFT};
    color:{MUTED};font-weight:600}}
QListWidget{{background:{SURFACE_3};border:1px solid {BORDER};border-radius:4px;outline:0}}
QListWidget::item{{padding:4px 6px}}
QListWidget::item:selected{{background:#4a3a1c;color:#fff}}
QListWidget::item:hover:!selected{{background:{SURFACE_2}}}

QLineEdit,QComboBox,QSpinBox,QPlainTextEdit{{background:{SURFACE_2};border:1px solid {BORDER};
    padding:4px;border-radius:4px;selection-background-color:{ACCENT};selection-color:#111}}
QLineEdit:focus,QComboBox:focus,QSpinBox:focus,QPlainTextEdit:focus{{border-color:{ACCENT_BLUE}}}
QComboBox QAbstractItemView{{background:{SURFACE_2};selection-background-color:#4a3a1c;border:1px solid {BORDER}}}

QCheckBox{{spacing:7px}}
QCheckBox::indicator{{width:15px;height:15px;border:1px solid {BORDER};border-radius:3px;background:{SURFACE_2}}}
QCheckBox::indicator:checked{{background:{ACCENT};border-color:{ACCENT}}}
QCheckBox::indicator:hover{{border-color:{ACCENT}}}

QProgressBar{{border:1px solid {BORDER};border-radius:3px;text-align:center;background:{SURFACE_3};height:22px}}
QProgressBar::chunk{{background:{ACCENT}}}

QGroupBox{{border:1px solid #3a3d44;border-radius:5px;margin-top:12px;padding-top:10px}}
QGroupBox::title{{subcontrol-origin:margin;left:10px;padding:0 4px;color:{ACCENT}}}

QMenuBar{{background:{BG}}}
QMenuBar::item{{padding:4px 10px;background:transparent}}
QMenuBar::item:selected{{background:{RAISED};border-radius:4px}}
QMenu{{background:{SURFACE_2};border:1px solid {BORDER};padding:4px}}
QMenu::item{{padding:6px 24px 6px 18px;border-radius:3px}}
QMenu::item:selected{{background:#4a3a1c}}
QMenu::separator{{height:1px;background:{BORDER_SOFT};margin:4px 8px}}
QStatusBar{{color:{MUTED}}}

QScrollBar:vertical{{background:transparent;width:12px;margin:0}}
QScrollBar::handle:vertical{{background:{BORDER};border-radius:5px;min-height:28px;margin:2px}}
QScrollBar::handle:vertical:hover{{background:#5a5e66}}
QScrollBar:horizontal{{background:transparent;height:12px;margin:0}}
QScrollBar::handle:horizontal{{background:{BORDER};border-radius:5px;min-width:28px;margin:2px}}
QScrollBar::add-line,QScrollBar::sub-line{{width:0;height:0}}
QScrollBar::add-page,QScrollBar::sub-page{{background:transparent}}

/* semantic label roles (set with setProperty("role", ...)) */
QLabel[role="caption"]{{color:{MUTED};font-weight:600;min-width:58px}}
QLabel[role="muted"]{{color:{MUTED}}}
QLabel[role="tiny"]{{color:{MUTED};font-size:10px}}
QLabel[role="accent"]{{color:{ACCENT};font-weight:600}}
QLabel[role="lead"]{{color:{ACCENT};font-size:14px}}
QLabel[role="title"]{{font-size:18px;font-weight:600}}
QLabel[role="dot"]{{font-size:18px;color:{BAD}}}
QLabel[role="dot"][ok="true"]{{color:{OK}}}
QFrame[role="banner"]{{background:#3b2f16;border:1px solid {ACCENT};border-radius:5px}}
"""


def apply(app: QApplication) -> None:
    """Install the Fusion style, a dark palette and the stylesheet."""
    app.setStyle("Fusion")
    pal = QPalette()
    roles = {
        QPalette.ColorRole.Window: BG, QPalette.ColorRole.WindowText: TEXT,
        QPalette.ColorRole.Base: SURFACE_3, QPalette.ColorRole.AlternateBase: "#272a2e",
        QPalette.ColorRole.Text: TEXT, QPalette.ColorRole.Button: RAISED,
        QPalette.ColorRole.ButtonText: TEXT, QPalette.ColorRole.ToolTipBase: SURFACE_2,
        QPalette.ColorRole.ToolTipText: TEXT, QPalette.ColorRole.Highlight: ACCENT,
        QPalette.ColorRole.HighlightedText: "#111111", QPalette.ColorRole.PlaceholderText: MUTED,
        QPalette.ColorRole.Link: ACCENT_BLUE, QPalette.ColorRole.BrightText: "#ffffff",
    }
    for role, col in roles.items():
        pal.setColor(role, QColor(col))
    for role in (QPalette.ColorRole.Text, QPalette.ColorRole.ButtonText, QPalette.ColorRole.WindowText):
        pal.setColor(QPalette.ColorGroup.Disabled, role, QColor(MUTED))
    app.setPalette(pal)
    app.setStyleSheet(QSS)
