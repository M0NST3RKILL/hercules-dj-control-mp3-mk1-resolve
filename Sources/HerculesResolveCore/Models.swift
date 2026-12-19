import Foundation

public let kGlobalScope = "Global (all layers)"

// MARK: - Helpers

public func parseHexOrInt(_ value: String?, default fallback: Int = 0) -> Int {
    guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
        return fallback
    }
    if raw.hasPrefix("0x") || raw.hasPrefix("0X") {
        return Int(raw.dropFirst(2), radix: 16) ?? fallback
    }
    return Int(raw) ?? fallback
}

public func hexString(_ n: Int) -> String {
    String(format: "0x%02X", n & 0xFF)
}

public func wrapDelta(current: Int, previous: Int, modulus: Int = 256) -> Int {
    var d = current - previous
    let half = modulus / 2
    if d > half {
        d -= modulus
    } else if d < -half {
        d += modulus
    }
    return d
}

// MARK: - Lossless JSONValue

public enum JSONValue: Codable, Equatable, Hashable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .null
        } else if let b = try? c.decode(Bool.self) {
            self = .bool(b)
        } else if let i = try? c.decode(Int.self) {
            self = .int(i)
        } else if let d = try? c.decode(Double.self) {
            self = .double(d)
        } else if let s = try? c.decode(String.self) {
            self = .string(s)
        } else if let a = try? c.decode([JSONValue].self) {
            self = .array(a)
        } else if let o = try? c.decode([String: JSONValue].self) {
            self = .object(o)
        } else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let v): try c.encode(v)
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }

    public var stringValue: String? {
        if case .string(let s) = self { return s }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let i): return i
        case .double(let d): return Int(d)
        case .string(let s): return parseHexOrInt(s, default: 0)
        default: return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let d): return d
        case .int(let i): return Double(i)
        case .string(let s): return Double(s)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let b) = self { return b }
        return nil
    }

    public var stringArray: [String] {
        guard case .array(let arr) = self else { return [] }
        return arr.compactMap(\.stringValue)
    }
}

// MARK: - Core Config Structs (100% compatible with profiles.json)

public enum ControlType: String, Codable, CaseIterable, Sendable {
    case button
    case fader
    case encoder

    public var displayName: String {
        switch self {
        case .button: return "Button"
        case .fader: return "Fader / Knob"
        case .encoder: return "Jog / Encoder"
        }
    }

    public var allowedActionTypes: [String] {
        switch self {
        case .button: return ["key", "layer", "bank", "modifier", "mcu_button", "mcu_note", "none"]
        case .fader: return ["mcu_fader", "fader_steps", "clip_prop", "midi_cc", "none"]
        case .encoder: return ["jog_scroll", "jog_shuttle", "clip_zoom", "mcu_vpot", "midi_cc", "key", "none"]
        }
    }
}

public struct DeviceConfig: Codable, Equatable, Sendable {
    public var name: String
    public var vendorId: String
    public var productId: String
    public var inputReportId: String
    public var ledReportId: String
    public var minPacketLen: Int
    public var pollIntervalMs: Int
    public var tapDelayMs: Int
    public var grabOtherInterfaces: Bool

    enum CodingKeys: String, CodingKey {
        case name
        case vendorId = "vendor_id"
        case productId = "product_id"
        case inputReportId = "input_report_id"
        case ledReportId = "led_report_id"
        case minPacketLen = "min_packet_len"
        case pollIntervalMs = "poll_interval_ms"
        case tapDelayMs = "tap_delay_ms"
        case grabOtherInterfaces = "grab_other_interfaces"
    }

