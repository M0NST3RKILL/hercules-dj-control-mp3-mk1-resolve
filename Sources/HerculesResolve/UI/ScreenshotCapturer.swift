import AppKit
import HerculesResolveCore
import SwiftUI

/// Renders pixel-accurate 2x Retina PNG screenshots of the real SwiftUI views to a directory.
/// Triggered via `--capture-screenshots <outputDir>`.
@MainActor
enum ScreenshotCapturer {
    static func capture(to dirPath: String, engine: ControllerEngine) {
        let outDir = URL(fileURLWithPath: dirPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        // Populate realistic demo state for clean showcase screenshots
        engine.isConnected = true
        engine.statusMessage = "Connected"
        engine.accessibilityGranted = true
        engine.activeLayer = "Edit"
        engine.ledBytes = [0x04, 0x08, 0x02] // FX A, Cue A, Play A lit
        engine.rawPacket = [
            0x01, 0x80, 0x00, 0x00, 0x00, 0x7F, 0x80, 0x80, 0x80,
            0x80, 0x80, 0x7E, 0xC8, 0x9A, 0x00, 0x00, 0x4A, 0x12,
        ]
        engine.faderPercents = ["vol_a": 78, "vol_b": 60]

        let size = CGSize(width: 1340, height: 860)

        render(
            MainView(
                engine: engine,
                activeSection: .constant(.controller),
                showLearnSheet: .constant(false),
                initialSelectedControlId: "play_a"
            ),
            size: size,
            to: outDir.appendingPathComponent("controller-view.png")
        )

        render(
            MainView(
                engine: engine,
                activeSection: .constant(.mappings),
                showLearnSheet: .constant(false)
            ),
            size: size,
            to: outDir.appendingPathComponent("mappings-view.png")
        )

        render(
            MainView(
                engine: engine,
                activeSection: .constant(.advanced),
                showLearnSheet: .constant(false),
                initialAdvancedTab: .inspector
            ),
            size: size,
            to: outDir.appendingPathComponent("byte-inspector.png")
        )

        render(
            MainView(
                engine: engine,
                activeSection: .constant(.advanced),
                showLearnSheet: .constant(false),
                initialAdvancedTab: .leds
            ),
            size: size,
            to: outDir.appendingPathComponent("led-matrix.png")
        )
    }

    private static func render<V: View>(_ view: V, size: CGSize, to url: URL) {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
        host.frame = CGRect(origin: .zero, size: size)
        host.appearance = NSAppearance(named: .darkAqua)

        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.appearance = NSAppearance(named: .darkAqua)
        window.contentView = host
        window.layoutIfNeeded()
        host.layoutSubtreeIfNeeded()

        // Allow one RunLoop pass so onAppear / layout settles
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        host.layoutSubtreeIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url)
        }
        window.close()
    }
}
