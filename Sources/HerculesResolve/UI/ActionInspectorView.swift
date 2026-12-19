import HerculesResolveCore
import SwiftUI

/// Reusable, clean editor for any `ActionConfig` (used in the right inspector, Mapping sheet, and Learn sheet).
struct ActionEditorForm: View {
    let allowedTypes: [String]
    @Binding var action: ActionConfig

    static let typeTitles: [String: String] = [
        "none": "Block / Do Nothing",
        "key": "Keyboard Shortcut",
        "jog_scroll": "Jog / Encoder Scroll",
        "jog_shuttle": "Jog Shuttle (J/K/L)",
        "mcu_fader": "Fairlight MCU Fader",
        "mcu_vpot": "Fairlight MCU V-Pot",
        "mcu_button": "Fairlight Strip Button",
        "mcu_note": "Fairlight Transport / Auto",
        "midi_cc": "Generic MIDI CC",
        "clip_prop": "Clip Property (Studio)",
        "clip_zoom": "Clip Zoom (Studio)",
        "fader_steps": "Fader as Stepped Keys",
        "bank": "Track Bank Switch",
        "layer": "Layer Switch",
        "modifier": "Hold Modifier",
    ]

    private let allMods: [(id: String, symbol: String)] = [
        ("cmd", "⌘"), ("shift", "⇧"), ("alt", "⌥"), ("ctrl", "⌃"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Action", selection: Binding(
                get: { allowedTypes.contains(action.type) ? action.type : (allowedTypes.first ?? "none") },
                set: { newType in
                    if newType != action.type {
                        action = Self.defaultAction(for: newType)
                    }
                }
            )) {
                ForEach(allowedTypes, id: \.self) { t in
                    Text(Self.typeTitles[t] ?? t).tag(t)
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .frame(maxWidth: .infinity)

            fieldsForType(action.type)
        }
    }

    static func defaultAction(for type: String) -> ActionConfig {
        switch type {
        case "key": return ActionConfig(["type": .string("key"), "key": .string("space"), "mode": .string("tap")])
        case "jog_scroll": return ActionConfig([
            "type": .string("jog_scroll"), "forward": .string("right"), "backward": .string("left"),
            "ticks_per_step": .int(1), "max_repeat": .int(8),
        ])
        case "jog_shuttle": return ActionConfig([
            "type": .string("jog_shuttle"), "forward": .string("l"), "backward": .string("j"),
            "stop": .string("k"), "ticks_per_level": .int(2), "max_level": .int(3), "idle_ms": .int(350),
        ])
        case "mcu_fader": return ActionConfig(["type": .string("mcu_fader"), "slot": .int(0)])
        case "mcu_vpot": return ActionConfig(["type": .string("mcu_vpot"), "slot": .int(0)])
        case "mcu_button": return ActionConfig(["type": .string("mcu_button"), "kind": .string("mute"), "slot": .int(0)])
        case "mcu_note": return ActionConfig(["type": .string("mcu_note"), "note": .int(94)])
        case "midi_cc": return ActionConfig(["type": .string("midi_cc"), "channel": .int(1), "cc": .int(1)])
        case "clip_prop": return ActionConfig([
            "type": .string("clip_prop"), "prop": .string("Pan"), "min": .int(-1000), "max": .int(1000),
            "pickup": .bool(true), "smooth": .int(35),
        ])
        case "clip_zoom": return ActionConfig([
            "type": .string("clip_zoom"), "factor_pct": .int(2), "smooth": .int(35), "title": .string("Zoom"),
        ])
        case "fader_steps": return ActionConfig([
            "type": .string("fader_steps"), "up_key": .string("="), "up_modifiers": .array([.string("cmd")]),
            "down_key": .string("-"), "down_modifiers": .array([.string("cmd")]),
            "units_per_step": .int(12), "title": .string("Zoom"),
        ])
        case "bank": return ActionConfig(["type": .string("bank"), "direction": .int(1)])
        case "layer": return ActionConfig(["type": .string("layer"), "mode": .string("next")])
        case "modifier": return ActionConfig(["type": .string("modifier"), "name": .string("TRIM")])
        default: return ActionConfig(["type": .string("none")])
        }
    }

