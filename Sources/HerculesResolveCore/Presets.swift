import Foundation

public struct ActionPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let category: String
    public let title: String
    public let controlType: ControlType
    public let action: ActionConfig

    public init(id: String, category: String, title: String, controlType: ControlType, action: ActionConfig) {
        self.id = id
        self.category = category
        self.title = title
        self.controlType = controlType
        self.action = action
    }
}

public enum PresetLibrary {
    private static func key(
        _ cat: String,
        _ title: String,
        _ key: String,
        mods: [String] = [],
        playState: String? = nil
    ) -> (String, String, ControlType, ActionConfig) {
        var f: [String: JSONValue] = [
            "type": .string("key"),
            "key": .string(key),
            "title": .string(title),
        ]
        if !mods.isEmpty {
            f["modifiers"] = .array(mods.map { .string($0) })
        }
        if let playState {
            f["play_state"] = .string(playState)
        }
        return (cat, title, .button, ActionConfig(f))
    }

    public static let all: [ActionPreset] = {
        var raw: [(String, String, ControlType, ActionConfig)] = [
            // Playback
            key("Playback", "Play / Pause", "space", playState: "toggle"),
            key("Playback", "Stop → Start", "home", playState: "stop"),
            key("Playback", "Go to end", "end"),
            key("Playback", "Play reverse (J)", "j"),
            key("Playback", "Stop (K)", "k", playState: "stop"),
            key("Playback", "Play forward (L)", "l"),
            key("Playback", "Previous edit", "up"),
            key("Playback", "Next edit", "down"),
            // Edit
            key("Edit", "Undo", "z", mods: ["cmd"]),
            key("Edit", "Redo", "z", mods: ["cmd", "shift"]),
            key("Edit", "Split clip", "b", mods: ["cmd"]),
            key("Edit", "Ripple delete left", "[", mods: ["shift"]),
            key("Edit", "Ripple delete right", "]", mods: ["shift"]),
            key("Edit", "Delete", "backspace"),
            key("Edit", "Cut", "x", mods: ["cmd"]),
            key("Edit", "Copy", "c", mods: ["cmd"]),
            key("Edit", "Paste", "v", mods: ["cmd"]),
            key("Edit", "Save", "s", mods: ["cmd"]),
            // Marking
            key("Marking", "Mark in", "i"),
            key("Marking", "Mark out", "o"),
            key("Marking", "Clear in/out", "x", mods: ["alt"]),
            key("Marking", "Mark clip", "x"),
            key("Marking", "Add marker", "m"),
            // Tools & View
            key("Tools", "Selection tool", "a"),
            key("Tools", "Blade tool", "b"),
            key("Tools", "Trim tool", "t"),
            key("Tools", "Snapping", "n"),
            key("View", "Zoom in", "=", mods: ["cmd"]),
            key("View", "Zoom out", "-", mods: ["cmd"]),
            key("View", "Fit timeline", "z", mods: ["shift"]),
            // Speed Editor
            key("Speed Editor", "Insert", "f9"),
            key("Speed Editor", "Overwrite", "f10"),
            key("Speed Editor", "Replace", "f11"),
            key("Speed Editor", "Smart insert", "f9", mods: ["shift"]),
            key("Speed Editor", "Ripple overwrite", "f10", mods: ["shift"]),
            key("Speed Editor", "Fit to fill", "f11", mods: ["shift"]),
            key("Speed Editor", "Place on top", "f12"),
            key("Speed Editor", "Append at end", "f12", mods: ["shift"]),
            key("Speed Editor", "Source / Timeline", "q"),
            key("Speed Editor", "Match frame", "f"),
            key("Speed Editor", "Dynamic trim", "w"),
            key("Speed Editor", "Default transition", "t", mods: ["cmd"]),
            key("Speed Editor", "Add flag", "g"),
            key("Speed Editor", "Loop playback", "/", mods: ["cmd"]),
            key("Speed Editor", "Play around", "/"),
            // Pages
            key("Pages", "Media page", "2", mods: ["shift"]),
            key("Pages", "Cut page", "3", mods: ["shift"]),
            key("Pages", "Edit page", "4", mods: ["shift"]),
            key("Pages", "Fusion page", "5", mods: ["shift"]),
            key("Pages", "Color page", "6", mods: ["shift"]),
            key("Pages", "Fairlight page", "7", mods: ["shift"]),
            key("Pages", "Deliver page", "8", mods: ["shift"]),
            // Color
            key("Color", "Add serial node", "s", mods: ["alt"]),
            key("Color", "Add parallel node", "p", mods: ["alt"]),
            key("Color", "Grab still", "g", mods: ["cmd", "alt"]),
            // Controller
            ("Controller", "Next layer", .button, ActionConfig(["type": .string("layer"), "mode": .string("next")])),
            ("Controller", "Previous layer", .button, ActionConfig(["type": .string("layer"), "mode": .string("prev")])),
            ("Controller", "Next track bank", .button, ActionConfig(["type": .string("bank"), "direction": .int(1)])),
            ("Controller", "Previous track bank", .button, ActionConfig(["type": .string("bank"), "direction": .int(-1)])),
            ("Controller", "Hold modifier: TRIM", .button, ActionConfig(["type": .string("modifier"), "name": .string("TRIM")])),
            ("Controller", "Hold modifier: JUMP", .button, ActionConfig(["type": .string("modifier"), "name": .string("JUMP")])),
        ]

        // Fairlight console MCU notes
        let mcuNotes: [(Int, String)] = [
            (91, "Rewind"), (92, "Fast fwd"), (93, "Stop"), (94, "Play"), (95, "Record"), (86, "Cycle"),
            (74, "Auto: Read"), (75, "Auto: Write"), (76, "Auto: Trim"), (77, "Auto: Touch"),
            (78, "Auto: Latch"), (46, "Bank ◀ (Resolve)"), (47, "Bank ▶ (Resolve)"),
            (48, "Channel ◀"), (49, "Channel ▶"), (50, "Flip"),
        ]
        for (note, title) in mcuNotes {
            raw.append(("Fairlight", title, .button, ActionConfig([
                "type": .string("mcu_note"), "note": .int(note), "title": .string(title),
            ])))
        }

        // Fairlight strips
        for slot in 0..<2 {
            for kind in ["mute", "solo", "select", "rec"] {
                raw.append(("Fairlight", "\(kind.capitalized) strip \(slot + 1)", .button, ActionConfig([
                    "type": .string("mcu_button"), "kind": .string(kind), "slot": .int(slot),
                ])))
            }
        }

        // Encoders / Jog
        raw += [
            ("Jog", "Shuttle (J/K/L speed)", .encoder, ActionConfig([
                "type": .string("jog_shuttle"), "forward": .string("l"), "backward": .string("j"),
                "stop": .string("k"), "ticks_per_level": .int(2), "max_level": .int(3),
                "idle_ms": .int(350), "title": .string("Shuttle"),
            ])),
            ("Jog", "Frame scrub (fast = Shift)", .encoder, ActionConfig([
                "type": .string("jog_scroll"), "forward": .string("right"), "backward": .string("left"),
                "ticks_per_step": .int(1), "max_repeat": .int(8), "fast_threshold": .int(4),
                "fast_modifiers": .array([.string("shift")]), "title": .string("Frame"),
            ])),
            ("Jog", "One second per tick", .encoder, ActionConfig([
                "type": .string("jog_scroll"), "forward": .string("right"), "backward": .string("left"),
                "modifiers": .array([.string("shift")]), "ticks_per_step": .int(1),
                "max_repeat": .int(4), "title": .string("1 second"),
            ])),
            ("Jog", "Jump between edits", .encoder, ActionConfig([
                "type": .string("jog_scroll"), "forward": .string("down"), "backward": .string("up"),
                "ticks_per_step": .int(3), "max_repeat": .int(2), "title": .string("Edit points"),
            ])),
            ("Jog", "Nudge clip", .encoder, ActionConfig([
                "type": .string("jog_scroll"), "forward": .string("."), "backward": .string(","),
                "ticks_per_step": .int(1), "max_repeat": .int(8), "fast_threshold": .int(4),
                "fast_modifiers": .array([.string("shift")]), "title": .string("Nudge"),
            ])),
            ("Fairlight", "V-Pot strip 1", .encoder, ActionConfig(["type": .string("mcu_vpot"), "slot": .int(0)])),
            ("Fairlight", "V-Pot strip 2", .encoder, ActionConfig(["type": .string("mcu_vpot"), "slot": .int(1)])),
            ("Clip", "Clip zoom (endless knob)", .encoder, ActionConfig([
                "type": .string("clip_zoom"), "factor_pct": .int(2), "smooth": .int(35), "title": .string("Zoom"),
            ])),
            // Faders / Knobs
            ("Timeline", "Timeline zoom (fader)", .fader, ActionConfig([
                "type": .string("fader_steps"), "up_key": .string("="), "up_modifiers": .array([.string("cmd")]),
                "down_key": .string("-"), "down_modifiers": .array([.string("cmd")]),
                "units_per_step": .int(12), "fit_at_min": .bool(true), "title": .string("Zoom"),
            ])),
            ("Clip", "Clip pan (knob)", .fader, ActionConfig([
                "type": .string("clip_prop"), "prop": .string("Pan"), "min": .int(-1000), "max": .int(1000),
                "pickup": .bool(true), "smooth": .int(35), "title": .string("Pan"),
            ])),
            ("Clip", "Clip tilt (knob)", .fader, ActionConfig([
                "type": .string("clip_prop"), "prop": .string("Tilt"), "min": .int(-1000), "max": .int(1000),
                "pickup": .bool(true), "smooth": .int(35), "title": .string("Tilt"),
            ])),
            ("Clip", "Clip rotation (knob)", .fader, ActionConfig([
                "type": .string("clip_prop"), "prop": .string("RotationAngle"), "min": .int(-180), "max": .int(180),
                "pickup": .bool(true), "smooth": .int(35), "title": .string("Rotate"),
            ])),
            ("Clip", "Clip opacity (knob)", .fader, ActionConfig([
                "type": .string("clip_prop"), "prop": .string("Opacity"), "min": .int(0), "max": .int(100),
                "pickup": .bool(true), "smooth": .int(35), "title": .string("Opacity"),
            ])),
            ("Fairlight", "Fader strip 1", .fader, ActionConfig(["type": .string("mcu_fader"), "slot": .int(0)])),
            ("Fairlight", "Fader strip 2", .fader, ActionConfig(["type": .string("mcu_fader"), "slot": .int(1)])),
        ]

        return raw.enumerated().map { idx, item in
            ActionPreset(id: "p\(idx)", category: item.0, title: item.1, controlType: item.2, action: item.3)
        }
    }()

    public static let byId: [String: ActionPreset] = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) })
    public static let categories: [String] = {
        var seen = Set<String>()
        return all.compactMap { seen.insert($0.category).inserted ? $0.category : nil }
    }()
}
