# Contributing to Hercules Resolve

Contributions, bug reports, and mapping improvements are welcome!

## Requirements

- macOS 13+ with Xcode or Swift 5.10+ Command Line Tools.

## Running & Testing

```bash
swift test
swift run HerculesResolve
```

## Project Layout

- `Sources/HerculesResolveCore/` — Pure-Swift profile store, validation, binding resolution, LED condition evaluation, and preset library.
- `Sources/HerculesResolve/` — Native macOS engine (`HIDDeviceManager`, `MIDIBridge`, `KeySender`, `ResolveBridge`, `ControllerEngine`) and SwiftUI interface (`UI/`).
- `Sources/HerculesResolve/Resources/` — Controller photo, icon, default `profiles.default.json`, and optional Resolve Studio helper scripts.
- `Tests/HerculesResolveTests/` — XCTest suite.
- `packaging/` — Universal macOS `.app` and `.dmg` build script (`build_app.sh`) and `Info.plist`.
