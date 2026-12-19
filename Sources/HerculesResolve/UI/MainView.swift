import AppKit
import HerculesResolveCore
import SwiftUI
import UniformTypeIdentifiers

enum MainSection: String, CaseIterable {
    case controller = "Controller"
    case mappings = "Mappings"
    case advanced = "Advanced"
}

struct MainView: View {
    @ObservedObject var engine: ControllerEngine
    @Binding var activeSection: MainSection
    @Binding var showLearnSheet: Bool
    var initialSelectedControlId: String? = nil
    var initialAdvancedTab: AdvancedToolsView.SubTab = .inspector

    @State private var editScope = ""
    @State private var editModifier: String? = nil
    @State private var followController = true
    @State private var selectedControlId: String? = nil
    @State private var statusNotice: String? = nil

    private var profile: ProfileConfig { engine.config.currentProfile }
    private var modifiers: [String] { knownModifiers(in: profile) }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().overlay(StudioTheme.hairline)

            if !engine.accessibilityGranted {
                accessibilityBanner
                Divider().overlay(StudioTheme.amber.opacity(0.4))
            }

            // Main content area
            Group {
                switch activeSection {
                case .controller:
                    controllerWorkspace
                case .mappings:
                    MappingsView(engine: engine, scope: $editScope, modifier: $editModifier)
                case .advanced:
                    AdvancedToolsView(
                        engine: engine,
                        initialTab: initialAdvancedTab,
                        onOpenLearn: { showLearnSheet = true }
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(StudioTheme.canvas)

            Divider().overlay(StudioTheme.hairline)
            footerBar
        }
        .background(StudioTheme.canvas)
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showLearnSheet) {
            LearnSheet(engine: engine)
        }
        .onAppear {
            if selectedControlId == nil, let initial = initialSelectedControlId {
                selectedControlId = initial
            }
            if editScope.isEmpty {
                editScope = engine.activeLayer.isEmpty
                    ? (profile.orderedLayerNames.first ?? kGlobalScope)
                    : engine.activeLayer
            }
        }
        .onChange(of: engine.activeLayer) { newLayer in
            if followController && !newLayer.isEmpty && profile.layers[newLayer] != nil {
                editScope = newLayer
            }
        }
        .onChange(of: engine.heldModifiers) { mods in
            if followController && editScope != kGlobalScope {
                editModifier = mods.last
            }
        }
    }

    // MARK: - Studio Header Bar

