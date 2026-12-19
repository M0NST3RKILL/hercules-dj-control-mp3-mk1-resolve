import Foundation

public enum ProfileStoreError: LocalizedError {
    case unreadable(String)
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .unreadable(let msg): return "Could not read profile file: \(msg)"
        case .invalid(let msg): return "Invalid profile configuration: \(msg)"
        }
    }
}

public final class ProfileStore {
    public let fileURL: URL
    public let defaultsURL: URL
    public var config: AppConfig
    public private(set) var recoveredFrom: URL?

    public static func defaultDataDir() -> URL {
        if let override = ProcessInfo.processInfo.environment["HERCULES_DATA_DIR"], !override.isEmpty {
            let url = URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            return url
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("HerculesResolve", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public init(fileURL: URL? = nil, defaultsURL: URL) throws {
        let dir = fileURL?.deletingLastPathComponent() ?? Self.defaultDataDir()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.fileURL = fileURL ?? dir.appendingPathComponent("profiles.json")
        self.defaultsURL = defaultsURL

        let fm = FileManager.default
        if !fm.fileExists(atPath: self.fileURL.path) {
            try fm.copyItem(at: defaultsURL, to: self.fileURL)
        }

        do {
            self.config = try Self.decodeAndValidate(url: self.fileURL)
        } catch {
            let stamp = Self.timestamp()
            let corrupt = self.fileURL.deletingLastPathComponent()
                .appendingPathComponent("profiles.corrupt-\(stamp).json")
            try? fm.moveItem(at: self.fileURL, to: corrupt)
            try fm.copyItem(at: defaultsURL, to: self.fileURL)
            self.recoveredFrom = corrupt
            self.config = try Self.decodeAndValidate(url: self.fileURL)
        }

        if mergeNewDefaults() {
            try? save()
        }
    }

    private static func timestamp() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: Date())
    }

    private static func decodeAndValidate(url: URL) throws -> AppConfig {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw ProfileStoreError.unreadable(error.localizedDescription)
        }
        let cfg: AppConfig
        do {
            cfg = try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            throw ProfileStoreError.unreadable(error.localizedDescription)
        }
        let errs = validateConfig(cfg)
        if !errs.isEmpty {
            throw ProfileStoreError.invalid(errs.joined(separator: "; "))
        }
        return cfg
    }

    @discardableResult
    public func mergeNewDefaults() -> Bool {
        guard let dflt = try? Self.decodeAndValidate(url: defaultsURL) else { return false }
        let dv = dflt.defaultsVersion ?? 0
        if (config.defaultsMerged ?? 0) >= dv {
            return false
        }
        for (k, v) in dflt.controls where config.controls[k] == nil {
            config.controls[k] = v
        }
        for (k, v) in dflt.leds where config.leds[k] == nil {
            config.leds[k] = v
        }
        for (pn, dp) in dflt.profiles {
            if config.profiles[pn] == nil {
                config.profiles[pn] = dp
                continue
            }
            var up = config.profiles[pn]!
            for (k, v) in dp.global where up.global[k] == nil {
                up.global[k] = v
            }
            if up.pageLayers == nil { up.pageLayers = dp.pageLayers }
            if up.autoLayerByPage == nil { up.autoLayerByPage = dp.autoLayerByPage }
            for (ln, dl) in dp.layers {
                if up.layers[ln] == nil {
                    up.layers[ln] = dl
                    if !up.layerOrder.contains(ln) { up.layerOrder.append(ln) }
                    continue
                }
                var ul = up.layers[ln]!
                for (cid, a) in dl.bindings where ul.bindings[cid] == nil {
                    ul.bindings[cid] = a
                }
                for (m, tbl) in dl.modifiers {
                    var modTbl = ul.modifiers[m] ?? [:]
                    for (cid, a) in tbl where modTbl[cid] == nil {
                        modTbl[cid] = a
                    }
                    ul.modifiers[m] = modTbl
                }
                up.layers[ln] = ul
            }
            for rule in dp.ledRules where !up.ledRules.contains(rule) {
                up.ledRules.append(rule)
            }
            config.profiles[pn] = up
        }
        config.defaultsMerged = dv
        return true
    }

    private func backup() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return }
        let dst = fileURL.deletingLastPathComponent().appendingPathComponent("profiles.backup.json")
        try? fm.removeItem(at: dst)
        try? fm.copyItem(at: fileURL, to: dst)
    }

    public func save() throws {
        backup()
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(config)
        let tmp = fileURL.appendingPathExtension("tmp")
        try data.write(to: tmp, options: .atomic)
        _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmp)
    }

    public func restoreDefaults() throws {
        backup()
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            try fm.removeItem(at: fileURL)
        }
        try fm.copyItem(at: defaultsURL, to: fileURL)
        self.config = try Self.decodeAndValidate(url: fileURL)
    }

    public func exportTo(_ destination: URL) throws {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(config)
        try data.write(to: destination, options: .atomic)
    }

    public func importFrom(_ source: URL) throws {
        let loaded = try Self.decodeAndValidate(url: source)
        self.config = loaded
        mergeNewDefaults()
        try save()
    }
}