    @ViewBuilder
    private func fieldsForType(_ t: String) -> some View {
        switch t {
        case "none":
            Text("Blocks any inherited binding from parent layers or Global.")
                .font(.caption)
                .foregroundColor(StudioTheme.textSecondary)

        case "key":
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Text("Modifiers").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    modPills(key: "modifiers")
                }
                textRow("Key", key: "key", placeholder: "e.g. space, z, left, [")
                textRow("Label", key: "title", placeholder: "Optional pill label")
                HStack {
                    Text("Mode").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    Picker("", selection: stringBinding("mode", default: "tap")) {
                        Text("Tap").tag("tap")
                        Text("Hold while pressed").tag("hold")
                    }.labelsHidden()
                }
                HStack {
                    Text("Play LED").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    Picker("", selection: stringBinding("play_state", default: "")) {
                        Text("No change").tag("")
                        Text("Toggle playing").tag("toggle")
                        Text("Set stopped").tag("stop")
                    }.labelsHidden()
                }
            }

        case "jog_scroll":
            VStack(alignment: .leading, spacing: 8) {
                textRow("Forward", key: "forward", placeholder: "right")
                textRow("Backward", key: "backward", placeholder: "left")
                HStack(spacing: 6) {
                    Text("Modifiers").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    modPills(key: "modifiers")
                }
                intRow("Ticks/step", key: "ticks_per_step", range: 1...64, default: 1)
                intRow("Fast thr.", key: "fast_threshold", range: 0...64, default: 0)
                if action.int("fast_threshold") > 0 {
                    HStack(spacing: 6) {
                        Text("Fast mod").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                        modPills(key: "fast_modifiers")
                    }
                }
                Toggle("Invert direction", isOn: boolBinding("invert", default: false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

        case "jog_shuttle":
            VStack(alignment: .leading, spacing: 8) {
                textRow("Forward", key: "forward", placeholder: "l")
                textRow("Reverse", key: "backward", placeholder: "j")
                textRow("Stop", key: "stop", placeholder: "k")
                intRow("Ticks/lvl", key: "ticks_per_level", range: 1...32, default: 2)
                intRow("Max speed", key: "max_level", range: 1...6, default: 3)
                intRow("Idle (ms)", key: "idle_ms", range: 100...2000, default: 350)
            }

        case "mcu_fader", "mcu_vpot":
            intRow("Strip slot", key: "slot", range: 0...7, default: 0)

        case "mcu_button":
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Button").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    Picker("", selection: stringBinding("kind", default: "mute")) {
                        Text("Mute").tag("mute")
                        Text("Solo").tag("solo")
                        Text("Rec Arm").tag("rec")
                        Text("Select").tag("select")
                    }.labelsHidden()
                }
                intRow("Strip slot", key: "slot", range: 0...7, default: 0)
            }

        case "mcu_note":
            VStack(alignment: .leading, spacing: 8) {
                intRow("MCU note", key: "note", range: 0...127, default: 94)
                textRow("Label", key: "title", placeholder: "e.g. Play")
            }

        case "midi_cc":
            VStack(alignment: .leading, spacing: 8) {
                intRow("Channel", key: "channel", range: 1...16, default: 1)
                intRow("CC #", key: "cc", range: 0...127, default: 1)
            }

