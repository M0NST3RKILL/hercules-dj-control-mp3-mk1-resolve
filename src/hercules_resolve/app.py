"""Application entry point: ``hercules-resolve`` / ``python -m hercules_resolve``."""
from __future__ import annotations

import argparse
import logging
import sys
import traceback
from logging.handlers import RotatingFileHandler

from . import APP_NAME, __version__, paths


def _setup_logging(verbose: bool) -> None:
    handlers: list[logging.Handler] = [
        RotatingFileHandler(paths.log_path(), maxBytes=512_000, backupCount=2, encoding="utf-8")]
    if verbose or sys.stderr.isatty():
        handlers.append(logging.StreamHandler())
    logging.basicConfig(level=logging.DEBUG if verbose else logging.INFO, handlers=handlers,
                        format="%(asctime)s %(levelname)s %(name)s: %(message)s")


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="hercules-resolve", description=__doc__)
    parser.add_argument("--version", action="version", version=f"{APP_NAME} {__version__}")
    parser.add_argument("-v", "--verbose", action="store_true", help="log debug output")
    args, qt_args = parser.parse_known_args(argv)
    _setup_logging(args.verbose)
    log = logging.getLogger("hercules_resolve")
    log.info("Starting %s %s", APP_NAME, __version__)

    # Qt is imported late so --help / --version work without a display or PyQt6.
    from PyQt6.QtCore import QLockFile
    from PyQt6.QtGui import QIcon
    from PyQt6.QtWidgets import QApplication, QMessageBox

    from .gui import theme
    from .gui.main_window import MainWindow

    app = QApplication([sys.argv[0], *qt_args])
    app.setApplicationName(APP_NAME)
    app.setOrganizationName("HerculesResolve")
    app.setApplicationVersion(__version__)
    icon = paths.resource("icon.png")
    if icon.exists():
        app.setWindowIcon(QIcon(str(icon)))
    theme.apply(app)

    # Only one instance may own the HID device.
    lock = QLockFile(str(paths.data_dir() / "app.lock"))
    lock.setStaleLockTime(5000)
    if not lock.tryLock(100):
        QMessageBox.information(None, APP_NAME, f"{APP_NAME} is already running.")
        return 0

    def excepthook(exc_type, exc, tb):
        log.error("Unhandled exception:\n%s", "".join(traceback.format_exception(exc_type, exc, tb)))
        sys.__excepthook__(exc_type, exc, tb)

    sys.excepthook = excepthook

    win = MainWindow()
    win.show()
    try:
        return app.exec()
    finally:
        lock.unlock()
