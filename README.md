<div align="center">

# Hercules Resolve

**Turn a vintage Hercules DJ Control MP3 (Mk1) into a native, multi-layer control surface for DaVinci Resolve on macOS. Jog wheels, Speed Editor shuttle, Fairlight MCU faders, clip knobs, and 16-LED hardware feedback.**

[![CI](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/actions/workflows/ci.yml/badge.svg)](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/actions/workflows/ci.yml)
[![macOS 13+](https://img.shields.io/badge/macOS-13%2B%20(Universal)-555)](#requirements)
[![Swift 5.10+](https://img.shields.io/badge/Swift-5.10%2B-F05138.svg)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Ko-fi](https://img.shields.io/badge/Ko--fi-buy%20me%20a%20coffee-ff5e5b?logo=ko-fi&logoColor=white)](https://ko-fi.com/kukukhgun)

</div>

A lightweight, native Universal (`arm64` + `x86_64`) **Swift / SwiftUI** macOS app for the original 2005 **Hercules DJ Control MP3 (Mk1)** (`USB VID 0x06F8`, `PID 0xD001`). Zero runtime setup — no Python environment, no pip installs, instant launch, event-driven `IOKit` + `CoreMIDI` + `CoreGraphics` I/O on a dedicated real-time queue, and a menu-bar mode so you can close the window and keep editing.

---

## Screenshots

![Hercules Resolve controller view showing the Hercules DJ Control MP3 with live LEDs, bound control pills, right-hand action inspector, and searchable drag-and-drop Action Library](docs/images/controller-view.jpg)

*The interactive controller canvas. Click any button, knob, fader, or jog wheel to edit it in the right-hand inspector — or drag presets straight from the Action Library onto the unit. Physical LEDs are mirrored live on the photo.*

### Mappings & hardware tools

<table>
<tr>
<td width="33%"><img src="docs/images/mappings-view.jpg" alt="Full mapping table with layer inheritance, search filter, and layer management"><br><sub><b>Mappings.</b> Every control in one filterable table with layer inheritance (<code>↳</code>), modifier overlays, and Add/Delete Layer controls.</sub></td>
<td width="33%"><img src="docs/images/byte-inspector.jpg" alt="Live HID Byte Inspector displaying hex and binary values for raw input report bytes"><br><sub><b>Byte Inspector.</b> Live raw USB HID input report (hex &amp; binary) with amber change-flash and one-click Learn / Map Control.</sub></td>
<td width="33%"><img src="docs/images/led-matrix.jpg" alt="16-LED Matrix tester and feedback rule editor"><br><sub><b>LED Matrix.</b> Manual 3×8 LED bit tester plus conditional feedback rules (layer, modifier, play state, solo, blinking).</sub></td>
</tr>
</table>

---

## What you get

| Feature | What it does |
| --- | --- |
| **Native macOS Engine** | Event-driven `IOKit` (`IOHIDManager`) USB HID input, native `CoreMIDI` virtual ports, and `CoreGraphics` (`CGEvent`) shortcuts running on dedicated `.userInteractive` background queues — ~0% CPU when idle |
| **Multi-Layer & Modifiers** | Four ready-to-use layers (`Edit`, `Cut / Speed`, `Fairlight Audio`, `Speed Editor`) with inheritance and hold-modifiers (`TRIM`, `JUMP`, `PAGE`), plus unlimited custom layers |
| **Jog & Shuttle Wheels** | Frame-accurate scrubbing, fast-spin Shift acceleration, edit-point jumping, clip nudging, and Speed Editor-style J/K/L shuttle with idle auto-stop |
| **Fairlight MCU Mixer** | Virtual MIDI ports (`Hercules Resolve MCU` / `Hercules Resolve MCU In`) and optional IAC Driver support for 14-bit faders with touch automation, V-Pots, Mute/Solo/Rec/Select strip buttons, track banking, and two-way Play/Stop/Solo LED feedback |
| **Clip Transform Knobs** | Map knobs to Clip Pan, Tilt, Rotation, Opacity, and endless Zoom with soft-takeover pickup & smoothing (DaVinci Resolve Studio) |
| **Auto Track & Page Sync** | Automatically detects timeline audio track count and switches controller layers when you switch Resolve pages (DaVinci Resolve Studio) |
| **Menu Bar Mode** | Close the main window and keep Hercules Resolve running quietly in your macOS menu bar with quick layer switching and pause toggle |
| **Portable Configs** | Atomic `profiles.json` saves with automatic backups, corrupt-file recovery, and native Import/Export |

---

## Requirements

- **Hardware**: Hercules DJ Control MP3 (Mk1) connected via USB.
- **OS**: macOS 13+ (Apple Silicon or Intel).
- **DaVinci Resolve**: Free or Studio (keyboard shortcuts and Fairlight MCU work in both; Clip Transform, auto track count, and auto layer-by-page require **DaVinci Resolve Studio** with external scripting enabled).

---

## Installation

### Option 1: Download the DMG (Recommended)

Download `Hercules-Resolve-2.0.1-macOS-Universal.dmg` from [GitHub Releases](https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve/releases), drag **Hercules Resolve.app** into `/Applications`, and open it.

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