        case "clip_prop":
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Property").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    Picker("", selection: stringBinding("prop", default: "Pan")) {
                        Text("Pan").tag("Pan")
                        Text("Tilt").tag("Tilt")
                        Text("Rotation").tag("RotationAngle")
                        Text("Opacity").tag("Opacity")
                    }.labelsHidden()
                }
                intRow("Min", key: "min", range: -100000...100000, default: -1000)
                intRow("Max", key: "max", range: -100000...100000, default: 1000)
                intRow("Smooth", key: "smooth", range: 5...100, default: 35)
                Toggle("Soft takeover (pickup)", isOn: boolBinding("pickup", default: true))
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

        case "clip_zoom":
            VStack(alignment: .leading, spacing: 8) {
                intRow("Step (%)", key: "factor_pct", range: 1...20, default: 2)
                intRow("Smooth", key: "smooth", range: 5...100, default: 35)
                Toggle("Invert direction", isOn: boolBinding("invert", default: false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

        case "fader_steps":
            VStack(alignment: .leading, spacing: 8) {
                textRow("Up key", key: "up_key", placeholder: "=")
                HStack(spacing: 6) {
                    Text("Up mods").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    modPills(key: "up_modifiers")
                }
                textRow("Down key", key: "down_key", placeholder: "-")
                HStack(spacing: 6) {
                    Text("Down mod").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    modPills(key: "down_modifiers")
                }
                intRow("Travel/step", key: "units_per_step", range: 1...64, default: 12)
                Toggle("Zoom to fit at min (⇧Z)", isOn: boolBinding("fit_at_min", default: false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Toggle("Invert direction", isOn: boolBinding("invert", default: false))
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

        case "bank":
            HStack {
                Text("Direction").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                Picker("", selection: intBinding("direction", default: 1)) {
                    Text("Next bank ▶").tag(1)
                    Text("◀ Previous bank").tag(-1)
                }.labelsHidden()
            }

        case "layer":
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Mode").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 66, alignment: .leading)
                    Picker("", selection: stringBinding("mode", default: "next")) {
                        Text("Next layer").tag("next")
                        Text("Previous layer").tag("prev")
                        Text("Jump to layer").tag("set")
                    }.labelsHidden()
                }
                if action.string("mode") == "set" {
                    textRow("Layer", key: "name", placeholder: "Layer name")
                }
            }

        case "modifier":
            textRow("Name", key: "name", placeholder: "e.g. TRIM")

        default:
            EmptyView()
        }
    }

    // MARK: - Field Helpers

    private func modPills(key: String) -> some View {
        HStack(spacing: 4) {
            let current = Set(action.stringArray(key))
            ForEach(allMods, id: \.id) { m in
                let isOn = current.contains(m.id)
                Button(m.symbol) {
                    var next = action.stringArray(key)
                    if isOn { next.removeAll { $0 == m.id } } else { next.append(m.id) }
                    action.set(key, next.isEmpty ? nil : .array(next.map { .string($0) }))
                }
                .buttonStyle(StudioSecondaryButtonStyle(active: isOn))
            }
        }
    }

    private func textRow(_ label: String, key: String, placeholder: String) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundColor(StudioTheme.textSecondary)
                .frame(width: 66, alignment: .leading)
            TextField(placeholder, text: stringBinding(key, default: ""))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12))
        }
    }

    private func intRow(_ label: String, key: String, range: ClosedRange<Int>, default def: Int) -> some View {
        HStack(spacing: 6) {
            Text(label)
                .font(.caption)
                .foregroundColor(StudioTheme.textSecondary)
                .frame(width: 66, alignment: .leading)
            TextField("", value: intBinding(key, default: def), format: .number)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 12).monospacedDigit())
                .frame(width: 72)
            Stepper("", value: intBinding(key, default: def), in: range)
                .labelsHidden()
            Spacer()
        }
    }

    private func stringBinding(_ key: String, default def: String) -> Binding<String> {
        Binding(
            get: { action.string(key, default: def) },
            set: { val in
                let trimmed = val.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty && key != "key" && key != "name" {
                    action.set(key, nil)
                } else {
                    action.set(key, .string(trimmed))
                }
            }
        )
    }

    private func intBinding(_ key: String, default def: Int) -> Binding<Int> {
        Binding(
            get: { action.int(key, default: def) },
            set: { action.set(key, .int($0)) }
        )
    }

    private func boolBinding(_ key: String, default def: Bool) -> Binding<Bool> {
        Binding(
            get: { action.bool(key, default: def) },
            set: { action.set(key, .bool($0)) }
        )
    }
}

