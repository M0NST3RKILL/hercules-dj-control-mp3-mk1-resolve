import AppKit
import HerculesResolveCore
import SwiftUI
import UniformTypeIdentifiers

struct HotspotItem: Identifiable {
    enum ShapeKind { case jog, circle, rect }
    let id: String
    let shape: ShapeKind
    let cx: CGFloat
    let cy: CGFloat
    let w: CGFloat
    let h: CGFloat
}

enum ControllerLayout {
    static let canvasW: CGFloat = 2135
    static let canvasH: CGFloat = 1737
    static let visX: CGFloat = 40
    static let visY: CGFloat = 14
    static let visW: CGFloat = 2060
    static let visH: CGFloat = 1713
    static let aspect: CGFloat = visW / visH

    static let items: [HotspotItem] = [
        HotspotItem(id: "jog_a", shape: .jog, cx: 650, cy: 1255, w: 590, h: 590),
        HotspotItem(id: "jog_b", shape: .jog, cx: 1500, cy: 1255, w: 590, h: 590),
        HotspotItem(id: "vol_a", shape: .rect, cx: 660, cy: 635, w: 170, h: 470),
        HotspotItem(id: "vol_b", shape: .rect, cx: 1482, cy: 635, w: 170, h: 470),
        HotspotItem(id: "crossfader", shape: .rect, cx: 1078, cy: 1578, w: 450, h: 130),
        HotspotItem(id: "eq_high_a", shape: .circle, cx: 222, cy: 300, w: 160, h: 160),
        HotspotItem(id: "rate_a", shape: .circle, cx: 440, cy: 300, w: 160, h: 160),
        HotspotItem(id: "eq_mid_a", shape: .circle, cx: 222, cy: 590, w: 160, h: 160),
        HotspotItem(id: "eq_low_a", shape: .circle, cx: 222, cy: 850, w: 160, h: 160),
        HotspotItem(id: "rate_b", shape: .circle, cx: 1700, cy: 300, w: 160, h: 160),
        HotspotItem(id: "eq_high_b", shape: .circle, cx: 1915, cy: 300, w: 160, h: 160),
        HotspotItem(id: "eq_mid_b", shape: .circle, cx: 1915, cy: 585, w: 160, h: 160),
        HotspotItem(id: "eq_low_b", shape: .circle, cx: 1915, cy: 850, w: 160, h: 160),
        HotspotItem(id: "monitor_a", shape: .circle, cx: 450, cy: 545, w: 92, h: 92),
        HotspotItem(id: "monitor_b", shape: .circle, cx: 1690, cy: 543, w: 92, h: 92),
        HotspotItem(id: "pitch_down_a", shape: .rect, cx: 408, cy: 850, w: 76, h: 150),
        HotspotItem(id: "pitch_up_a", shape: .rect, cx: 487, cy: 850, w: 76, h: 150),
        HotspotItem(id: "pitch_down_b", shape: .rect, cx: 1657, cy: 848, w: 76, h: 150),
        HotspotItem(id: "pitch_up_b", shape: .rect, cx: 1735, cy: 848, w: 76, h: 150),
        HotspotItem(id: "fx3_a", shape: .circle, cx: 680, cy: 278, w: 88, h: 88),
        HotspotItem(id: "fx2_a", shape: .circle, cx: 792, cy: 298, w: 88, h: 88),
        HotspotItem(id: "fx1_a", shape: .circle, cx: 903, cy: 315, w: 88, h: 88),
        HotspotItem(id: "fx1_b", shape: .circle, cx: 1238, cy: 315, w: 88, h: 88),
        HotspotItem(id: "fx2_b", shape: .circle, cx: 1350, cy: 297, w: 88, h: 88),
        HotspotItem(id: "fx3_b", shape: .circle, cx: 1463, cy: 277, w: 88, h: 88),
        HotspotItem(id: "layer_a", shape: .rect, cx: 1005, cy: 388, w: 80, h: 84),
        HotspotItem(id: "layer_b", shape: .rect, cx: 1140, cy: 385, w: 80, h: 84),
        HotspotItem(id: "beatlock_a", shape: .rect, cx: 823, cy: 632, w: 76, h: 80),
        HotspotItem(id: "beatlock_b", shape: .rect, cx: 1320, cy: 630, w: 76, h: 80),
        HotspotItem(id: "load_a", shape: .rect, cx: 938, cy: 830, w: 200, h: 140),
        HotspotItem(id: "load_b", shape: .rect, cx: 1210, cy: 830, w: 200, h: 140),
        HotspotItem(id: "sync_a", shape: .rect, cx: 957, cy: 1032, w: 104, h: 104),
        HotspotItem(id: "sync_b", shape: .rect, cx: 1190, cy: 1032, w: 104, h: 104),
        HotspotItem(id: "prev_a", shape: .rect, cx: 185, cy: 1045, w: 98, h: 78),
        HotspotItem(id: "next_a", shape: .rect, cx: 290, cy: 1045, w: 98, h: 78),
        HotspotItem(id: "prev_b", shape: .rect, cx: 1858, cy: 1040, w: 98, h: 78),
        HotspotItem(id: "next_b", shape: .rect, cx: 1963, cy: 1040, w: 98, h: 78),
        HotspotItem(id: "cue_a", shape: .rect, cx: 240, cy: 1295, w: 150, h: 240),
        HotspotItem(id: "play_a", shape: .rect, cx: 330, cy: 1510, w: 190, h: 190),
        HotspotItem(id: "cue_b", shape: .rect, cx: 1905, cy: 1285, w: 150, h: 240),
        HotspotItem(id: "play_b", shape: .rect, cx: 1830, cy: 1510, w: 190, h: 190),
    ]

