import AppKit
import HerculesResolveCore
import SwiftUI

struct AdvancedToolsView: View {
    enum SubTab: String, CaseIterable {
        case inspector = "Byte Inspector"
        case leds = "LED Matrix"
        case log = "Activity Log"
    }

    @ObservedObject var engine: ControllerEngine
    let initialTab: SubTab
    let onOpenLearn: () -> Void
    @State private var subTab: SubTab

    init(engine: ControllerEngine, initialTab: SubTab = .inspector, onOpenLearn: @escaping () -> Void) {
        self.engine = engine
        self.initialTab = initialTab
        self.onOpenLearn = onOpenLearn
        _subTab = State(initialValue: initialTab)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Picker("", selection: $subTab) {
                    ForEach(SubTab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .frame(width: 340)
                Spacer()
            }

            switch subTab {
            case .inspector:
                ByteInspectorView(engine: engine, onOpenLearn: onOpenLearn)
            case .leds:
                LedMatrixView(engine: engine)
            case .log:
                ActivityLogView(engine: engine)
            }
        }
        .padding(14)
    }
}

// MARK: - Byte Inspector

struct ByteInspectorView: View {
    @ObservedObject var engine: ControllerEngine
    let onOpenLearn: () -> Void

    @State private var prevBytes: [UInt8] = []
    @State private var hotIndices: Set<Int> = []

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 10), count: 6)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Live HID input report (raw[0] = report ID). Changed bytes flash amber.")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Button("Learn / Map Control…", action: onOpenLearn)
                    .buttonStyle(StudioSecondaryButtonStyle())
            }

            let count = min(max(18, engine.rawPacket.count), 24)
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(0..<count, id: \.self) { idx in
                    let val: UInt8? = idx < engine.rawPacket.count ? engine.rawPacket[idx] : nil
                    let isHot = hotIndices.contains(idx)
                    VStack(spacing: 3) {
                        Text("raw[\(idx)]")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(StudioTheme.textSecondary)
                        Text(val.map { String(format: "%02X", $0) } ?? "--")
                            .font(.system(size: 20, weight: .semibold, design: .monospaced))
                            .foregroundColor(isHot ? StudioTheme.amber : StudioTheme.textPrimary)
                        Text(val.map { binary8($0) } ?? "--------")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundColor(StudioTheme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(isHot ? StudioTheme.amber.opacity(0.22) : StudioTheme.panel)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .stroke(isHot ? StudioTheme.amber : StudioTheme.hairline, lineWidth: 1)
                    )
                }
            }
            Spacer()
        }
        .onChange(of: engine.rawPacket) { newPkt in
            var changed = Set<Int>()
            for i in 0..<min(newPkt.count, prevBytes.count) where newPkt[i] != prevBytes[i] {
                changed.insert(i)
            }
            prevBytes = newPkt
            if !changed.isEmpty {
                hotIndices.formUnion(changed)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    hotIndices.subtract(changed)
                }
            }
        }
    }

    private func binary8(_ v: UInt8) -> String {
        let s = String(v, radix: 2)
        return String(repeating: "0", count: max(0, 8 - s.count)) + s
    }
}

// MARK: - LED Matrix & Rules

struct LedMatrixView: View {
    @ObservedObject var engine: ControllerEngine