/// Right-hand Blackmagic-style inspector panel for the selected control + draggable Action Library.
struct ActionInspectorView: View {
    @ObservedObject var engine: ControllerEngine
    let scope: String
    let modifier: String?
    @Binding var selectedControlId: String?
    let onApplyPreset: (String, String) -> Void

    @State private var draftAction = ActionConfig()
    @State private var searchText = ""
    @State private var selectedCategory = "All"
    @State private var feedbackMessage: String?

    private var selectedControl: ControlDef? {
        selectedControlId.flatMap { engine.config.controls[$0] }
    }

    private var ownBinding: ActionConfig? {
        guard let cid = selectedControlId else { return nil }
        let prof = engine.config.currentProfile
        if scope == kGlobalScope { return prof.global[cid] }
        guard let layer = prof.layers[scope] else { return nil }
        if let mod = modifier { return layer.modifiers[mod]?[cid] }
        return layer.bindings[cid]
    }

    private var effectiveBinding: (action: ActionConfig?, source: String) {
        guard let cid = selectedControlId else { return (nil, "") }
        if let own = ownBinding { return (own, "this layer") }
        if scope == kGlobalScope { return (nil, "") }
        let mods = modifier.map { [$0] } ?? []
        return resolveBinding(profile: engine.config.currentProfile, layer: scope, mods: mods, controlId: cid)
    }

