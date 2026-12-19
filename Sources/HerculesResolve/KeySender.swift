import ApplicationServices
import CoreGraphics
import Foundation

/// Native macOS keyboard event sender using CGEvent (no Python / pynput).
/// Dispatches key taps on a dedicated `.userInteractive` serial queue so `tap_delay_ms`
/// never stalls HID packet processing, jog wheels, or SwiftUI rendering.
final class KeySender {
    private let source = CGEventSource(stateID: .hidSystemState)
    private let queue = DispatchQueue(label: "io.github.m0nst3rkill.hercules-resolve.keys", qos: .userInteractive)

    // macOS virtual key codes (US ANSI layout)
    private static let keyCodes: [String: CGKeyCode] = [
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20,
        "4": 21, "6": 22, "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29, "]": 30,
        "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "enter": 36, "return": 36, "l": 37, "j": 38,
        "'": 39, "k": 40, ";": 41, "\\": 42, ",": 43, "/": 44, "n": 45, "m": 46, ".": 47,
        "tab": 48, "space": 49, "`": 50, "backspace": 51, "esc": 53, "escape": 53,
        "f17": 64, "f18": 79, "f19": 80, "f20": 90,
        "f5": 96, "f6": 97, "f7": 98, "f3": 99, "f8": 100, "f9": 101, "f11": 103, "f13": 105,
        "f16": 106, "f14": 107, "f10": 109, "f12": 111, "f15": 113,
        "home": 115, "pageup": 116, "page_up": 116, "delete": 117, "f4": 118,
        "end": 119, "f2": 120, "pagedown": 121, "page_down": 121, "f1": 122,
        "left": 123, "right": 124, "down": 125, "up": 126,
    ]

    private static let modifierKeyCodes: [String: (CGKeyCode, CGEventFlags)] = [
        "cmd": (55, .maskCommand),
        "command": (55, .maskCommand),
        "shift": (56, .maskShift),
        "alt": (58, .maskAlternate),
        "option": (58, .maskAlternate),
        "ctrl": (59, .maskControl),
        "control": (59, .maskControl),
    ]

    static func accessibilityTrusted(prompt: Bool = false) -> Bool {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            Process.launchedProcess(launchPath: "/usr/bin/open", arguments: [url.absoluteString])
        }
    }

    private func flags(for mods: [String]) -> CGEventFlags {
        var f: CGEventFlags = []
        for m in mods {
            if let (_, flag) = Self.modifierKeyCodes[m.lowercased()] {
                f.insert(flag)
            }
        }
        return f
    }

    private func keyCode(for name: String) -> CGKeyCode? {
        Self.keyCodes[name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()]
    }

    func tap(modifiers: [String], key: String, delayMs: Int = 0) {
        guard let code = keyCode(for: key) else { return }
        let modFlags = flags(for: modifiers)
        let delayUs = useconds_t(max(0, delayMs) * 1000)

        queue.async { [source] in
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else {
                return
            }
            down.flags = modFlags
            up.flags = modFlags

            down.post(tap: .cghidEventTap)
            if delayUs > 0 { usleep(delayUs) }
            up.post(tap: .cghidEventTap)
            if delayUs > 0 { usleep(delayUs) }
        }
    }

    func keyDown(modifiers: [String], key: String) {
        guard let code = keyCode(for: key) else { return }
        let modFlags = flags(for: modifiers)
        queue.async { [source] in
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true) else { return }
            ev.flags = modFlags
            ev.post(tap: .cghidEventTap)
        }
    }

    func keyUp(modifiers: [String], key: String) {
        guard let code = keyCode(for: key) else { return }
        let modFlags = flags(for: modifiers)
        queue.async { [source] in
            guard let ev = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false) else { return }
            ev.flags = modFlags
            ev.post(tap: .cghidEventTap)
        }
    }
}
