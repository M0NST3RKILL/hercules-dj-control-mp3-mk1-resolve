import Foundation

/// Optional bridge to DaVinci Resolve Studio's external scripting API via two tiny isolated helper scripts.
/// Only starts when Resolve Studio is installed and the user enables auto-tracks, auto-page-layer, or clip knobs.
final class ResolveBridge {
    var onTracksDetected: ((Int) -> Void)?
    var onPageChanged: ((String) -> Void)?
    var onLog: ((String) -> Void)?

    private var probeProcess: Process?
    private var ctlProcess: Process?
    private var ctlStdin: FileHandle?
    private var warnedProbe = false
    private var warnedCtl = false
    private let lock = NSLock()

    static let defaultResolveLib = "/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fusionscript.so"

    static func resolveInstalled() -> Bool {
        let env = ProcessInfo.processInfo.environment
        let lib = env["RESOLVE_SCRIPT_LIB"]
            ?? env["HERCULES_RESOLVE_APP"].map { "\($0)/Contents/Libraries/Fusion/fusionscript.so" }
            ?? defaultResolveLib
        return FileManager.default.fileExists(atPath: lib)
    }

    private static func findPython() -> String? {
        let candidates = [
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/Library/Frameworks/Python.framework/Versions/Current/bin/python3",
            "/usr/bin/python3",
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static func scriptURL(_ name: String) -> URL? {
        AppResources.url(forResource: name, withExtension: "py", subdirectory: "scripts")
    }

    func updateProbe(enabled: Bool) {
        lock.lock()
        defer { lock.unlock() }

        if !enabled {
            probeProcess?.terminate()
            probeProcess = nil
            return
        }
        guard probeProcess == nil else { return }
        guard Self.resolveInstalled(),
              let py = Self.findPython(),
              let script = Self.scriptURL("resolve_probe") else { return }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: py)
        proc.arguments = [script.path]
        let outPipe = Pipe()
        proc.standardOutput = outPipe
        proc.standardError = FileHandle.nullDevice

        outPipe.fileHandleForReading.readabilityHandler = { [weak self] fh in
            let data = fh.availableData
            guard !data.isEmpty, let str = String(data: data, encoding: .utf8) else { return }
            for line in str.split(separator: "\n") {
                self?.handleProbeLine(String(line))
            }
        }
        proc.terminationHandler = { [weak self] _ in
            outPipe.fileHandleForReading.readabilityHandler = nil
            self?.lock.lock()
            self?.probeProcess = nil
            self?.lock.unlock()
        }

        do {
            try proc.run()
            probeProcess = proc
        } catch {
            onLog?("Could not start Resolve probe: \(error.localizedDescription)")
        }
    }

    func sendClipCommand(_ payload: [String: Any]) {
        lock.lock()
        defer { lock.unlock() }

        if ctlProcess == nil || !(ctlProcess?.isRunning ?? false) {
            guard Self.resolveInstalled(),
                  let py = Self.findPython(),
                  let script = Self.scriptURL("resolve_ctl") else {
                if !warnedCtl {
                    warnedCtl = true
                    onLog?("Clip control requires DaVinci Resolve Studio with External scripting = Local")
                }
                return
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: py)
            proc.arguments = [script.path]
            let inPipe = Pipe()
            let outPipe = Pipe()
            proc.standardInput = inPipe
            proc.standardOutput = outPipe
            proc.standardError = FileHandle.nullDevice

            outPipe.fileHandleForReading.readabilityHandler = { [weak self] fh in
                let data = fh.availableData
                guard !data.isEmpty, let str = String(data: data, encoding: .utf8) else { return }
                for line in str.split(separator: "\n") {
                    self?.handleCtlLine(String(line))
                }
            }
            proc.terminationHandler = { [weak self] _ in
                outPipe.fileHandleForReading.readabilityHandler = nil
                self?.lock.lock()
                self?.ctlProcess = nil
                self?.ctlStdin = nil
                self?.lock.unlock()
            }

            do {
                try proc.run()
                ctlProcess = proc
                ctlStdin = inPipe.fileHandleForWriting
            } catch {
                return
            }
        }

        guard let fh = ctlStdin,
              let json = try? JSONSerialization.data(withJSONObject: payload),
              var line = String(data: json, encoding: .utf8) else { return }
        line.append("\n")
        if let bytes = line.data(using: .utf8) {
            try? fh.write(contentsOf: bytes)
        }
    }

    func stop() {
        lock.lock()
        probeProcess?.terminate()
        probeProcess = nil
        ctlProcess?.terminate()
        ctlProcess = nil
        ctlStdin = nil
        lock.unlock()
    }

    private func handleProbeLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if dict["error"] != nil {
            if !warnedProbe {
                warnedProbe = true
                onLog?("Resolve scripting unavailable (needs Resolve Studio + External scripting = Local)")
            }
            return
        }
        if let tracks = dict["tracks"] as? Int, tracks > 0 {
            onTracksDetected?(tracks)
        }
        if let page = dict["page"] as? String, !page.isEmpty {
            onPageChanged?(page)
        }
    }

    private func handleCtlLine(_ line: String) {
        guard let data = line.data(using: .utf8),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        if let info = dict["info"] as? String {
            onLog?("Clip control: \(info)")
        } else if let err = dict["error"] as? String, !warnedCtl {
            warnedCtl = true
            onLog?("Clip control: \(err)")
        }
    }
}
