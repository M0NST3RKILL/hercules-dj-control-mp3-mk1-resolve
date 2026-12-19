# Hercules Resolve

[![CI](https://github.com/M0NST3RKILL/hercules-resolve/actions/workflows/ci.yml/badge.svg)](https://github.com/M0NST3RKILL/hercules-resolve/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Python 3.10+](https://img.shields.io/badge/Python-3.10%2B-3776ab.svg)](https://www.python.org/)
[![macOS 12+](https://img.shields.io/badge/macOS-12%2B-black.svg)](#requirements)

Turn a vintage **Hercules DJ Control MP3 (Mk1)** (`USB VID 0x06F8`, `PID 0xD001`) into a customizable, multi-layer control surface for **DaVinci Resolve** on macOS — with jog wheels, Speed Editor-style shuttle, Fairlight Mackie Control (MCU) faders, clip transform knobs, and full 16-LED hardware feedback.

---

## Features

- **Visual Stream-Deck-Style Controller View**: Interactive photo of the unit with live button press highlights, mirrored hardware LEDs, and drag-and-drop action presets.
- **Multi-Layer & Modifier System**: Switch between layers (Edit, Fairlight, etc.) with inheritance and hold-modifiers (like `TRIM` or `JUMP`) for deep control without clutter.
- **Jog & Shuttle Wheels**: Frame-accurate scrubbing, fast-spin Shift acceleration, edit-point jumping, clip nudging, and Speed Editor-style J/K/L shuttle.
- **Fairlight Mixer Integration (Mackie Control / MCU)**: Virtual MIDI ports (`Hercules Resolve MCU` / `Hercules Resolve MCU In`) and optional IAC Driver support for 14-bit faders with touch automation, V-Pots, Mute/Solo/Rec/Select strip buttons, track banking, and two-way Play/Stop/Solo LED feedback.
- **Clip Transform Control (Resolve Studio)**: Map knobs to Clip Pan, Tilt, Rotation, Opacity, and endless Zoom via DaVinci Resolve's scripting API — running in isolated subprocesses with soft-takeover pickup and smoothing so Resolve playback can never freeze the controller.
- **Auto Track Count & Auto Layer by Page (Resolve Studio)**: Automatically detects timeline audio track count and switches controller layers when you switch Resolve pages.
- **Built-In Hardware Tools**: Live HID Byte Inspector, 16-LED Matrix tester & rule editor, and interactive **Learn / Map Control** capture dialog.
- **Import / Export & Safe Configs**: Atomic profile saves with automatic backups, corrupt-file recovery, and JSON import/export.

---

## Requirements

- **Hardware**: Hercules DJ Control MP3 (Mk1) connected via USB.
- **OS**: macOS 12+ (Apple Silicon or Intel).
- **Python**: Python 3.10 – 3.13 (e.g. `brew install python@3.12`).
- **DaVinci Resolve**: Free or Studio (keyboard shortcuts and Fairlight MCU work in both; Clip Transform, auto track detection, and auto layer-by-page require **DaVinci Resolve Studio** with external scripting enabled).

---

## Installation

### Option 1: Build and install the macOS `.app`

```bash
git clone https://github.com/M0NST3RKILL/hercules-resolve.git
cd hercules-resolve
./packaging/build_app.sh --install
```

Open **Hercules Resolve** from `/Applications`. On first launch, it creates a private Python environment under `~/Library/Application Support/HerculesResolve/venv` and installs its dependencies automatically.

To build a distributable `.dmg` instead:

```bash
./packaging/build_app.sh --dmg
```

### Option 2: Run from source

```bash
git clone https://github.com/M0NST3RKILL/hercules-resolve.git
cd hercules-resolve
python3.12 -m venv .venv
source .venv/bin/activate
pip install -e .
hercules-resolve
```

---

## macOS Permissions

macOS requires two privacy permissions for hardware-to-shortcut control:

1. **Accessibility** (`System Settings ▸ Privacy & Security ▸ Accessibility`): Required to send keyboard shortcuts to DaVinci Resolve. The app displays a banner with a direct button if this permission is missing.
2. **Input Monitoring** (`System Settings ▸ Privacy & Security ▸ Input Monitoring`): Required if macOS blocks HID reads from the controller.

---

## DaVinci Resolve Setup

### 1. Fairlight Mixer (Mackie Control)

1. Open **DaVinci Resolve ▸ Preferences ▸ System ▸ Control Panels**.
2. Set **Audio Console** to **Mackie Control**.
3. Set **MIDI Input** to `Hercules Resolve MCU` (or `IAC Driver Bus 1`) and **MIDI Output** to `Hercules Resolve MCU In` for two-way Play/Stop/Solo LED feedback.
4. Restart Resolve if prompted.

### 2. Optional: Resolve Studio Scripting (Clip Knobs, Auto Track Count, Auto Page Layer)

1. Open **DaVinci Resolve ▸ Preferences ▸ System ▸ General**.
2. Set **External scripting using** to **Local**.
3. If Resolve is installed in a non-standard location, set `HERCULES_RESOLVE_APP` or `RESOLVE_SCRIPT_API` / `RESOLVE_SCRIPT_LIB` before launching.

---

## Keyboard Shortcuts & Data Location

- `⌘L` — Open **Learn / Map Control…**
- `⌘1` – `⌘5` — Switch between Controller, Mapping Editor, Byte Inspector, LED Matrix, and Log tabs
- User data (`profiles.json`, backups, and logs) is stored in `~/Library/Application Support/HerculesResolve/` (override with `HERCULES_DATA_DIR`).

---

## Development

```bash
pip install -e ".[dev]"
ruff check src tests
QT_QPA_PLATFORM=offscreen pytest -v
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for guidelines.

---

## Disclaimer & License

Released under the [MIT License](LICENSE).

Not affiliated with Guillemot / Hercules or Blackmagic Design. All product names and trademarks are the property of their respective owners.
