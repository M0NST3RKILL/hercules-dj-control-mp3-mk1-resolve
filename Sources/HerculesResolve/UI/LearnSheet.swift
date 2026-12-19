import HerculesResolveCore
import SwiftUI

struct LearnSheet: View {
    @ObservedObject var engine: ControllerEngine
    @Environment(\.dismiss) private var dismiss

    @State private var controlId = ""
    @State private var label = ""
    @State private var controlType: ControlType = .button
    @State private var scope = ""
    @State private var modifier = ""
    @State private var action = ActionConfig(["type": .string("key"), "key": .string("space")])
    @State private var existingId: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Learn / Map Control")
                        .font(.system(size: 16, weight: .semibold))
                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(StudioTheme.amber)
                }
                Spacer()
                Button("Close") { dismiss() }
                    .buttonStyle(StudioSecondaryButtonStyle())
            }

            Divider().overlay(StudioTheme.hairline)

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Control ID").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 82, alignment: .leading)
                    TextField("e.g. button_b4_08", text: $controlId)
                        .textFieldStyle(.roundedBorder)
                        .disabled(existingId != nil)
                }
                HStack {
                    Text("Label").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 82, alignment: .leading)
                    TextField("Human-readable label", text: $label)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Text("Type").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 82, alignment: .leading)
                    Picker("", selection: $controlType) {
                        ForEach(ControlType.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden()
                    .onChange(of: controlType) { t in
                        if !t.allowedActionTypes.contains(action.type) {
                            action = ActionEditorForm.defaultAction(for: t.allowedActionTypes.first ?? "none")
                        }
                    }
                }
                HStack {
                    Text("Bind in").font(.caption).foregroundColor(StudioTheme.textSecondary).frame(width: 82, alignment: .leading)
                    Picker("", selection: $scope) {
                        ForEach(engine.config.currentProfile.orderedLayerNames, id: \.self) { Text($0).tag($0) }
                        Text("Global").tag(kGlobalScope)
                    }.labelsHidden()
                }
            }

            StudioCard {
                ActionEditorForm(allowedTypes: controlType.allowedActionTypes, action: $action)
            }

            HStack {
                Button("Re-learn") {
                    engine.lastLearned = nil
                    existingId = nil
                    controlId = ""
                    label = ""
                }
                .buttonStyle(StudioSecondaryButtonStyle())

                Spacer()

                Button("Save Control & Binding") {
                    commit()
                }
                .buttonStyle(StudioPrimaryButtonStyle())
                .disabled(engine.lastLearned == nil || controlId.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(18)
        .frame(width: 480)
        .background(StudioTheme.panel)
        .onAppear {
            scope = engine.activeLayer.isEmpty ? kGlobalScope : engine.activeLayer
            engine.setLearnMode(true)
        }
        .onDisappear {
            engine.setLearnMode(false)
        }
        .onChange(of: engine.lastLearned) { cap in
            guard let cap else { return }
            let maskStr = hexString(cap.mask)
            let found = engine.config.controls.first {
                $0.value.byte == cap.byte && $0.value.maskInt == cap.mask
            }?.key
            existingId = found
            controlType = cap.kind
            controlId = found ?? "\(cap.kind.rawValue)_b\(cap.byte)_\(maskStr.dropFirst(2).lowercased())"
            label = found.flatMap { engine.config.controls[$0]?.label }
                ?? "Learned \(cap.kind.rawValue) byte \(cap.byte) \(maskStr)"
            if !cap.kind.allowedActionTypes.contains(action.type) {
                action = ActionEditorForm.defaultAction(for: cap.kind.allowedActionTypes.first ?? "none")
            }
        }
    }

    private var statusText: String {
        if let cap = engine.lastLearned {
            let maskStr = hexString(cap.mask)
            if let existing = existingId {
                return "Captured \(cap.kind.rawValue) (byte \(cap.byte), \(maskStr)) — already defined as '\(existing)'."
            }
            return "Captured \(cap.kind.rawValue): byte \(cap.byte), mask \(maskStr)."
        }
        return "Listening… press a button, move a fader/knob, or spin a jog wheel. (Actions suspended)"
    }

    private func commit() {
        guard let cap = engine.lastLearned else { return }
        let cid = controlId.trimmingCharacters(in: .whitespaces)
        guard !cid.isEmpty else { return }

        if engine.config.controls[cid] == nil {
            engine.config.controls[cid] = ControlDef(
                label: label.trimmingCharacters(in: .whitespaces).isEmpty ? cid : label,
                group: "Learned",
                type: controlType,
                byte: cap.byte,
                mask: hexString(cap.mask),
                wrap: controlType == .encoder ? 256 : nil
            )
        } else if !label.trimmingCharacters(in: .whitespaces).isEmpty {
            engine.config.controls[cid]?.label = label
        }

        if action.type != "none" {
            var prof = engine.config.currentProfile
            if scope == kGlobalScope {
                prof.global[cid] = action
            } else if var layer = prof.layers[scope] {
                layer.bindings[cid] = action
                prof.layers[scope] = layer
            }
            engine.config.currentProfile = prof
        }
        engine.saveAndReload()
        engine.lastLearned = nil
        existingId = nil
        controlId = ""
        label = ""
    }
}