    static let drawnIds: Set<String> = Set(items.map(\.id))

    static let leds: [(id: String, x: CGFloat, y: CGFloat, color: Color)] = [
        ("fx_a", 910, 423, Color(red: 1, green: 0.17, blue: 0.17)),
        ("hotcue_a", 860, 467, Color(red: 1, green: 0.23, blue: 0.23)),
        ("loop_a", 827, 527, Color(red: 0.24, green: 1, blue: 0.48)),
        ("fx_b", 1237, 423, Color(red: 1, green: 0.17, blue: 0.17)),
        ("hotcue_b", 1283, 467, Color(red: 1, green: 0.23, blue: 0.23)),
        ("loop_b", 1315, 525, Color(red: 0.24, green: 1, blue: 0.48)),
        ("beatlock_a", 749, 632, Color(red: 1, green: 0.17, blue: 0.17)),
        ("beatlock_b", 1393, 632, Color(red: 1, green: 0.17, blue: 0.17)),
        ("pfl_a", 452, 632, Color(red: 0.24, green: 1, blue: 0.48)),
        ("pfl_b", 1692, 630, Color(red: 0.24, green: 1, blue: 0.48)),
    ]

    static let glows: [(id: String, x: CGFloat, y: CGFloat, radius: CGFloat)] = [
        ("play_a", 330, 1510, 120),
        ("play_b", 1830, 1510, 120),
        ("cue_a", 240, 1295, 130),
        ("cue_b", 1905, 1285, 130),
        ("beat_a", 957, 1032, 75),
        ("beat_b", 1190, 1032, 75),
    ]
}

struct ControlDisplayState {
    enum Kind { case own, inherited, none }
    let label: String
    let kind: Kind
    let tooltip: String
}

/// Interactive Stream-Deck-style view of the Hercules DJ Control MP3 with live LEDs & drag-and-drop.
struct ControllerCanvasView: View {
    let states: [String: ControlDisplayState]
    let litLeds: Set<String>
    let pressedControls: Set<String>
    let faderPercents: [String: Int]
    @Binding var selectedControlId: String?
    let onDropPreset: (String, String) -> Void

    @State private var hoveredId: String?
    @State private var dropTargetId: String?

