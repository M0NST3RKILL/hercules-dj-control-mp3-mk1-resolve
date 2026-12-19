# Hercules Resolve

[![CI](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/actions/workflows/ci.yml/badge.svg)](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138.svg)](https://swift.org)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B%20(Universal)-black.svg)](#requirements)

A lightweight, native Universal (`arm64` + `x86_64`) **Swift / SwiftUI** macOS app that turns a vintage **Hercules DJ Control MP3 (Mk1)** (`USB VID 0x06F8`, `PID 0xD001`) into a customizable, multi-layer control surface for **DaVinci Resolve** — with jog wheels, Speed Editor-style shuttle, Fairlight Mackie Control (MCU) faders, clip transform knobs, and full 16-LED hardware feedback.

**Zero runtime setup** — no Python environment, no pip installs, instant launch, and runs quietly in your macOS menu bar while you edit.

---

## Features

- **Native macOS Studio Interface**: Clean, Blackmagic-inspired dark studio UI built with SwiftUI, featuring a live interactive controller canvas, drag-and-drop Action Library, and a dedicated **Menu Bar Extra** so you can close the window and keep editing.
- **Event-Driven Native I/O**:
  - **`IOKit` (`IOHIDManager`)** for zero-polling USB HID input, automatic plug/unplug detection, auxiliary mouse-interface seizing, and rate-limited 16-LED hardware output.
  - **`CoreMIDI`** for native virtual MIDI ports (`Hercules Resolve MCU` / `Hercules Resolve MCU In`) and optional IAC Driver support.
  - **`CoreGraphics` (`CGEvent`)** for low-latency keyboard shortcuts with Accessibility permission attached directly to `Hercules Resolve.app`.
- **Multi-Layer & Modifier System**: Switch between layers (`Edit`, `Cut / Speed`, `Fairlight Audio`, `Speed Editor`, or your own custom layers) with inheritance and hold-modifiers (`TRIM`, `JUMP`).
- **Jog & Shuttle Wheels**: Frame-accurate scrubbing, fast-spin Shift acceleration, edit-point jumping, clip nudging, and Speed Editor-style J/K/L shuttle.
- **Fairlight Mixer Integration (Mackie Control / MCU)**: 14-bit faders with touch automation, V-Pots, Mute/Solo/Rec/Select strip buttons, track banking, and two-way Play/Stop/Solo LED feedback.
- **Optional Resolve Studio Scripting**: Map knobs to Clip Pan, Tilt, Rotation, Opacity, and endless Zoom, plus auto-detect timeline audio track count and auto-switch layers by Resolve page.
- **Built-In Hardware Tools**: Live HID Byte Inspector, 16-LED Matrix tester & feedback rule editor, Activity Log, and interactive **Learn / Map Control** capture sheet.
- **Safe, Portable Configs**: 100% compatible with `profiles.json`, with atomic saves, automatic backups, corrupt-file recovery, and native Import/Export.

---

## Requirements

- **Hardware**: Hercules DJ Control MP3 (Mk1) connected via USB.
- **OS**: macOS 13+ (Apple Silicon or Intel).
- **DaVinci Resolve**: Free or Studio (keyboard shortcuts and Fairlight MCU work in both; Clip Transform, auto track count, and auto layer-by-page require **DaVinci Resolve Studio** with external scripting enabled).

---

## Installation

### Option 1: Download the DMG (Recommended)

Download `Hercules-Resolve-2.0.0-macOS-Universal.dmg` from [GitHub Releases](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/releases), drag **Hercules Resolve.app** into `/Applications`, and open it.

### Option 2: Build from Source

Requires Xcode or Swift 5.10+ Command Line Tools:

```bash
git clone https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve.git
cd hercules-dj-control-mp3-mk1-resolve
./packaging/build_app.sh --install
```

To also build a distributable Universal `.dmg`:

```bash
./packaging/build_app.sh --dmg
```

---

## macOS Permissions

1. **Accessibility** (`System Settings ▸ Privacy & Security ▸ Accessibility`): Required to send keyboard shortcuts to DaVinci Resolve. The app displays a banner with a direct **Open Settings** button if this permission is missing.
2. **Input Monitoring** (`System Settings ▸ Privacy & Security ▸ Input Monitoring`): Required if macOS blocks HID reads from the controller.

---

## DaVinci Resolve Setup

### 1. Fairlight Mixer (Mackie Control)

1. Open **DaVinci Resolve ▸ Preferences ▸ System ▸ Control Panels**.
2. Set **Audio Console** to **Mackie Control**.
3. Set **MIDI Input** to `Hercules Resolve MCU` (or `IAC Driver Bus 1`) and **MIDI Output** to `Hercules Resolve MCU In` for two-way Play/Stop/Solo LED feedback.
4. Restart Resolve if prompted.

### 2. Optional: Resolve Studio Scripting

1. Open **DaVinci Resolve ▸ Preferences ▸ System ▸ General**.
2. Set **External scripting using** to **Local**.
3. If Resolve is installed in a non-standard location, set `HERCULES_RESOLVE_APP` or `RESOLVE_SCRIPT_API` / `RESOLVE_SCRIPT_LIB`.

---

## Keyboard Shortcuts & Data Location

- `⌘L` — Open **Learn / Map Control…**
- `⌘1` / `⌘2` / `⌘3` — Switch between **Controller**, **Mappings**, and **Advanced** views
- User data (`profiles.json`, backups, and logs) is stored in `~/Library/Application Support/HerculesResolve/` (override with `HERCULES_DATA_DIR`).

---

## Development

```bash
swift test
swift run HerculesResolve
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

---

## Disclaimer & License

Released under the [MIT License](LICENSE).

Not affiliated with Guillemot / Hercules or Blackmagic Design. All product names and trademarks are the property of their respective owners.