    @State private var testEnabled = false
    @State private var testBytes: [UInt8] = [0, 0, 0]
    @State private var ruleLed = ""
    @State private var ruleKind = "layer"
    @State private var ruleParam = ""
    @State private var ruleBlink = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            StudioCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Toggle("Test mode (drive LEDs manually)", isOn: $testEnabled)
                            .toggleStyle(.checkbox)
                            .onChange(of: testEnabled) { on in
                                engine.ledTestOverride = on ? testBytes : nil
                                engine.updateLeds()
                            }
                        Spacer()
                        Button("All On") { setAll(0xFF) }.buttonStyle(StudioSecondaryButtonStyle())
                        Button("All Off") { setAll(0x00) }.buttonStyle(StudioSecondaryButtonStyle())
                    }

                    ForEach(0..<3, id: \.self) { byteIdx in
                        HStack(spacing: 6) {
                            Text("b\(byteIdx)")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(StudioTheme.textSecondary)
                                .frame(width: 24, alignment: .leading)
                            ForEach((0..<8).reversed(), id: \.self) { bit in
                                let mask = UInt8(1 << bit)
                                let isOn = (testBytes[byteIdx] & mask) != 0
                                let ledName = engine.config.leds.values.first {
                                    $0.byte == byteIdx && $0.maskInt == Int(mask)
                                }?.label
                                Button {
                                    testBytes[byteIdx] ^= mask
                                    if testEnabled {
                                        engine.ledTestOverride = testBytes
                                        engine.updateLeds()
                                    }
                                } label: {
                                    VStack(spacing: 2) {
                                        Text(String(format: "0x%02X", mask))
                                            .font(.system(size: 10, design: .monospaced))
                                        Text(ledName ?? "—")
                                            .font(.system(size: 9))
                                            .lineLimit(1)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 5)
                                }
                                .buttonStyle(StudioSecondaryButtonStyle(active: isOn))
                            }
                        }
                    }
                }
            }

            StudioCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("FEEDBACK RULES")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(StudioTheme.textSecondary)

                    HStack(spacing: 8) {
                        Picker("LED", selection: $ruleLed) {
                            ForEach(engine.config.leds.keys.sorted(), id: \.self) { k in
                                Text("\(k) — \(engine.config.leds[k]?.label ?? k)").tag(k)
                            }
                        }.frame(width: 180)

                        Picker("When", selection: $ruleKind) {
                            Text("Layer active").tag("layer")
                            Text("Control held").tag("control")
                            Text("Modifier held").tag("modifier")
                            Text("Playing").tag("state")
                            Text("Stopped").tag("stopped")
                            Text("Always on").tag("always")
                        }.frame(width: 140)

                        if !["always", "stopped", "state"].contains(ruleKind) {
                            TextField("Parameter", text: $ruleParam)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                        }

                        Toggle("Blink", isOn: $ruleBlink).toggleStyle(.checkbox)

                        Button("Add Rule") { addRule() }
                            .buttonStyle(StudioPrimaryButtonStyle())
                            .disabled(ruleLed.isEmpty)
                    }

                    ScrollView {
                        LazyVStack(spacing: 4) {
                            let rules = engine.config.currentProfile.ledRules
                            ForEach(Array(rules.enumerated()), id: \.offset) { idx, rule in
                                HStack {
                                    Text(rule.led)
                                        .font(.system(size: 12, weight: .medium, design: .monospaced))
                                        .frame(width: 120, alignment: .leading)
                                    Text(describeCondition(rule.when) + (rule.blink == true ? "  (blinking)" : ""))
                                        .font(.system(size: 12))
                                        .foregroundColor(StudioTheme.textSecondary)
                                    Spacer()
                                    Button {
                                        var prof = engine.config.currentProfile
                                        if idx < prof.ledRules.count {
                                            prof.ledRules.remove(at: idx)
                                            engine.config.currentProfile = prof
                                            engine.saveAndReload()
                                        }
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.caption)
                                            .foregroundColor(StudioTheme.textSecondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(StudioTheme.canvas.opacity(0.4))
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if ruleLed.isEmpty { ruleLed = engine.config.leds.keys.sorted().first ?? "" }
        }
        .onDisappear {
            if testEnabled {
                testEnabled = false
                engine.ledTestOverride = nil
                engine.updateLeds()
            }
        }
    }

    private func setAll(_ val: UInt8) {
        testBytes = [val, val, val]
        if testEnabled {
            engine.ledTestOverride = testBytes
            engine.updateLeds()
        }
    }

    private func addRule() {
        guard !ruleLed.isEmpty else { return }
        let cond: [String: JSONValue]
        switch ruleKind {
        case "always": cond = ["always": .bool(true)]
        case "stopped": cond = ["not": .object(["state": .string("is_playing")])]
        case "state": cond = ["state": .string("is_playing")]
        default: cond = [ruleKind: .string(ruleParam.trimmingCharacters(in: .whitespaces))]
        }
        var prof = engine.config.currentProfile
        prof.ledRules.append(LedRule(
            led: ruleLed,
            when: cond,
            blink: ruleBlink ? true : nil,
            blinkMs: ruleBlink ? 400 : nil
        ))
        engine.config.currentProfile = prof
        engine.saveAndReload()
    }
}

// MARK: - Activity Log

struct ActivityLogView: View {
    @ObservedObject var engine: ControllerEngine

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(engine.logs.count) events")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                Spacer()
                Button("Clear") { engine.clearLogs() }
                    .buttonStyle(StudioSecondaryButtonStyle())
                Button("Open Log File") {
                    NSWorkspace.shared.open(ControllerEngine.logFileURL())
                }
                .buttonStyle(StudioSecondaryButtonStyle())
            }

            StudioCard {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(engine.logs.enumerated()), id: \.offset) { idx, line in
                                Text(line)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundColor(StudioTheme.textPrimary)
                                    .textSelection(.enabled)
                                    .id(idx)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .onChange(of: engine.logs.count) { count in
                        if count > 0 { proxy.scrollTo(count - 1, anchor: .bottom) }
                    }
                }
            }
        }
    }
}