    private var headerBar: some View {
        HStack(spacing: 14) {
            // Connection status pill
            HStack(spacing: 7) {
                Circle()
                    .fill(engine.isConnected ? StudioTheme.green : StudioTheme.red)
                    .frame(width: 8, height: 8)
                    .shadow(color: (engine.isConnected ? StudioTheme.green : StudioTheme.red).opacity(0.6), radius: 4)
                Text(engine.isConnected ? "Hercules DJ Control MP3" : engine.statusMessage)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(StudioTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(StudioTheme.elevated)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(StudioTheme.hairline, lineWidth: 1))

            Spacer()

            // Main view switcher
            Picker("", selection: $activeSection) {
                ForEach(MainSection.allCases, id: \.self) { sec in
                    Text(sec.rawValue).tag(sec)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 280)

            Spacer()

            // Right studio controls
            Toggle("Send to Resolve", isOn: Binding(
                get: { engine.outputEnabled },
                set: { engine.setOutputEnabled($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.small)
            .font(.system(size: 12))
            .foregroundColor(StudioTheme.textPrimary)

            Button {
                showLearnSheet = true
            } label: {
                Label("Learn", systemImage: "dot.radiowaves.left.and.right")
            }
            .buttonStyle(StudioSecondaryButtonStyle())
            .help("Learn / Map Control (⌘L)")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(StudioTheme.panel)
    }

    // MARK: - Accessibility Banner

    private var accessibilityBanner: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(StudioTheme.amber)
            Text("Keyboard shortcuts are paused until you allow Hercules Resolve in **Privacy & Security ▸ Accessibility**.")
                .font(.system(size: 12))
                .foregroundColor(StudioTheme.textPrimary)
            Spacer()
            Button("Open Settings") { engine.requestAccessibility() }
                .buttonStyle(StudioPrimaryButtonStyle())
            Button("Recheck") { engine.refreshPermissions() }
                .buttonStyle(StudioSecondaryButtonStyle())
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(StudioTheme.amber.opacity(0.14))
    }

    // MARK: - Controller Workspace

    private var controllerWorkspace: some View {
        VStack(spacing: 10) {
            // Layer & Modifier selector ribbon
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Text("LAYER")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(StudioTheme.textSecondary)
                    ForEach(profile.orderedLayerNames, id: \.self) { name in
                        Button(name) {
                            followController = false
                            editScope = name
                            engine.setLayer(name)
                        }
                        .buttonStyle(StudioSecondaryButtonStyle(active: editScope == name))
                    }
                    Button("Global") {
                        followController = false
                        editScope = kGlobalScope
                        editModifier = nil
                    }
                    .buttonStyle(StudioSecondaryButtonStyle(active: editScope == kGlobalScope))
                }

                Divider().frame(height: 18).overlay(StudioTheme.hairline)

                HStack(spacing: 6) {
                    Text("HOLDING")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundColor(StudioTheme.textSecondary)
                    Button("Normal") {
                        followController = false
                        editModifier = nil
                    }
                    .buttonStyle(StudioSecondaryButtonStyle(active: editModifier == nil && editScope != kGlobalScope))
                    .disabled(editScope == kGlobalScope)

                    ForEach(modifiers, id: \.self) { m in
                        Button(m) {
                            followController = false
                            editModifier = m
                        }
                        .buttonStyle(StudioSecondaryButtonStyle(active: editModifier == m))
                        .disabled(editScope == kGlobalScope)
                    }
                }

                Spacer()

                Toggle("Follow hardware", isOn: $followController)
                    .toggleStyle(.checkbox)
                    .font(.system(size: 11))
                    .foregroundColor(StudioTheme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)

            // Centerpiece photo + right inspector
            HStack(spacing: 14) {
                VStack(spacing: 8) {
                    ControllerCanvasView(
                        states: computeControlStates(),
                        litLeds: computeLitLeds(),
                        pressedControls: engine.pressedControls,
                        faderPercents: engine.faderPercents,
                        selectedControlId: $selectedControlId,
                        onDropPreset: assignPreset
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Spare / learned controls not drawn on photo
                    let spare = engine.config.controls
                        .filter { !ControllerLayout.drawnIds.contains($0.key) }
                        .sorted { $0.value.label < $1.value.label }
                    if !spare.isEmpty {
                        HStack(spacing: 6) {
                            Text("OTHER CONTROLS")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(StudioTheme.textSecondary)
                            ForEach(spare, id: \.key) { cid, def in
                                Button(def.label) { selectedControlId = cid }
                                    .buttonStyle(StudioSecondaryButtonStyle(active: selectedControlId == cid))
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(StudioTheme.panel)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(StudioTheme.hairline, lineWidth: 1))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                ActionInspectorView(
                    engine: engine,
                    scope: editScope,
                    modifier: editModifier,
                    selectedControlId: $selectedControlId,
                    onApplyPreset: assignPreset
                )
                .frame(width: 340)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Footer Bar (Resolve Integration)

    private var footerBar: some View {
        HStack(spacing: 16) {
            // Live hardware state
            HStack(spacing: 8) {
                Text("ACTIVE LAYER:")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(StudioTheme.textSecondary)
                Text(engine.activeLayer.isEmpty ? "—" : engine.activeLayer)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(StudioTheme.amber)

                if !engine.heldModifiers.isEmpty {
                    Text("+ \(engine.heldModifiers.joined(separator: ", "))")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(StudioTheme.blue)
                }
            }

            if let notice = statusNotice {
                Text(notice)
                    .font(.system(size: 11))
                    .foregroundColor(StudioTheme.amber)
            }

            Spacer()

            // Fairlight / Resolve Studio controls
            HStack(spacing: 12) {
                let trkText = engine.trackLast > engine.trackFirst
                    ? "A\(engine.trackFirst) & A\(engine.trackLast) of \(engine.totalTracks)"
                    : "A\(engine.trackFirst) of \(engine.totalTracks)"
                HStack(spacing: 4) {
                    Image(systemName: "slider.vertical.3")
                        .font(.caption)
                        .foregroundColor(StudioTheme.amber)
                    Text(trkText + (engine.tracksDetected ? " (Resolve)" : ""))
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundColor(StudioTheme.textPrimary)
                }

                Stepper("Tracks: \(engine.config.midi.totalChannels)", value: Binding(
                    get: { engine.config.midi.totalChannels },
                    set: {
                        engine.config.midi.totalChannels = $0
                        engine.saveAndReload()
                    }
                ), in: 2...64)
                .font(.system(size: 11))
                .foregroundColor(StudioTheme.textSecondary)

                Toggle("Auto tracks", isOn: Binding(
                    get: { engine.config.midi.autoDetectTracks },
                    set: {
                        engine.config.midi.autoDetectTracks = $0
                        engine.saveAndReload()
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundColor(StudioTheme.textSecondary)
                .help("Auto-detect timeline audio tracks (DaVinci Resolve Studio)")

                Toggle("Auto layer by page", isOn: Binding(
                    get: { engine.config.currentProfile.autoLayerByPage ?? false },
                    set: {
                        var prof = engine.config.currentProfile
                        prof.autoLayerByPage = $0
                        engine.config.currentProfile = prof
                        engine.saveAndReload()
                    }
                ))
                .toggleStyle(.checkbox)
                .font(.system(size: 11))
                .foregroundColor(StudioTheme.textSecondary)
                .help("Switch layers automatically when changing Resolve pages (DaVinci Resolve Studio)")

                Button("Reset Play LED") {
                    engine.setPlaying(false)
                }
                .buttonStyle(StudioSecondaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(StudioTheme.panel)
    }

    // MARK: - Helpers

    private func computeControlStates() -> [String: ControlDisplayState] {
        var out: [String: ControlDisplayState] = [:]
        let prof = engine.config.currentProfile
        let ownTable: [String: ActionConfig] = {
            if editScope == kGlobalScope { return prof.global }
            guard let layer = prof.layers[editScope] else { return [:] }
            if let mod = editModifier { return layer.modifiers[mod] ?? [:] }
            return layer.bindings
        }()
        let mods = editModifier.map { [$0] } ?? []

        for (cid, ctrl) in engine.config.controls {
            let action: ActionConfig?
            let kind: ControlDisplayState.Kind
            let source: String
            if let own = ownTable[cid] {
                action = own
                kind = .own
                source = ""
            } else if editScope == kGlobalScope {
                action = nil
                kind = .none
                source = ""
            } else {
                let res = resolveBinding(profile: prof, layer: editScope, mods: mods, controlId: cid)
                action = res.action
                kind = res.action == nil ? .none : .inherited
                source = res.source
            }
            var tip = "\(ctrl.label)\nbyte \(ctrl.byte) / \(ctrl.mask)\n\(describeAction(action))"
            if kind == .inherited { tip += "\n(inherited from \(source))" }
            out[cid] = ControlDisplayState(label: shortLabel(action), kind: kind, tooltip: tip)
        }
        return out
    }

    private func computeLitLeds() -> Set<String> {
        var lit = Set<String>()
        for (lid, def) in engine.config.leds where (0..<3).contains(def.byte) {
            if (Int(engine.ledBytes[def.byte]) & def.maskInt) != 0 {
                lit.insert(lid)
            }
        }
        return lit
    }

    private func assignPreset(controlId: String, presetId: String) {
        guard let preset = PresetLibrary.byId[presetId],
              let ctrl = engine.config.controls[controlId] else { return }
        if preset.controlType != ctrl.type {
            showNotice("'\(preset.title)' is for \(preset.controlType.displayName) controls, not \(ctrl.label).")
            return
        }
        var prof = engine.config.currentProfile
        if editScope == kGlobalScope {
            prof.global[controlId] = preset.action
        } else if var layer = prof.layers[editScope] {
            if let mod = editModifier {
                var tbl = layer.modifiers[mod] ?? [:]
                tbl[controlId] = preset.action
                layer.modifiers[mod] = tbl
            } else {
                layer.bindings[controlId] = preset.action
            }
            prof.layers[editScope] = layer
        }
        engine.config.currentProfile = prof
        selectedControlId = controlId
        engine.saveAndReload()
        showNotice("Assigned '\(preset.title)' to \(ctrl.label)")
    }

    private func showNotice(_ text: String) {
        statusNotice = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
            if statusNotice == text { statusNotice = nil }
        }
    }
}
