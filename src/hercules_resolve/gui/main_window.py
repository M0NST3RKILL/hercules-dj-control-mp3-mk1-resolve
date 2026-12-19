"""Main window."""
from __future__ import annotations

import copy
import logging

from PyQt6.QtCore import QSettings, QUrl
from PyQt6.QtGui import QAction, QDesktopServices, QKeySequence
from PyQt6.QtWidgets import (
    QCheckBox,
    QComboBox,
    QFileDialog,
    QFrame,
    QHBoxLayout,
    QLabel,
    QMainWindow,
    QMessageBox,
    QPlainTextEdit,
    QPushButton,
    QTabWidget,
    QVBoxLayout,
    QWidget,
)

from .. import APP_NAME, PROJECT_URL, __version__, paths, resolve_env
from ..engine import HerculesWorker
from ..profile import ProfileError, ProfileStore
from . import macos
from .controller_tab import ControllerTab
from .inspector_tab import InspectorTab
from .learn_dialog import LearnDialog
from .led_tab import LedTab
from .mapping_tab import MappingTab
from .theme import mono

log = logging.getLogger(__name__)


class MainWindow(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle(APP_NAME)
        self.resize(1320, 900)
        self.setMinimumSize(1000, 680)
        self.settings = QSettings()
        self.store = ProfileStore()
        self.worker = HerculesWorker(copy.deepcopy(self.store.data))

        central = QWidget()
        self.setCentralWidget(central)
        root = QVBoxLayout(central)

        # --- top bar -------------------------------------------------------- #
        bar = QHBoxLayout()
        self.dot = QLabel("●")
        self.dot.setProperty("role", "dot")
        self.status = QLabel("Starting…")
        self.profile_combo = QComboBox()
        self.layer_combo = QComboBox()
        self.output_cb = QCheckBox("Send to Resolve")
        self.output_cb.setToolTip("Untick to pause all output (keys, MIDI) while you keep editing")
        self.output_cb.setChecked(True)
        learn = QPushButton("Learn / Map Control…")
        learn.setToolTip("Capture a control by pressing it on the unit (⌘L)")
        learn.clicked.connect(self.open_learn)
        for w in (self.dot, self.status):
            bar.addWidget(w)
        bar.addStretch()
        for lbl, w in (("Profile", self.profile_combo), ("Layer", self.layer_combo)):
            bar.addWidget(QLabel(lbl))
            bar.addWidget(w)
        bar.addWidget(self.output_cb)
        bar.addWidget(learn)
        root.addLayout(bar)

        # --- permission banner (macOS) --------------------------------------- #
        self.banner = QFrame()
        self.banner.setProperty("role", "banner")
        bl = QHBoxLayout(self.banner)
        self.banner_text = QLabel(
            "<b>Keyboard access is off.</b> macOS blocks this app from sending shortcuts to Resolve "
            "until you allow it under Privacy &amp; Security ▸ Accessibility.")
        self.banner_text.setWordWrap(True)
        grant = QPushButton("Open Settings")
        grant.clicked.connect(self.grant_accessibility)
        recheck = QPushButton("Recheck")
        recheck.clicked.connect(self.check_permissions)
        bl.addWidget(self.banner_text, 1)
        bl.addWidget(grant)
        bl.addWidget(recheck)
        self.banner.hide()
        root.addWidget(self.banner)

        # --- tabs ----------------------------------------------------------- #
        self.tabs = QTabWidget()
        self.dashboard = ControllerTab(self)
        self.mapping = MappingTab(self)
        self.inspector = InspectorTab(self)
        self.leds = LedTab(self)
        self.log = QPlainTextEdit()
        self.log.setReadOnly(True)
        self.log.setMaximumBlockCount(1000)
        self.log.setFont(mono())
        log_tab = QWidget()
        log_lay = QVBoxLayout(log_tab)
        log_bar = QHBoxLayout()
        clear_log = QPushButton("Clear")
        clear_log.clicked.connect(self.log.clear)
        open_log = QPushButton("Open log file")
        open_log.clicked.connect(lambda: QDesktopServices.openUrl(QUrl.fromLocalFile(str(paths.log_path()))))
        log_bar.addStretch()
        log_bar.addWidget(clear_log)
        log_bar.addWidget(open_log)
        log_lay.addLayout(log_bar)
        log_lay.addWidget(self.log)
        for w, n in ((self.dashboard, "Controller"), (self.mapping, "Mapping Editor"),
                     (self.inspector, "Byte Inspector"), (self.leds, "LED Matrix"), (log_tab, "Log")):
            self.tabs.addTab(w, n)
        root.addWidget(self.tabs)

        self._build_menus()
        self.statusBar().showMessage(f"{APP_NAME} {__version__}")

        w = self.worker
        w.log_event.connect(self.log.appendPlainText)
        w.log_event.connect(lambda m: log.info(m))
        w.connection_changed.connect(self.on_connection)
        w.fader_moved.connect(self.dashboard.fader)
        w.tracks_changed.connect(self.dashboard.set_tracks)
        w.track_total_changed.connect(self.dashboard.set_total)
        w.raw_packet.connect(self.inspector.on_raw)
        w.layer_changed.connect(self.on_layer)
        w.modifiers_changed.connect(self.dashboard.set_mods)
        w.control_activity.connect(self.dashboard.activity)
        w.leds_changed.connect(self.dashboard.set_leds)

        self.profile_combo.currentTextChanged.connect(self.on_profile)
        self.layer_combo.activated.connect(lambda _: w.request_layer(self.layer_combo.currentText()))
        self.output_cb.toggled.connect(w.set_output)
        self.fill_combos()
        self.on_connection(False, "Starting…")

        geo = self.settings.value("window/geometry")
        if geo:
            self.restoreGeometry(geo)
        self.tabs.setCurrentIndex(int(self.settings.value("window/tab", 0)))

        self.check_permissions()
        if not resolve_env.resolve_installed():
            self.log.appendPlainText(
                "DaVinci Resolve scripting library not found - clip controls, track auto-detect and "
                "auto layer switching are unavailable. Keyboard and MIDI control still work. "
                "Set HERCULES_RESOLVE_APP if Resolve is installed elsewhere.")
        w.start()

    # ------------------------------------------------------------------ #
    # menus
    # ------------------------------------------------------------------ #
    def _action(self, text, slot, shortcut=None, role=None):
        a = QAction(text, self)
        a.triggered.connect(slot)
        if shortcut:
            a.setShortcut(QKeySequence(shortcut))
        if role is not None:
            a.setMenuRole(role)
        return a

    def _build_menus(self):
        mb = self.menuBar()
        file_menu = mb.addMenu("&File")
        file_menu.addAction(self._action("Import Configuration…", self.import_config))
        file_menu.addAction(self._action("Export Configuration…", self.export_config))
        file_menu.addSeparator()
        file_menu.addAction(self._action("Restore Default Mappings…", self.restore_defaults))
        file_menu.addSeparator()
        file_menu.addAction(self._action("Show Data Folder", lambda: QDesktopServices.openUrl(
            QUrl.fromLocalFile(str(paths.data_dir())))))
        file_menu.addAction(self._action("Show Log File", lambda: QDesktopServices.openUrl(
            QUrl.fromLocalFile(str(paths.log_path())))))

        tools = mb.addMenu("&Controller")
        tools.addAction(self._action("Learn / Map Control…", self.open_learn, "Ctrl+L"))
        tools.addAction(self._action("Reset Play State", lambda: self.worker.set_playing(False)))
        for i, name in enumerate(("Controller", "Mapping Editor", "Byte Inspector", "LED Matrix", "Log"), 1):
            tools.addAction(self._action(f"Show {name}", lambda _=False, i=i: self.tabs.setCurrentIndex(i - 1),
                                         f"Ctrl+{i}"))

        help_menu = mb.addMenu("&Help")
        help_menu.addAction(self._action("Documentation", lambda: QDesktopServices.openUrl(QUrl(PROJECT_URL))))
        help_menu.addAction(self._action("Report an Issue…", lambda: QDesktopServices.openUrl(
            QUrl(PROJECT_URL + "/issues/new/choose"))))
        help_menu.addAction(self._action("Privacy Settings…", self.grant_accessibility))
        help_menu.addAction(self._action(f"About {APP_NAME}", self.about, role=QAction.MenuRole.AboutRole))

    def about(self):
        QMessageBox.about(
            self, f"About {APP_NAME}",
            f"<h3>{APP_NAME} {__version__}</h3>"
            "<p>Use a Hercules DJ Control MP3 as a control surface for DaVinci Resolve: jog wheels, "
            "faders, knobs, buttons and LEDs, fully remappable.</p>"
            f"<p><a href='{PROJECT_URL}'>{PROJECT_URL}</a></p>"
            "<p>MIT licensed. Not affiliated with Guillemot / Hercules or Blackmagic Design; "
            "all product names are trademarks of their respective owners.</p>")

    # ------------------------------------------------------------------ #
    # permissions
    # ------------------------------------------------------------------ #
    def check_permissions(self):
        self.banner.setVisible(macos.accessibility_trusted() is False)

    def grant_accessibility(self):
        macos.accessibility_trusted(prompt=True)
        macos.open_settings(macos.ACCESSIBILITY_URL)

    # ------------------------------------------------------------------ #
    # combos / state
    # ------------------------------------------------------------------ #
    def fill_combos(self):
        self.profile_combo.blockSignals(True)
        self.profile_combo.clear()
        self.profile_combo.addItems(list(self.store.data["profiles"]))
        self.profile_combo.setCurrentText(self.store.data.get("active_profile", ""))
        self.profile_combo.blockSignals(False)
        cur = self.layer_combo.currentText()
        self.layer_combo.blockSignals(True)
        self.layer_combo.clear()
        self.layer_combo.addItems(self.store.layer_names())
        self.layer_combo.setCurrentText(cur)
        self.layer_combo.blockSignals(False)

    def on_profile(self, name):
        if name and name != self.store.data.get("active_profile"):
            self.store.data["active_profile"] = name
            self.apply_changes()

    def on_layer(self, name):
        self.dashboard.set_layer(name)
        self.layer_combo.blockSignals(True)
        self.layer_combo.setCurrentText(name)
        self.layer_combo.blockSignals(False)

    def on_connection(self, ok, msg):
        self.dot.setProperty("ok", bool(ok))
        self.dot.style().unpolish(self.dot)
        self.dot.style().polish(self.dot)
        self.status.setText(msg)
        if not ok and macos.is_macos() and "not found" in msg.lower():
            self.statusBar().showMessage("Plug in the controller. If it is plugged in, allow Input Monitoring "
                                         "for this app in Privacy & Security.")
        else:
            self.statusBar().clearMessage()

    def apply_changes(self):
        self.store.save()
        self.worker.reload(copy.deepcopy(self.store.data))
        self.fill_combos()
        self.dashboard.rebuild()
        self.mapping.rebuild()
        self.leds.rebuild()

    # ------------------------------------------------------------------ #
    # actions
    # ------------------------------------------------------------------ #
    def open_learn(self):
        LearnDialog(self).exec()

    def restore_defaults(self):
        q = QMessageBox.question(self, "Restore defaults",
                                 "Reset ALL profiles, mappings and LED rules to the original defaults?\n"
                                 "(Your current file is kept as profiles.backup.json.)")
        if q == QMessageBox.StandardButton.Yes:
            self.store.restore_defaults()
            self.apply_changes()

    def export_config(self):
        path, _ = QFileDialog.getSaveFileName(self, "Export configuration", "hercules-resolve-profiles.json",
                                              "JSON (*.json)")
        if path:
            try:
                self.store.export_to(path)
                self.statusBar().showMessage(f"Exported to {path}", 5000)
            except OSError as e:
                QMessageBox.warning(self, "Export failed", str(e))

    def import_config(self):
        path, _ = QFileDialog.getOpenFileName(self, "Import configuration", "", "JSON (*.json)")
        if not path:
            return
        try:
            self.store.import_from(path)
        except ProfileError as e:
            QMessageBox.warning(self, "Import failed", f"That file can't be used:\n\n{e}")
            return
        self.apply_changes()
        self.statusBar().showMessage(f"Imported {path}", 5000)

    def showEvent(self, e):
        super().showEvent(e)
        if self.store.recovered_from and not getattr(self, "_told_recovery", False):
            self._told_recovery = True
            QMessageBox.warning(
                self, "Configuration reset",
                "Your configuration file could not be read, so the default mappings were restored.\n\n"
                f"The unreadable file was kept as:\n{self.store.recovered_from}")

    def closeEvent(self, e):
        self.settings.setValue("window/geometry", self.saveGeometry())
        self.settings.setValue("window/tab", self.tabs.currentIndex())
        self.worker.stop()
        self.worker.wait(2000)
        super().closeEvent(e)