    public init(
        name: String = "Hercules DJ Control MP3",
        vendorId: String = "0x06F8",
        productId: String = "0xD001",
        inputReportId: String = "0x01",
        ledReportId: String = "0x01",
        minPacketLen: Int = 18,
        pollIntervalMs: Int = 2,
        tapDelayMs: Int = 15,
        grabOtherInterfaces: Bool = true
    ) {
        self.name = name
        self.vendorId = vendorId
        self.productId = productId
        self.inputReportId = inputReportId
        self.ledReportId = ledReportId
        self.minPacketLen = minPacketLen
        self.pollIntervalMs = pollIntervalMs
        self.tapDelayMs = tapDelayMs
        self.grabOtherInterfaces = grabOtherInterfaces
    }

    public var vidInt: Int { parseHexOrInt(vendorId, default: 0x06F8) }
    public var pidInt: Int { parseHexOrInt(productId, default: 0xD001) }
    public var inputReportIdInt: Int { parseHexOrInt(inputReportId, default: 1) }
    public var ledReportIdInt: Int { parseHexOrInt(ledReportId, default: 1) }
}

public struct MidiConfig: Codable, Equatable, Sendable {
    public var virtualPortName: String
    public var useIac: Bool
    public var bankSize: Int
    public var totalChannels: Int
    public var faderTouchNoteBase: Int
    public var faderReleaseMs: Int
    public var feedbackPortName: String
    public var autoDetectTracks: Bool

    enum CodingKeys: String, CodingKey {
        case virtualPortName = "virtual_port_name"
        case useIac = "use_iac"
        case bankSize = "bank_size"
        case totalChannels = "total_channels"
        case faderTouchNoteBase = "fader_touch_note_base"
        case faderReleaseMs = "fader_release_ms"
        case feedbackPortName = "feedback_port_name"
        case autoDetectTracks = "auto_detect_tracks"
    }

    public init(
        virtualPortName: String = "Hercules Resolve MCU",
        useIac: Bool = true,
        bankSize: Int = 2,
        totalChannels: Int = 8,
        faderTouchNoteBase: Int = 104,
        faderReleaseMs: Int = 150,
        feedbackPortName: String = "Hercules Resolve MCU In",
        autoDetectTracks: Bool = true
    ) {
        self.virtualPortName = virtualPortName
        self.useIac = useIac
        self.bankSize = bankSize
        self.totalChannels = totalChannels
        self.faderTouchNoteBase = faderTouchNoteBase
        self.faderReleaseMs = faderReleaseMs
        self.feedbackPortName = feedbackPortName
        self.autoDetectTracks = autoDetectTracks
    }
}

public struct LearnConfig: Codable, Equatable, Sendable {
    public var buttonRange: [Int]
    public var analogRange: [Int]
    public var ambiguousBytes: [Int]
    public var minChanges: Int

    enum CodingKeys: String, CodingKey {
        case buttonRange = "button_range"
        case analogRange = "analog_range"
        case ambiguousBytes = "ambiguous_bytes"
        case minChanges = "min_changes"
    }

    public init(
        buttonRange: [Int] = [1, 5],
        analogRange: [Int] = [5, 20],
        ambiguousBytes: [Int] = [5],
        minChanges: Int = 6
    ) {
        self.buttonRange = buttonRange
        self.analogRange = analogRange
        self.ambiguousBytes = ambiguousBytes
        self.minChanges = minChanges
    }
}

public struct ControlDef: Codable, Equatable, Sendable {
    public var label: String
    public var group: String?
    public var type: ControlType
    public var byte: Int
    public var mask: String
    public var wrap: Int?

    public init(label: String, group: String? = nil, type: ControlType, byte: Int, mask: String = "0xFF", wrap: Int? = nil) {
        self.label = label
        self.group = group
        self.type = type
        self.byte = byte
        self.mask = mask
        self.wrap = wrap
    }

    public var maskInt: Int { parseHexOrInt(mask, default: 0xFF) }
    public var wrapModulus: Int { wrap ?? 256 }
}

public struct LedDef: Codable, Equatable, Sendable {
    public var label: String
    public var byte: Int
    public var mask: String

    public init(label: String, byte: Int, mask: String) {
        self.label = label
        self.byte = byte
        self.mask = mask
    }

