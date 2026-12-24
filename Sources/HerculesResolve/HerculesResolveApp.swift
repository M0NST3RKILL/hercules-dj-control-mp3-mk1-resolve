import AppKit
import HerculesResolveCore
import SwiftUI
import UniformTypeIdentifiers

@main
struct HerculesResolveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var engine = ControllerEngine()
    @State private var activeSection: MainSection = .controller
    @State private var showLearnSheet = false

    static let appVersion = "2.0.1"
    static let projectURL = URL(string: "https://github.com/M0NST3RKILL/hercules-dj-control-mp3-mk1-resolve")!

    var body: some Scene {
        Window("Hercules Resolve", id: "main") {
            MainView(engine: engine, activeSection: $activeSection, showLearnSheet: $showLearnSheet)
                .frame(minWidth: 1060, minHeight: 700)
                .onAppear {
                    appDelegate.engine = engine
                    if let recovered = engine.recoveredFromURL {
                        showRecoveryAlert(recovered)
                    }
                }
        }
        .defaultSize(width: 1340, height: 880)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Configuration…") { importConfig() }
                Button("Export Configuration…") { exportConfig() }
                Divider()
                Button("Restore Default Mappings…") { confirmRestoreDefaults() }
                Divider()
                Button("Show Data Folder") {
                    NSWorkspace.shared.open(ProfileStore.defaultDataDir())
                }
                Button("Show Log File") {
                    NSWorkspace.shared.open(ControllerEngine.logFileURL())
                }
            }

            CommandMenu("Controller") {
                Button("Learn / Map Control…") { showLearnSheet = true }
                    .keyboardShortcut("l", modifiers: .command)
                Button("Reset Play LED State") { engine.setPlaying(false) }
                Divider()
                Toggle("Send to Resolve", isOn: Binding(
                    get: { engine.outputEnabled },
                    set: { engine.setOutputEnabled($0) }
                ))
                Divider()
                Button("Controller View") { activeSection = .controller }
                    .keyboardShortcut("1", modifiers: .command)
                Button("Mappings") { activeSection = .mappings }
                    .keyboardShortcut("2", modifiers: .command)
                Button("Advanced Tools") { activeSection = .advanced }
                    .keyboardShortcut("3", modifiers: .command)
            }

            CommandGroup(replacing: .help) {
                Button("Documentation") { NSWorkspace.shared.open(Self.projectURL) }
                Button("Report an Issue…") {
                    NSWorkspace.shared.open(Self.projectURL.appendingPathComponent("issues/new/choose"))
                }
                Divider()
                Button("Accessibility Settings…") { engine.requestAccessibility() }
            }
        }

        // Menu Bar Extra so editors can keep Hercules Resolve running quietly in the background
        MenuBarExtra {
            Text(engine.isConnected ? "● Connected · \(engine.activeLayer)" : "○ Controller Disconnected")
                .font(.caption)
            Divider()

            Menu("Layer: \(engine.activeLayer)") {
                ForEach(engine.config.currentProfile.orderedLayerNames, id: \.self) { name in
                    Button {
                        engine.setLayer(name)
                    } label: {
                        if name == engine.activeLayer {
                            Label(name, systemImage: "checkmark")
                        } else {
                            Text(name)
                        }
                    }
                }
            }

            Toggle("Send to Resolve", isOn: Binding(
                get: { engine.outputEnabled },
                set: { engine.setOutputEnabled($0) }
            ))

            Divider()
            Button("Open Hercules Resolve") {
                NSApp.activate(ignoringOtherApps: true)
                if let win = NSApp.windows.first(where: { $0.canBecomeMain }) {
                    win.makeKeyAndOrderFront(nil)
                }
            }
            Button("Quit") {
                engine.stop()
                NSApp.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
        } label: {
            Image(systemName: engine.isConnected ? "dial.medium.fill" : "dial.medium")
        }
    }

    // MARK: - File Panels & Alerts

    private func exportConfig() {
        let panel = NSSavePanel()
        panel.title = "Export Configuration"
        panel.nameFieldStringValue = "hercules-resolve-profiles.json"
        panel.allowedContentTypes = [.json]
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try engine.exportConfig(to: url)
            } catch {
                showError("Export Failed", error.localizedDescription)
            }
        }
    }

    private func importConfig() {
        let panel = NSOpenPanel()
        panel.title = "Import Configuration"
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try engine.importConfig(from: url)
            } catch {
                showError("Import Failed", error.localizedDescription)
            }
        }
    }

    private func confirmRestoreDefaults() {
        let alert = NSAlert()
        alert.messageText = "Restore Default Mappings?"
        alert.informativeText = "This resets all profiles, mappings, and LED rules to the original defaults. Your current configuration is backed up as profiles.backup.json."
        alert.addButton(withTitle: "Restore Defaults")
        alert.addButton(withTitle: "Cancel")
        if alert.runModal() == .alertFirstButtonReturn {
            do {
                try engine.restoreDefaults()
            } catch {
                showError("Restore Failed", error.localizedDescription)
            }
        }
    }

    private func showRecoveryAlert(_ url: URL) {
        let alert = NSAlert()
        alert.messageText = "Configuration Reset"
        alert.informativeText = "Your profiles.json file could not be read, so defaults were restored. The unreadable file was preserved at:\n\(url.path)"
        alert.runModal()
    }

    private func showError(_ title: String, _ message: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.runModal()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var engine: ControllerEngine?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        if let idx = args.firstIndex(of: "--capture-screenshots"), idx + 1 < args.count {
            let outPath = args[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                if let eng = self.engine {
                    ScreenshotCapturer.capture(to: outPath, engine: eng)
                    eng.stop()
                }
                NSApp.terminate(nil)
            }
            return
        }
        NSApp.setActivationPolicy(.regular)
        if let url = AppResources.url(forResource: "icon", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            NSApp.applicationIconImage = img
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine?.stop()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // Stay alive in the menu bar when the main window is closed
        false
    }
}
