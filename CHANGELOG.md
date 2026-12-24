# Changelog

All notable changes to Hercules Resolve are documented here.

## [2.0.1] - 2026-12-25

### Changed
- **New app icon**: a snow-capped peak inside a jog wheel, above the crossfader, in the same style as KuMicSync and FujiKuCineMon. Source in `design/icon.svg`; `swift design/make_icon.swift` rebuilds the icon files.

## [2.0.0] - 2026-12-20

### Changed
- **Complete native Swift / SwiftUI rewrite** (Universal `arm64` + `x86_64` macOS 13+ app, ~2 MB self-contained `.app`, zero Python setup required).
- **Native macOS hardware stack**: replaced `hidapi`, `mido`/`rtmidi`, and `pynput` with native `IOKit` (`IOHIDManager`), `CoreMIDI`, and `CoreGraphics` (`CGEvent`).
- **Blackmagic-inspired Studio UI**: matte charcoal surfaces, DaVinci amber accents, simplified 3-mode navigation (`Controller` | `Mappings` | `Advanced`), clean right-hand inspector with searchable & filterable drag-and-drop Action Library.
- **Menu Bar Extra**: close the main window and keep Hercules Resolve running quietly in the macOS menu bar with quick layer switching and pause toggle.
- Preserved 100% compatibility with existing `profiles.json` files and optional DaVinci Resolve Studio scripting helpers.

## [1.1.0] - 2026-12-19

### Added
- Initial open-source Python / PyQt6 package with modular GUI, unit tests, CI, and `.app`/`.dmg` packaging.

## [1.0.0] - 2026-11-12

### Added
- Original macOS `.app` prototype for Hercules DJ Control MP3 -> DaVinci Resolve control.