    public var maskInt: Int { parseHexOrInt(mask, default: 0) }
}

/// Action dictionary with convenient typed accessors while preserving all JSON fields losslessly.
public struct ActionConfig: Codable, Equatable, Hashable, Sendable {
    public var fields: [String: JSONValue]

    public init(_ fields: [String: JSONValue] = ["type": .string("none")]) {
        self.fields = fields
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self.fields = try c.decode([String: JSONValue].self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(fields)
    }

    public var type: String {
        get { fields["type"]?.stringValue ?? "none" }
        set { fields["type"] = .string(newValue) }
    }

    public func string(_ key: String, default fallback: String = "") -> String {
        fields[key]?.stringValue ?? fallback
    }

    public func int(_ key: String, default fallback: Int = 0) -> Int {
        fields[key]?.intValue ?? fallback
    }

    public func double(_ key: String, default fallback: Double = 0) -> Double {
        fields[key]?.doubleValue ?? fallback
    }

    public func bool(_ key: String, default fallback: Bool = false) -> Bool {
        fields[key]?.boolValue ?? fallback
    }

    public func stringArray(_ key: String) -> [String] {
        fields[key]?.stringArray ?? []
    }

    public mutating func set(_ key: String, _ value: JSONValue?) {
        if let value {
            fields[key] = value
        } else {
            fields.removeValue(forKey: key)
        }
    }
}

public struct LayerConfig: Codable, Equatable, Sendable {
    public var inherits: String?
    public var bindings: [String: ActionConfig]
    public var modifiers: [String: [String: ActionConfig]]

    public init(
        inherits: String? = nil,
        bindings: [String: ActionConfig] = [:],
        modifiers: [String: [String: ActionConfig]] = [:]
    ) {
        self.inherits = inherits
        self.bindings = bindings
        self.modifiers = modifiers
    }

    enum CodingKeys: String, CodingKey {
        case inherits, bindings, modifiers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.inherits = try c.decodeIfPresent(String.self, forKey: .inherits)
        self.bindings = try c.decodeIfPresent([String: ActionConfig].self, forKey: .bindings) ?? [:]
        self.modifiers = try c.decodeIfPresent([String: [String: ActionConfig]].self, forKey: .modifiers) ?? [:]
    }
}

public struct LedRule: Codable, Equatable, Sendable {
    public var led: String
    public var when: [String: JSONValue]
    public var blink: Bool?
    public var blinkMs: Int?

    enum CodingKeys: String, CodingKey {
        case led, when, blink
        case blinkMs = "blink_ms"
    }

    public init(led: String, when: [String: JSONValue], blink: Bool? = nil, blinkMs: Int? = nil) {
        self.led = led
        self.when = when
        self.blink = blink
        self.blinkMs = blinkMs
    }
}

public struct ProfileConfig: Codable, Equatable, Sendable {
    public var defaultLayer: String?
    public var layerOrder: [String]
    public var global: [String: ActionConfig]
    public var layers: [String: LayerConfig]
    public var ledRules: [LedRule]
    public var autoLayerByPage: Bool?
    public var pageLayers: [String: String]?

    enum CodingKeys: String, CodingKey {
        case defaultLayer = "default_layer"
        case layerOrder = "layer_order"
        case global
        case layers
        case ledRules = "led_rules"
        case autoLayerByPage = "auto_layer_by_page"
        case pageLayers = "page_layers"
    }