    private var filteredPresets: [ActionPreset] {
        PresetLibrary.all.filter { p in
            if selectedCategory != "All" && p.category != selectedCategory { return false }
            if let ctrl = selectedControl, p.controlType != ctrl.type { return false }
            if !searchText.isEmpty {
                let q = searchText.lowercased()
                return p.title.lowercased().contains(q) || p.category.lowercased().contains(q)
            }
            return true
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Selected control editor card
            StudioCard {
                VStack(alignment: .leading, spacing: 10) {
                    if let cid = selectedControlId, let ctrl = selectedControl {
                        HStack(alignment: .firstTextBaseline) {
                            Text(ctrl.label)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(StudioTheme.textPrimary)
                            Spacer()
                            Text(ctrl.type.displayName)
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(StudioTheme.amber)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(StudioTheme.amber.opacity(0.14))
                                .clipShape(Capsule())
                        }

                        let scopeLabel = (scope == kGlobalScope ? "Global" : scope) + (modifier.map { " + \($0)" } ?? "")
                        Text("byte \(ctrl.byte) · \(ctrl.mask) · \(scopeLabel)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(StudioTheme.textSecondary)

                        let eff = effectiveBinding
                        HStack(spacing: 4) {
                            Text("Active:")
                                .font(.caption)
                                .foregroundColor(StudioTheme.textSecondary)
                            Text(describeAction(eff.action))
                                .font(.caption.weight(.medium))
                                .foregroundColor(StudioTheme.textPrimary)
                                .lineLimit(2)
                            if ownBinding == nil && eff.action != nil {
                                Text("(\(eff.source))")
                                    .font(.caption2)
                                    .foregroundColor(StudioTheme.textSecondary)
                            }
                        }

                        Divider().overlay(StudioTheme.hairline)

                        ActionEditorForm(allowedTypes: ctrl.type.allowedActionTypes, action: $draftAction)

                        HStack(spacing: 8) {
                            Button("Apply") {
                                commitBinding(cid: cid, action: draftAction)
                            }
                            .buttonStyle(StudioPrimaryButtonStyle())
                            .frame(maxWidth: .infinity)

                            Button("Clear") {
                                commitBinding(cid: cid, action: nil)
                            }
                            .buttonStyle(StudioSecondaryButtonStyle())
                            .disabled(ownBinding == nil)
                        }
                    } else {
                        VStack(spacing: 6) {
                            Image(systemName: "hand.tap")
                                .font(.system(size: 22))
                                .foregroundColor(StudioTheme.amber.opacity(0.8))
                            Text("Select a Control")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(StudioTheme.textPrimary)
                            Text("Click any button, fader, knob, or jog wheel on the controller — or drag an action below straight onto it.")
                                .font(.caption)
                                .foregroundColor(StudioTheme.textSecondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }

                    if let msg = feedbackMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundColor(StudioTheme.amber)
                    }
                }
            }

            // Action library card
            StudioCard {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("ACTION LIBRARY")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundColor(StudioTheme.textSecondary)
                        Spacer()
                        Text("Drag or double-click")
                            .font(.system(size: 10))
                            .foregroundColor(StudioTheme.textSecondary.opacity(0.8))
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption)
                            .foregroundColor(StudioTheme.textSecondary)
                        TextField("Search actions…", text: $searchText)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundColor(StudioTheme.textSecondary)
                            }.buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(StudioTheme.canvas)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioTheme.hairline, lineWidth: 1))

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(["All"] + PresetLibrary.categories, id: \.self) { cat in
                                Button(cat) { selectedCategory = cat }
                                    .font(.system(size: 10, weight: .medium))
                                    .foregroundColor(selectedCategory == cat ? .black : StudioTheme.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(
                                        Capsule().fill(selectedCategory == cat ? StudioTheme.amber : StudioTheme.elevated)
                                    )
                                    .buttonStyle(.plain)
                            }
                        }
                    }

                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(filteredPresets) { preset in
                                HStack(spacing: 8) {
                                    Text(preset.category)
                                        .font(.system(size: 10, weight: .medium))
                                        .foregroundColor(StudioTheme.textSecondary)
                                        .frame(width: 66, alignment: .leading)
                                        .lineLimit(1)
                                    Text(preset.title)
                                        .font(.system(size: 12))
                                        .foregroundColor(StudioTheme.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(shortLabel(preset.action).replacingOccurrences(of: "\n", with: " "))
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundColor(StudioTheme.textSecondary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(StudioTheme.canvas.opacity(0.6))
                                )
                                .contentShape(Rectangle())
                                .onTapGesture(count: 2) {
                                    if let cid = selectedControlId {
                                        onApplyPreset(cid, preset.id)
                                    }
                                }
                                .onDrag {
                                    NSItemProvider(object: preset.id as NSString)
                                }
                            }
                        }
                    }
                }
            }
            .frame(maxHeight: .infinity)
        }
        .onChange(of: selectedControlId) { _ in syncDraft() }
        .onChange(of: scope) { _ in syncDraft() }
        .onChange(of: modifier) { _ in syncDraft() }
        .onChange(of: engine.config) { _ in syncDraft() }
        .onAppear { syncDraft() }
    }

    private func syncDraft() {
        feedbackMessage = nil
        if let own = ownBinding {
            draftAction = own
        } else if let ctrl = selectedControl {
            draftAction = ActionEditorForm.defaultAction(for: ctrl.type.allowedActionTypes.first ?? "none")
        }
    }

    private func commitBinding(cid: String, action: ActionConfig?) {
        var prof = engine.config.currentProfile
        if scope == kGlobalScope {
            prof.global[cid] = action
        } else if var layer = prof.layers[scope] {
            if let mod = modifier {
                var tbl = layer.modifiers[mod] ?? [:]
                tbl[cid] = action
                layer.modifiers[mod] = tbl
            } else {
                layer.bindings[cid] = action
            }
            prof.layers[scope] = layer
        }
        engine.config.currentProfile = prof
        engine.saveAndReload()
    }
}