    private static let photo: NSImage? = {
        AppResources.url(forResource: "controller", withExtension: "jpg").flatMap { NSImage(contentsOf: $0) }
    }()

    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width / ControllerLayout.visW, geo.size.height / ControllerLayout.visH)
            let drawW = ControllerLayout.visW * s
            let drawH = ControllerLayout.visH * s
            let ox = (geo.size.width - drawW) / 2 - ControllerLayout.visX * s
            let oy = (geo.size.height - drawH) / 2 - ControllerLayout.visY * s

            ZStack(alignment: .topLeading) {
                // Photo card
                Group {
                    if let img = Self.photo {
                        Image(nsImage: img)
                            .resizable()
                            .frame(width: ControllerLayout.canvasW * s, height: ControllerLayout.canvasH * s)
                            .offset(x: ox, y: oy)
                    } else {
                        Rectangle().fill(StudioTheme.elevated)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                .clipShape(
                    RoundedRectangle(cornerRadius: 24 * max(s, 0.25), style: .continuous)
                        .offset(x: (geo.size.width - drawW) / 2, y: (geo.size.height - drawH) / 2)
                        .size(width: drawW, height: drawH)
                )
                .shadow(color: .black.opacity(0.65), radius: 22, y: 10)

                // Hardware LEDs
                Canvas { ctx, _ in
                    for led in ControllerLayout.leds {
                        let px = ox + led.x * s
                        let py = oy + led.y * s
                        if litLeds.contains(led.id) {
                            let r = 46 * s
                            let grad = Gradient(colors: [.white.opacity(0.95), led.color, led.color.opacity(0)])
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                                with: .radialGradient(grad, center: CGPoint(x: px, y: py), startRadius: 0, endRadius: r)
                            )
                        } else {
                            let r = 26 * s
                            ctx.fill(
                                Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                                with: .color(Color(white: 0.09, opacity: 0.88))
                            )
                        }
                    }
                    for g in ControllerLayout.glows where litLeds.contains(g.id) {
                        let px = ox + g.x * s
                        let py = oy + g.y * s
                        let r = g.radius * s
                        let grad = Gradient(colors: [StudioTheme.amber.opacity(0.75), StudioTheme.amber.opacity(0)])
                        ctx.fill(
                            Path(ellipseIn: CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)),
                            with: .radialGradient(grad, center: CGPoint(x: px, y: py), startRadius: 0, endRadius: r)
                        )
                    }
                }
                .allowsHitTesting(false)

                // Interactive hotspots + pills
                ForEach(ControllerLayout.items) { item in
                    let st = states[item.id] ?? ControlDisplayState(label: "", kind: .none, tooltip: item.id)
                    let isSel = selectedControlId == item.id
                    let isPressed = pressedControls.contains(item.id)
                    let isHover = hoveredId == item.id || dropTargetId == item.id
                    let w = item.w * s
                    let h = item.h * s
                    let cx = ox + item.cx * s
                    let cy = oy + item.cy * s

                    ZStack {
                        hotspotShape(item.shape)
                            .fill(fillColor(isSel: isSel, isPressed: isPressed, isHover: isHover))
                            .overlay(
                                hotspotShape(item.shape)
                                    .stroke(
                                        strokeColor(kind: st.kind, isSel: isSel, isPressed: isPressed, isHover: isHover),
                                        lineWidth: isSel ? 2.5 : (isPressed ? 2.0 : (isHover ? 1.5 : 1.0))
                                    )
                            )

                        if st.kind != .none && !st.label.isEmpty {
                            let pillText: String = {
                                if let pct = faderPercents[item.id] {
                                    return "\(st.label)\n\(pct)%"
                                }
                                return st.label
                            }()
                            Text(pillText)
                                .font(.system(size: item.shape == .jog ? 12 : 9.5, weight: .semibold))
                                .multilineTextAlignment(.center)
                                .lineLimit(2)
                                .fixedSize(horizontal: true, vertical: true)
                                .foregroundColor(st.kind == .own ? .white : Color(white: 0.78))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2.5)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(Color(red: 0.055, green: 0.063, blue: 0.078)
                                            .opacity(st.kind == .own ? 0.90 : 0.72))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .stroke(
                                            isSel ? StudioTheme.amber : Color.white.opacity(st.kind == .own ? 0.35 : 0.16),
                                            lineWidth: isSel ? 1.2 : 0.75
                                        )
                                )
                                .allowsHitTesting(false)
                        }
                    }
                    .frame(width: w, height: h)
                    .position(x: cx, y: cy)
                    .contentShape(hotspotShape(item.shape))
                    .help(st.tooltip)
                    .onHover { inside in
                        hoveredId = inside ? item.id : (hoveredId == item.id ? nil : hoveredId)
                    }
                    .onTapGesture {
                        selectedControlId = item.id
                    }
                    .onDrop(of: [.plainText], isTargeted: Binding(
                        get: { dropTargetId == item.id },
                        set: { targeted in dropTargetId = targeted ? item.id : (dropTargetId == item.id ? nil : dropTargetId) }
                    )) { providers in
                        guard let prov = providers.first else { return false }
                        _ = prov.loadObject(ofClass: String.self) { str, _ in
                            guard let presetId = str else { return }
                            DispatchQueue.main.async {
                                onDropPreset(item.id, presetId)
                            }
                        }
                        return true
                    }
                }
            }
        }
    }

    private func hotspotShape(_ kind: HotspotItem.ShapeKind) -> AnyShape {
        switch kind {
        case .jog, .circle:
            return AnyShape(Ellipse())
        case .rect:
            return AnyShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func fillColor(isSel: Bool, isPressed: Bool, isHover: Bool) -> Color {
        if isPressed { return StudioTheme.amber.opacity(0.45) }
        if isSel { return StudioTheme.amber.opacity(0.18) }
        if isHover { return Color.white.opacity(0.14) }
        return .clear
    }

    private func strokeColor(kind: ControlDisplayState.Kind, isSel: Bool, isPressed: Bool, isHover: Bool) -> Color {
        if isSel { return StudioTheme.amber }
        if isPressed { return Color(red: 1.0, green: 0.78, blue: 0.35) }
        if isHover { return Color.white.opacity(0.85) }
        return Color.white.opacity(kind == .none ? 0.12 : 0.28)
    }
}