    public init(
        defaultLayer: String? = nil,
        layerOrder: [String] = [],
        global: [String: ActionConfig] = [:],
        layers: [String: LayerConfig] = [:],
        ledRules: [LedRule] = [],
        autoLayerByPage: Bool? = nil,
        pageLayers: [String: String]? = nil
    ) {
        self.defaultLayer = defaultLayer
        self.layerOrder = layerOrder
        self.global = global
        self.layers = layers
        self.ledRules = ledRules
        self.autoLayerByPage = autoLayerByPage
        self.pageLayers = pageLayers
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.defaultLayer = try c.decodeIfPresent(String.self, forKey: .defaultLayer)
        self.layerOrder = try c.decodeIfPresent([String].self, forKey: .layerOrder) ?? []
        self.global = try c.decodeIfPresent([String: ActionConfig].self, forKey: .global) ?? [:]
        self.layers = try c.decodeIfPresent([String: LayerConfig].self, forKey: .layers) ?? [:]
        self.ledRules = try c.decodeIfPresent([LedRule].self, forKey: .ledRules) ?? []
        self.autoLayerByPage = try c.decodeIfPresent(Bool.self, forKey: .autoLayerByPage)
        self.pageLayers = try c.decodeIfPresent([String: String].self, forKey: .pageLayers)
    }

    public var orderedLayerNames: [String] {
        let inOrder = layerOrder.filter { layers[$0] != nil }
        let remaining = layers.keys.filter { !inOrder.contains($0) }.sorted()
        return inOrder + remaining
    }
}

public struct AppConfig: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var activeProfile: String
    public var device: DeviceConfig
    public var midi: MidiConfig
    public var learn: LearnConfig
    public var controls: [String: ControlDef]
    public var leds: [String: LedDef]
    public var profiles: [String: ProfileConfig]
    public var defaultsVersion: Int?
    public var defaultsMerged: Int?

    enum CodingKeys: String, CodingKey {
        case schemaVersion = "schema_version"
        case activeProfile = "active_profile"
        case device
        case midi
        case learn
        case controls
        case leds
        case profiles
        case defaultsVersion = "defaults_version"
        case defaultsMerged = "defaults_merged"
    }

    public var currentProfileName: String {
        if profiles[activeProfile] != nil { return activeProfile }
        return profiles.keys.sorted().first ?? ""
    }

    public var currentProfile: ProfileConfig {
        get { profiles[currentProfileName] ?? ProfileConfig() }
        set {
            let name = currentProfileName
            if !name.isEmpty {
                profiles[name] = newValue
            }
        }
    }
}

// MARK: - Binding Resolution & Descriptions

public func layerChain(profile: ProfileConfig, layer: String) -> [String] {
    var chain: [String] = []
    var seen = Set<String>()
    var cur: String? = layer
    while let name = cur, !name.isEmpty, profile.layers[name] != nil, !seen.contains(name) {
        chain.append(name)
        seen.insert(name)
        cur = profile.layers[name]?.inherits
    }
    return chain
}

public func resolveBinding(
    profile: ProfileConfig,
    layer: String,
    mods: [String],
    controlId: String
) -> (action: ActionConfig?, source: String) {
    let chain = layerChain(profile: profile, layer: layer)
    for m in mods.reversed() {
        for ln in chain {
            if let a = profile.layers[ln]?.modifiers[m]?[controlId] {
                return (a, "\(ln) + \(m)")
            }
        }
    }
    for ln in chain {
        if let a = profile.layers[ln]?.bindings[controlId] {
            return (a, ln)
        }
    }
    if let a = profile.global[controlId] {
        return (a, "Global")
    }
    return (nil, "")
}

public func knownModifiers(in profile: ProfileConfig) -> [String] {
    var names: [String] = []
    let tables = [profile.global] + profile.orderedLayerNames.compactMap { profile.layers[$0]?.bindings }
    for tbl in tables {
        for action in tbl.values where action.type == "modifier" {
            let n = action.string("name")
            if !n.isEmpty && !names.contains(n) {
                names.append(n)
            }
        }
    }
    return names
}

