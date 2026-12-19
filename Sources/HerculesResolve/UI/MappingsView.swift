import HerculesResolveCore
import SwiftUI

struct MappingsView: View {
    @ObservedObject var engine: ControllerEngine
    @Binding var scope: String
    @Binding var modifier: String?

    @State private var searchText = ""
    @State private var editingControlId: String?
    @State private var editDraft = ActionConfig()
    @State private var showAddLayer = false
    @State private var newLayerName = ""

    private var profile: ProfileConfig { engine.config.currentProfile }
    private var mods: [String] { knownModifiers(in: profile) }

    private var sortedControls: [(id: String, def: ControlDef)] {
        let all = engine.config.controls
            .map { (id: $0.key, def: $0.value) }
            .sorted { ($0.def.group ?? "", $0.def.label) < ($1.def.group ?? "", $1.def.label) }
        guard !searchText.isEmpty else { return all }
        let q = searchText.lowercased()
        return all.filter {
            $0.def.label.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
                || ($0.def.group?.lowercased().contains(q) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            // Controls bar
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Text("Scope").font(.caption).foregroundColor(StudioTheme.textSecondary)
                    Picker("", selection: $scope) {
                        ForEach(profile.orderedLayerNames, id: \.self) { Text($0).tag($0) }
                        Text("Global").tag(kGlobalScope)
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                HStack(spacing: 6) {
                    Text("Modifier").font(.caption).foregroundColor(StudioTheme.textSecondary)
                    Picker("", selection: Binding(
                        get: { modifier ?? "" },
                        set: { modifier = $0.isEmpty ? nil : $0 }
                    )) {
                        Text("Normal").tag("")
                        ForEach(mods, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 120)
                    .disabled(scope == kGlobalScope)
                }

                Spacer()

                TextField("Filter controls…", text: $searchText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 190)

                Button("Add Layer…") {
                    newLayerName = ""
                    showAddLayer = true
                }
                .buttonStyle(StudioSecondaryButtonStyle())

                Button("Delete Layer") {
                    deleteCurrentLayer()
                }
                .buttonStyle(StudioSecondaryButtonStyle())
                .disabled(scope == kGlobalScope || profile.layers.count <= 1)
            }

            // Table
            StudioCard {
                VStack(spacing: 0) {
                    HStack {
                        Text("CONTROL").frame(width: 190, alignment: .leading)
                        Text("HARDWARE").frame(width: 120, alignment: .leading)
                        Text("TYPE").frame(width: 90, alignment: .leading)
                        Text("ACTION").frame(maxWidth: .infinity, alignment: .leading)
                        Text("").frame(width: 110)
                    }
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(StudioTheme.textSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)

                    Divider().overlay(StudioTheme.hairline)

                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(sortedControls, id: \.id) { item in
                                let row = bindingInfo(for: item.id)
                                HStack {
                                    Text(item.def.label)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(StudioTheme.textPrimary)
                                        .frame(width: 190, alignment: .leading)

                                    Text("byte \(item.def.byte) / \(item.def.mask)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(StudioTheme.textSecondary)
                                        .frame(width: 120, alignment: .leading)

                                    Text(item.def.type.displayName)
                                        .font(.system(size: 11))
                                        .foregroundColor(StudioTheme.textSecondary)
                                        .frame(width: 90, alignment: .leading)

                                    Text(row.text)
                                        .font(.system(size: 12))
                                        .foregroundColor(row.isInherited ? StudioTheme.textSecondary : StudioTheme.textPrimary)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    HStack(spacing: 6) {
                                        Button("Edit") {
                                            editDraft = row.own ?? ActionEditorForm.defaultAction(
                                                for: item.def.type.allowedActionTypes.first ?? "none"
                                            )
                                            editingControlId = item.id
                                        }
                                        .buttonStyle(StudioSecondaryButtonStyle())

                                        Button("Clear") {
                                            setBinding(cid: item.id, action: nil)
                                        }
                                        .buttonStyle(StudioSecondaryButtonStyle())
                                        .disabled(row.own == nil)
                                    }
                                    .frame(width: 110, alignment: .trailing)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 6)
                                .background(StudioTheme.canvas.opacity(0.35))
                                Divider().overlay(StudioTheme.hairline.opacity(0.4))
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .sheet(isPresented: Binding(
            get: { editingControlId != nil },
            set: { if !$0 { editingControlId = nil } }
        )) {
            if let cid = editingControlId, let def = engine.config.controls[cid] {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Edit Binding — \(def.label)")
                        .font(.system(size: 15, weight: .semibold))
                    ActionEditorForm(allowedTypes: def.type.allowedActionTypes, action: $editDraft)
                    HStack {
                        Spacer()
                        Button("Cancel") { editingControlId = nil }
                            .buttonStyle(StudioSecondaryButtonStyle())
                        Button("Save") {
                            setBinding(cid: cid, action: editDraft)
                            editingControlId = nil
                        }
                        .buttonStyle(StudioPrimaryButtonStyle())
                    }
                }
                .padding(18)
                .frame(width: 420)
                .background(StudioTheme.panel)
            }
        }
        .sheet(isPresented: $showAddLayer) {
            VStack(alignment: .leading, spacing: 12) {
                Text("New Layer").font(.system(size: 15, weight: .semibold))
                TextField("Layer name", text: $newLayerName)
                    .textFieldStyle(.roundedBorder)
                Text("Inherits from: \(scope == kGlobalScope ? "None" : scope)")
                    .font(.caption)
                    .foregroundColor(StudioTheme.textSecondary)
                HStack {
                    Spacer()
                    Button("Cancel") { showAddLayer = false }.buttonStyle(StudioSecondaryButtonStyle())
                    Button("Create") {
                        addLayer()
                        showAddLayer = false
                    }
                    .buttonStyle(StudioPrimaryButtonStyle())
                    .disabled(newLayerName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(18)
            .frame(width: 340)
            .background(StudioTheme.panel)
        }
    }

    private func bindingInfo(for cid: String) -> (own: ActionConfig?, text: String, isInherited: Bool) {
        let prof = engine.config.currentProfile
        let own: ActionConfig? = {
            if scope == kGlobalScope { return prof.global[cid] }
            guard let layer = prof.layers[scope] else { return nil }
            if let mod = modifier { return layer.modifiers[mod]?[cid] }
            return layer.bindings[cid]
        }()
        if let own {
            return (own, describeAction(own), false)
        }
        if scope == kGlobalScope {
            return (nil, "—", true)
        }
        let mods = modifier.map { [$0] } ?? []
        let eff = resolveBinding(profile: prof, layer: scope, mods: mods, controlId: cid)
        if let a = eff.action {
            return (nil, "↳ \(describeAction(a))  (\(eff.source))", true)
        }
        return (nil, "—", true)
    }

    private func setBinding(cid: String, action: ActionConfig?) {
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

    private func addLayer() {
        let name = newLayerName.trimmingCharacters(in: .whitespaces)
        var prof = engine.config.currentProfile
        guard !name.isEmpty, prof.layers[name] == nil else { return }
        let parent = (scope != kGlobalScope && prof.layers[scope] != nil) ? scope : nil
        prof.layers[name] = LayerConfig(inherits: parent)
        prof.layerOrder.append(name)
        engine.config.currentProfile = prof
        engine.saveAndReload()
        scope = name
    }

    private func deleteCurrentLayer() {
        var prof = engine.config.currentProfile
        guard prof.layers[scope] != nil, prof.layers.count > 1 else { return }
        let removed = scope
        prof.layers.removeValue(forKey: removed)
        prof.layerOrder.removeAll { $0 == removed }
        for (k, var l) in prof.layers where l.inherits == removed {
            l.inherits = nil
            prof.layers[k] = l
        }
        if prof.defaultLayer == removed {
            prof.defaultLayer = prof.orderedLayerNames.first
        }
        engine.config.currentProfile = prof
        scope = prof.orderedLayerNames.first ?? kGlobalScope
        engine.saveAndReload()
    }
}
