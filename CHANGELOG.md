# Changelog

All notable changes to Hercules Resolve are documented here.

## [1.1.0] - 2026-12-19

### Added
- Proper Python package layout (`src/hercules_resolve/`) with `pyproject.toml` and `hercules-resolve` CLI entry point (`--version`, `--verbose`).
- Native menu bar (`File`, `Controller`, `Help`) with configuration **Import / Export**, quick access to data folder & log file, keyboard shortcuts (`⌘L`, `⌘1`–`⌘5`), and About dialog.
- macOS Accessibility permission detection with an in-app banner and System Settings shortcut.
- Single-instance lock (`QLockFile`) so two copies never fight over the HID device.
- Persistent window geometry and active tab (`QSettings`), plus rotating file logging.
- Profile validation and automatic recovery from corrupt `profiles.json` files (preserving the broken file).
- Log tab toolbar (`Clear` and `Open log file`).
- Automated unit & headless GUI smoke tests (`pytest`) and GitHub Actions CI (`ruff` + `pytest`).
- Reproducible macOS `.app` and `.dmg` build script (`packaging/build_app.sh`).

### Changed
- Refactored monolithic `main.py` and `engine.py` into clean, modular components (`profile.py`, `paths.py`, `resolve_env.py`, `gui/*`).
- Unified dark Fusion theme (`gui/theme.py`) with consistent focus rings, hover/disabled states, and semantic label roles.
- Disabled `Apply` / `Clear` buttons until a control is selected.
- Configurable DaVinci Resolve paths via `HERCULES_RESOLVE_APP` / `HERCULES_RESOLVE_SUPPORT`.

## [1.0.0] - 2026-11-12

### Added
- Initial macOS `.app` release for Hercules DJ Control MP3 -> DaVinci Resolve control.