public func describeAction(_ a: ActionConfig?) -> String {
    guard let a else { return "—" }
    switch a.type {
    case "none":
        return "(blocked)"
    case "key":
        let mods = a.stringArray("modifiers").map { $0.capitalized }.joined(separator: "+")
        let key = a.string("key", default: "?")
        let mode = a.string("mode", default: "tap")
        return "Key \(mods.isEmpty ? "" : "\(mods)+")\(key) [\(mode)]"
    case "jog_scroll":
        let mods = a.stringArray("modifiers").joined(separator: "+")
        var s = "Scroll \(a.string("backward"))/\(a.string("forward"))"
        if !mods.isEmpty { s += " (\(mods))" }
        let fast = a.int("fast_threshold")
        if fast > 0 { s += ", fast>\(fast)" }
        return s
    case "mcu_fader":
        return "MCU Fader (Strip \(a.int("slot") + 1))"
    case "mcu_vpot":
        return "MCU V-Pot (Strip \(a.int("slot") + 1))"
    case "mcu_button":
        return "MCU \(a.string("kind", default: "mute").capitalized) (Strip \(a.int("slot") + 1))"
    case "midi_cc":
        return "MIDI CC \(a.int("cc")) Ch \(a.int("channel", default: 1))"
    case "clip_zoom":
        return "Clip Zoom (Resolve Studio)"
    case "clip_prop":
        return "Clip \(a.string("prop", default: "Pan")) (Resolve Studio)"
    case "fader_steps":
        let t = a.string("title", default: "Steps")
        return "Fader Steps (\(t.isEmpty ? "keys" : t))"
    case "mcu_note":
        let t = a.string("title")
        return "MCU Note \(a.int("note"))" + (t.isEmpty ? "" : " (\(t))")
    case "jog_shuttle":
        return "Shuttle (J/K/L)"
    case "bank":
        return a.int("direction", default: 1) > 0 ? "Bank Next ▶" : "◀ Bank Prev"
    case "layer":
        let mode = a.string("mode", default: "next")
        return "Layer \(mode)" + (mode == "set" ? " → \(a.string("name"))" : "")
    case "modifier":
        return "Hold Modifier: \(a.string("name"))"
    default:
        return a.type
    }
}

private let modSymbols: [String: String] = ["cmd": "⌘", "shift": "⇧", "alt": "⌥", "ctrl": "⌃"]
private let keySymbols: [String: String] = [
    "space": "Space", "home": "Home", "end": "End", "left": "←", "right": "→",
    "up": "↑", "down": "↓", "backspace": "⌫", "delete": "⌦", "enter": "↩",
    "tab": "⇥", "esc": "⎋",
]

public func shortLabel(_ a: ActionConfig?) -> String {
    guard let a else { return "" }
    let title = {
        let t = a.string("title")
        if !t.isEmpty { return t }
        return a.string("log").components(separatedBy: " (").first ?? ""
    }()

    switch a.type {
    case "key":
        let mods = a.stringArray("modifiers").map { modSymbols[$0] ?? $0 }.joined()
        let rawKey = a.string("key")
        let keyTxt = keySymbols[rawKey.lowercased()] ?? rawKey.uppercased()
        let combo = mods + keyTxt
        return title.isEmpty ? combo : "\(title)\n\(combo)"
    case "jog_scroll":
        if !title.isEmpty { return title }
        let fwd = a.string("forward")
        if fwd == "down" || fwd == "up" { return "Edit points" }
        if fwd == "." || fwd == "," { return "Nudge" }
        return a.stringArray("modifiers").contains("shift") ? "1 second" : "Frame"
    case "mcu_fader": return "Fader \(a.int("slot") + 1)"
    case "mcu_vpot": return "V-Pot \(a.int("slot") + 1)"
    case "mcu_button": return "\(a.string("kind", default: "mute").capitalized) \(a.int("slot") + 1)"
    case "midi_cc": return "CC \(a.int("cc"))"
    case "clip_zoom", "clip_prop":
        if !title.isEmpty { return title }
        let prop = a.string("prop", default: "Zoom")
        return prop == "RotationAngle" ? "Rotate" : prop
    case "fader_steps": return title.isEmpty ? "Steps" : title
    case "mcu_note": return title.isEmpty ? "MCU \(a.int("note"))" : title
    case "jog_shuttle": return title.isEmpty ? "Shuttle" : title
    case "bank": return a.int("direction", default: 1) > 0 ? "Bank ▶" : "◀ Bank"
    case "layer":
        switch a.string("mode", default: "next") {
        case "next": return "Layer ▶"
        case "prev": return "◀ Layer"
        default: return a.string("name", default: "Layer")
        }
    case "modifier": return "Hold\n\(a.string("name"))"
    case "none": return "blocked"
    default: return a.type
    }
}

