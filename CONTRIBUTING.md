# Contributing to Hercules Resolve

Contributions, bug reports, and mapping improvements are welcome!

## Development Setup

```bash
python3.12 -m venv .venv
source .venv/bin/activate
pip install -e ".[dev]"
```

## Checks Before Opening a PR

Run the linter and test suite locally:

```bash
ruff check src tests
QT_QPA_PLATFORM=offscreen pytest -v
```

## Project Layout

- `src/hercules_resolve/profile.py` — Pure-Python profile store, validation, and binding resolution (no Qt/HID imports).
- `src/hercules_resolve/engine.py` — Background HID, MIDI, keyboard, and LED engine (`HerculesWorker`).
- `src/hercules_resolve/resolve_probe.py` & `resolve_ctl.py` — Isolated Resolve Studio scripting subprocesses.
- `src/hercules_resolve/gui/` — Modular PyQt6 UI (theme, main window, controller view, tabs, dialogs).
- `src/hercules_resolve/data/` — Bundled default profile, controller photo, and icon.
- `packaging/` — macOS `.app` / `.dmg` build scripts and launcher.
- `tests/` — Pytest unit and headless GUI smoke tests.