// MARK: - LED Conditions

public func describeCondition(_ c: [String: JSONValue]) -> String {
    if case .array(let arr) = c["any"] {
        return arr.compactMap { if case .object(let o) = $0 { return describeCondition(o) }; return nil }
            .joined(separator: " OR ")
    }
    if case .array(let arr) = c["all"] {
        return arr.compactMap { if case .object(let o) = $0 { return describeCondition(o) }; return nil }
            .joined(separator: " AND ")
    }
    if case .object(let sub) = c["not"] {
        return "NOT " + describeCondition(sub)
    }
    if let ctrl = c["control"]?.stringValue { return "\(ctrl) held" }
    if let st = c["state"]?.stringValue { return "state: \(st)" }
    if let ln = c["layer"]?.stringValue { return "layer = \(ln)" }
    if let mod = c["modifier"]?.stringValue { return "modifier \(mod) held" }
    if let slot = c["solo"]?.intValue { return "strip slot \(slot + 1) soloed" }
    if c["always"]?.boolValue == true { return "always" }
    return "?"
}

public struct LedEvalContext: Sendable {
    public var buttonState: [String: Bool]
    public var isPlaying: Bool
    public var layer: String
    public var heldModifiers: [String]
    public var soloState: [Int: Bool]
    public var bankOffset: Int

    public init(
        buttonState: [String: Bool] = [:],
        isPlaying: Bool = false,
        layer: String = "",
        heldModifiers: [String] = [],
        soloState: [Int: Bool] = [:],
        bankOffset: Int = 0
    ) {
        self.buttonState = buttonState
        self.isPlaying = isPlaying
        self.layer = layer
        self.heldModifiers = heldModifiers
        self.soloState = soloState
        self.bankOffset = bankOffset
    }
}

public func evaluateCondition(_ c: [String: JSONValue], ctx: LedEvalContext) -> Bool {
    if case .array(let arr) = c["any"] {
        return arr.contains { if case .object(let o) = $0 { return evaluateCondition(o, ctx: ctx) }; return false }
    }
    if case .array(let arr) = c["all"] {
        return arr.allSatisfy { if case .object(let o) = $0 { return evaluateCondition(o, ctx: ctx) }; return false }
    }
    if case .object(let sub) = c["not"] {
        return !evaluateCondition(sub, ctx: ctx)
    }
    if let ctrl = c["control"]?.stringValue {
        return ctx.buttonState[ctrl] ?? false
    }
    if let st = c["state"]?.stringValue {
        return st == "is_playing" ? ctx.isPlaying : false
    }
    if let ln = c["layer"]?.stringValue {
        return ctx.layer == ln
    }
    if let mod = c["modifier"]?.stringValue {
        return ctx.heldModifiers.contains(mod)
    }
    if let slot = c["solo"]?.intValue {
        return ctx.soloState[ctx.bankOffset + slot] ?? false
    }
    return c["always"]?.boolValue ?? false
}

// MARK: - Validation

public func validateConfig(_ cfg: AppConfig) -> [String] {
    var problems: [String] = []
    if cfg.controls.isEmpty {
        problems.append("No controls defined.")
    }
    if cfg.profiles.isEmpty {
        problems.append("No profiles defined.")
    }
    for (pn, p) in cfg.profiles where p.layers.isEmpty {
        problems.append("Profile '\(pn)' has no layers.")
    }
    return problems
}
