import Combine
import Foundation
import HerculesResolveCore

struct LearnedControl: Equatable, Sendable {
    let kind: ControlType
    let byte: Int
    let mask: Int
}

/// Real-time hardware engine that executes completely off `@MainActor` on a dedicated
/// `.userInteractive` serial queue so HID -> MIDI / CGEvent latency is unaffected by SwiftUI rendering.
private final class RealtimeEngine {
    struct Callbacks {
        var onConnection: (Bool, String) -> Void
        var onLayer: (String) -> Void
        var onModifiers: ([String]) -> Void
        var onPressed: (Set<String>) -> Void
        var onFaderPercent: (String, Int) -> Void
        var onLeds: ([UInt8]) -> Void
        var onRawPacket: ([UInt8]) -> Void
        var onTracks: (Int, Int, Int, Bool) -> Void
        var onPlaying: (Bool) -> Void
        var onLearned: (LearnedControl?) -> Void
        var onLog: (String) -> Void
    }

    let queue = DispatchQueue(label: "io.github.m0nst3rkill.hercules-resolve.rt", qos: .userInteractive)
    private let hid = HIDDeviceManager()
    private let midi = MIDIBridge()
    private let keys = KeySender()
    private let resolve = ResolveBridge()
    private let cb: Callbacks

    private var config: AppConfig
    private var activeLayer: String
    private var outputEnabled = true
    private var learnMode = false
    private var ledTestOverride: [UInt8]? = nil

    private var bankOffset = 0
    private var detectedTracks: Int?
    private var isPlaying = false
    private var heldModifiers: [String] = []
    private var soloState: [Int: Bool] = [:]
    private var buttonState: [String: Bool] = [:]
    private var pressedSet: Set<String> = []
    private var stuckButtons: Set<String>?
    private var activeActions: [String: ActionConfig] = [:]
    private var encoderPrev: [String: Int] = [:]
    private var encoderAcc: [String: Int] = [:]
    private var analogPrev: [String: Int] = [:]
    private var analogAcc: [String: Int] = [:]
    private var touchedFaders: [Int: (channel: Int, lastTime: TimeInterval)] = [:]
    private var shuttleState: [String: (level: Int, acc: Int, last: TimeInterval, action: ActionConfig)] = [:]
    private var prevLedBytes: [UInt8]?

    private var learnBase: [UInt8]?
    private var learnAmbiguous: [Int: (vals: Set<UInt8>, last: TimeInterval, firstOld: UInt8, firstNew: UInt8)] = [:]
    private var learnAnalog: [Int: (count: Int, wrap: Bool, last: TimeInterval)] = [:]
    private var learnCooldown: [Int: TimeInterval] = [:]

    private var timer: DispatchSourceTimer?
    private var lastRawEmit: TimeInterval = 0
    private var lastFaderEmit: [Int: TimeInterval] = [:]

    private static let mcuButtonBase: [String: Int] = ["rec": 0, "solo": 8, "mute": 16, "select": 24]

    init(config: AppConfig, initialLayer: String, callbacks: Callbacks) {
        self.config = config
        self.activeLayer = initialLayer
        self.cb = callbacks
        wireSubsystems()
    }

    private func wireSubsystems() {
        hid.onConnectionChanged = { [weak self] ok, msg in
            self?.queue.async {
                guard let self else { return }
                if ok {
                    self.encoderPrev.removeAll()
                    self.analogPrev.removeAll()
                    self.buttonState.removeAll()
                    self.pressedSet.removeAll()
                    self.stuckButtons = nil
                    self.prevLedBytes = nil
                    self.cb.onPressed([])
                    self.updateLeds()
                }
                self.cb.onConnection(ok, msg)
            }
        }
        hid.onPacket = { [weak self] bytes in
            self?.queue.async { self?.processPacket(bytes) }
        }
        hid.onLog = { [weak self] msg in self?.cb.onLog(msg) }
        midi.onLog = { [weak self] msg in self?.cb.onLog(msg) }
        midi.onFeedback = { [weak self] msg in
            self?.queue.async { self?.handleMidiFeedback(msg) }
        }
        resolve.onLog = { [weak self] msg in self?.cb.onLog(msg) }
        resolve.onTracksDetected = { [weak self] count in
            self?.queue.async {
                guard let self else { return }
                if self.detectedTracks != count {
                    self.detectedTracks = count
                    self.cb.onLog("Resolve timeline has \(count) audio tracks")
                    self.emitTrackState()
                }
            }
        }
        resolve.onPageChanged = { [weak self] page in
            self?.queue.async {
                guard let self else { return }
                let prof = self.config.currentProfile
                if prof.autoLayerByPage == true,
                   let target = prof.pageLayers?[page],
                   prof.layers[target] != nil,
                   target != self.activeLayer {
                    self.setLayerLocked(target)
                    self.cb.onLog("Resolve page: \(page) → layer \(target)")
                }
            }
        }
    }

    func start() {
        queue.async {
            self.midi.start(config: self.config.midi)
            self.hid.start(config: self.config.device)
            self.updateResolveProbe()
            self.emitTrackState()
            self.cb.onLog("Engine started · Profile '\(self.config.currentProfileName)' · Layer '\(self.activeLayer)'")

            let t = DispatchSource.makeTimerSource(queue: self.queue)
            t.schedule(deadline: .now() + .milliseconds(50), repeating: .milliseconds(50), leeway: .milliseconds(10))
            t.setEventHandler { [weak self] in self?.periodicTick() }
            t.resume()
            self.timer = t
        }
    }

    func stop() {
        queue.sync {
            timer?.cancel()
            timer = nil
            releaseAllHeldKeys()
            for (_, info) in touchedFaders {
                midi.sendNoteOff(note: config.midi.faderTouchNoteBase + info.channel)
            }
            touchedFaders.removeAll()
            hid.stop()
            midi.stop()
            resolve.stop()
        }
    }

    func updateConfig(_ newConfig: AppConfig, layer: String) {
        queue.async {
            self.config = newConfig
            self.activeLayer = layer
            self.updateResolveProbe()
            self.emitTrackState()
            self.prevLedBytes = nil
            self.updateLeds()
        }
    }

    func setLayer(_ name: String) {
        queue.async { self.setLayerLocked(name) }
    }

    private func setLayerLocked(_ name: String) {
        guard config.currentProfile.layers[name] != nil, name != activeLayer else { return }
        activeLayer = name
        cb.onLayer(name)
        cb.onLog("Layer: \(name)")
        updateLeds()
    }

    func setPlaying(_ playing: Bool) {
        queue.async {
            self.isPlaying = playing
            self.cb.onPlaying(playing)
            self.cb.onLog("Play state set to \(playing ? "playing" : "stopped")")
            self.updateLeds()
        }
    }

    func setOutputEnabled(_ enabled: Bool) {
        queue.async {
            self.outputEnabled = enabled
            self.cb.onLog("Output to Resolve: \(enabled ? "ON" : "PAUSED")")
            if !enabled { self.releaseAllHeldKeys() }
        }
    }

    func setLearnMode(_ on: Bool) {
        queue.async {
            self.learnMode = on
            self.learnBase = nil
            self.learnAmbiguous.removeAll()
            self.learnAnalog.removeAll()
            self.learnCooldown.removeAll()
            if on { self.cb.onLearned(nil) }
            self.cb.onLog("Learn mode \(on ? "ON (actions suspended)" : "OFF")")
        }
    }

    func setLedTestOverride(_ bytes: [UInt8]?) {
        queue.async {
            self.ledTestOverride = bytes
            self.updateLeds()
        }
    }

    private func updateResolveProbe() {
        let want = config.midi.autoDetectTracks || (config.currentProfile.autoLayerByPage == true)
        resolve.updateProbe(enabled: want)
    }

    // MARK: - Track Banking

    private var effectiveTotalChannels: Int {
        if config.midi.autoDetectTracks, let det = detectedTracks, det > 0 {
            return det
        }
        return max(2, config.midi.totalChannels)
    }

    private var maxBankOffset: Int {
        let bs = max(1, config.midi.bankSize)
        return max(0, ((effectiveTotalChannels - 1) / bs) * bs)
    }

    private func emitTrackState() {
        if bankOffset > maxBankOffset { bankOffset = maxBankOffset }
        let total = effectiveTotalChannels
        let first = bankOffset + 1
        let last = min(bankOffset + config.midi.bankSize, total)
        cb.onTracks(first, last, total, config.midi.autoDetectTracks && (detectedTracks != nil))
    }

    private func cycleBank(direction: Int) {
        let step = direction * max(1, config.midi.bankSize)
        let next = min(max(bankOffset + step, 0), maxBankOffset)
        if next == bankOffset {
            cb.onLog("Already at the \(direction > 0 ? "last" : "first") track bank")
            return
        }
        bankOffset = next
        emitTrackState()
        let first = bankOffset + 1
        let last = min(bankOffset + config.midi.bankSize, effectiveTotalChannels)
        let desc = last > first ? "A\(first) & A\(last)" : "A\(first)"
        cb.onLog("Active Tracks: \(desc) of \(effectiveTotalChannels)")
    }

    // MARK: - Packet Processing

    private func processPacket(_ raw: [UInt8]) {
        let now = ProcessInfo.processInfo.systemUptime
        var pkt = raw
        if pkt.count < 24 {
            pkt.append(contentsOf: repeatElement(0, count: 24 - pkt.count))
        }

        if now - lastRawEmit > 0.033 {
            lastRawEmit = now
            cb.onRawPacket(raw)
        }

        if learnMode {
            feedLearn(pkt: pkt, now: now)
        }

        if stuckButtons == nil {
            var stuck = Set<String>()
            for (cid, c) in config.controls where c.type == .button {
                if c.byte < pkt.count && (Int(pkt[c.byte]) & c.maskInt) != 0 {
                    stuck.insert(cid)
                }
            }
            stuckButtons = stuck
            if !stuck.isEmpty {
                cb.onLog("Ignoring controls held at connect: \(stuck.sorted().joined(separator: ", "))")
            }
        }

        var pressedChanged = false
        for (cid, c) in config.controls where c.type == .button {
            guard c.byte < pkt.count else { continue }
            let pressed = (Int(pkt[c.byte]) & c.maskInt) != 0
            if stuckButtons?.contains(cid) == true {
                if !pressed { stuckButtons?.remove(cid) }
                continue
            }
            if pressed != (buttonState[cid] ?? false) {
                buttonState[cid] = pressed
                if pressed { pressedSet.insert(cid) } else { pressedSet.remove(cid) }
                pressedChanged = true
                if !learnMode {
                    handleButton(cid: cid, pressed: pressed)
                }
            }
        }
        if pressedChanged {
            cb.onPressed(pressedSet)
        }

        for (cid, c) in config.controls where c.type == .encoder {
            guard c.byte < pkt.count else { continue }
            let val = Int(pkt[c.byte])
            let prev = encoderPrev[cid]
            encoderPrev[cid] = val
            if let prev, val != prev, !learnMode {
                let delta = wrapDelta(current: val, previous: prev, modulus: c.wrapModulus)
                if delta != 0 {
                    handleEncoder(cid: cid, delta: delta, now: now)
                }
            }
        }

        for (cid, c) in config.controls where c.type == .fader {
            guard c.byte < pkt.count else { continue }
            let val = Int(pkt[c.byte]) & c.maskInt
            let prev = analogPrev[cid]
            analogPrev[cid] = val
            if let prev, val != prev, !learnMode {
                handleAnalog(cid: cid, value: val, prev: prev, now: now)
            }
        }

        updateLeds()
    }

    // MARK: - Action Dispatch

    private func resolveAction(_ cid: String) -> ActionConfig? {
        resolveBinding(profile: config.currentProfile, layer: activeLayer, mods: heldModifiers, controlId: cid).action
    }

    private func handleButton(cid: String, pressed: Bool) {
        if pressed {
            guard let a = resolveAction(cid), a.type != "none" else { return }
            activeActions[cid] = a
            performPress(a)
        } else if let a = activeActions.removeValue(forKey: cid) {
            performRelease(a)
        }
    }

    private func performPress(_ a: ActionConfig) {
        switch a.type {
        case "key":
            let ps = a.string("play_state")
            if ps == "toggle" { isPlaying.toggle(); cb.onPlaying(isPlaying) }
            else if ps == "stop" { isPlaying = false; cb.onPlaying(false) }
            let k = a.string("key")
            if outputEnabled && !k.isEmpty {
                let mods = a.stringArray("modifiers")
                if a.string("mode") == "hold" {
                    keys.keyDown(modifiers: mods, key: k)
                } else {
                    keys.tap(modifiers: mods, key: k, delayMs: config.device.tapDelayMs)
                }
            }
            let logText = a.string("log")
            if !logText.isEmpty { cb.onLog("Action: \(logText)") }

        case "mcu_button":
            let kind = a.string("kind", default: "mute")
            let slot = a.int("slot")
            let ch = bankOffset + slot
            let note = (Self.mcuButtonBase[kind] ?? 16) + ch
            if kind == "solo" { soloState[ch] = !(soloState[ch] ?? false) }
            if outputEnabled { midi.sendNoteOn(note: note) }
            let logText = a.string("log")
            if !logText.isEmpty { cb.onLog("Action: \(logText)") }

        case "mcu_note":
            if outputEnabled { midi.sendNoteOn(note: a.int("note")) }

        case "bank":
            cycleBank(direction: a.int("direction", default: 1))

        case "layer":
            let names = config.currentProfile.orderedLayerNames
            let mode = a.string("mode", default: "next")
            if mode == "set" {
                setLayerLocked(a.string("name"))
            } else if let idx = names.firstIndex(of: activeLayer), !names.isEmpty {
                let nextIdx = (idx + (mode == "next" ? 1 : -1) + names.count) % names.count
                setLayerLocked(names[nextIdx])
            }

        case "modifier":
            let name = a.string("name")
            if !name.isEmpty && !heldModifiers.contains(name) {
                heldModifiers.append(name)
                cb.onModifiers(heldModifiers)
            }

        default:
            break
        }
    }

    private func performRelease(_ a: ActionConfig) {
        switch a.type {
        case "key":
            if a.string("mode") == "hold" {
                keys.keyUp(modifiers: a.stringArray("modifiers"), key: a.string("key"))
            }
        case "mcu_button":
            let kind = a.string("kind", default: "mute")
            let note = (Self.mcuButtonBase[kind] ?? 16) + bankOffset + a.int("slot")
            if outputEnabled { midi.sendNoteOff(note: note) }
        case "mcu_note":
            if outputEnabled { midi.sendNoteOff(note: a.int("note")) }
        case "modifier":
            let name = a.string("name")
            heldModifiers.removeAll { $0 == name }
            cb.onModifiers(heldModifiers)
        default:
            break
        }
    }

    private func releaseAllHeldKeys() {
        for a in activeActions.values where a.type == "key" && a.string("mode") == "hold" {
            keys.keyUp(modifiers: a.stringArray("modifiers"), key: a.string("key"))
        }
        activeActions.removeAll()
    }

    // MARK: - Encoders

    private func handleEncoder(cid: String, delta: Int, now: TimeInterval) {
        guard let a = resolveAction(cid) else { return }
        switch a.type {
        case "jog_scroll":
            handleJogScroll(cid: cid, a: a, delta: delta)
        case "jog_shuttle":
            handleShuttle(cid: cid, a: a, delta: delta, now: now)
        case "clip_zoom":
            guard outputEnabled else { return }
            let d = a.bool("invert") ? -delta : delta
            let pct = a.double("factor_pct", default: 2)
            let factor = pow(1.0 + pct / 100.0, Double(d))
            let smooth = a.double("smooth", default: 35) / 100.0
            resolve.sendClipCommand(["op": "zoom", "factor": factor, "smooth": smooth])
        case "mcu_vpot":
            guard outputEnabled else { return }
            let ch = bankOffset + a.int("slot")
            if ch < effectiveTotalChannels {
                let mag = min(abs(delta), 63)
                midi.sendCC(channel: 0, control: 16 + ch, value: delta > 0 ? mag : 64 + mag)
            }
        case "midi_cc":
            guard outputEnabled else { return }
            let mag = min(abs(delta), 63)
            midi.sendCC(
                channel: max(0, a.int("channel", default: 1) - 1),
                control: a.int("cc"),
                value: 64 + (delta > 0 ? mag : -mag)
            )
        case "key":
            let k = a.string("key")
            guard outputEnabled && !k.isEmpty else { return }
            for _ in 0..<min(abs(delta), 8) {
                keys.tap(modifiers: a.stringArray("modifiers"), key: k)
            }
        default:
            break
        }
    }

    private func handleJogScroll(cid: String, a: ActionConfig, delta: Int) {
        let d = a.bool("invert") ? -delta : delta
        let acc = (encoderAcc[cid] ?? 0) + d
        let tps = max(1, a.int("ticks_per_step", default: 1))
        let steps = acc / tps
        encoderAcc[cid] = acc - steps * tps
        guard steps != 0, outputEnabled else { return }

        let mm = a.string("multiplier_modifier")
        let mult = (!mm.isEmpty && heldModifiers.contains(mm)) ? max(1, a.int("shift_multiplier", default: 1)) : 1
        let mag = abs(steps) * mult
        let key = steps > 0 ? a.string("forward") : a.string("backward")
        guard !key.isEmpty else { return }

        var mods = a.stringArray("modifiers")
        let fastThr = a.int("fast_threshold")
        let count: Int
        if fastThr > 0 && mag > fastThr {
            for m in a.stringArray("fast_modifiers") where !mods.contains(m) { mods.append(m) }
            count = 1
        } else {
            count = min(mag, max(1, a.int("max_repeat", default: 8)))
        }
        for _ in 0..<count {
            keys.tap(modifiers: mods, key: key)
        }
        if count > 0 && isPlaying && a.bool("pauses_play", default: true) {
            isPlaying = false
            cb.onPlaying(false)
        }
    }

    private func handleShuttle(cid: String, a: ActionConfig, delta: Int, now: TimeInterval) {
        var st = shuttleState[cid] ?? (level: 0, acc: 0, last: now, action: a)
        st.action = a
        st.last = now
        st.acc += delta
        let tpl = max(1, a.int("ticks_per_level", default: 2))
        let steps = st.acc / tpl
        st.acc -= steps * tpl
        if steps == 0 {
            shuttleState[cid] = st
            return
        }
        let maxLevel = max(1, a.int("max_level", default: 3))
        var old = st.level
        let next = max(-maxLevel, min(maxLevel, old + steps))
        st.level = next
        shuttleState[cid] = st
        guard next != old else { return }
        isPlaying = next != 0
        cb.onPlaying(isPlaying)
        guard outputEnabled else { return }

        let fwd = a.string("forward", default: "l")
        let back = a.string("backward", default: "j")
        let stop = a.string("stop", default: "k")

        if next == 0 || (old != 0 && (old > 0) != (next > 0)) {
            keys.tap(modifiers: [], key: stop)
            old = 0
        }
        if next > 0 {
            let k = next > old ? fwd : back
            for _ in 0..<abs(next - old) { keys.tap(modifiers: [], key: k) }
        } else if next < 0 {
            let k = next < old ? back : fwd
            for _ in 0..<abs(next - old) { keys.tap(modifiers: [], key: k) }
        }
    }

    // MARK: - Analog Faders & Knobs

    private func handleAnalog(cid: String, value: Int, prev: Int, now: TimeInterval) {
        guard let a = resolveAction(cid) else { return }
        switch a.type {
        case "mcu_fader":
            let slot = a.int("slot")
            let ch = bankOffset + slot
            guard ch < effectiveTotalChannels, outputEnabled else { return }
            if touchedFaders[slot] == nil {
                midi.sendNoteOn(note: config.midi.faderTouchNoteBase + ch)
            }
            touchedFaders[slot] = (channel: ch, lastTime: now)
            let v14 = Int((Double(value) / 255.0) * 16383.0)
            midi.sendPitchWheel(channel: ch, value14: v14)
            if now - (lastFaderEmit[slot] ?? 0) > 0.08 {
                lastFaderEmit[slot] = now
                cb.onFaderPercent(cid, Int((Double(value) / 255.0) * 100.0))
            }

        case "fader_steps":
            guard outputEnabled else { return }
            if a.bool("fit_at_min") && value <= 2 && prev > 2 {
                analogAcc[cid] = 0
                keys.tap(modifiers: ["shift"], key: "z")
                return
            }
            let d = a.bool("invert") ? -(value - prev) : (value - prev)
            let acc = (analogAcc[cid] ?? 0) + d
            let ups = max(1, a.int("units_per_step", default: 12))
            let steps = acc / ups
            analogAcc[cid] = acc - steps * ups
            guard steps != 0 else { return }
            let key = steps > 0 ? a.string("up_key", default: "=") : a.string("down_key", default: "-")
            let mods = steps > 0 ? a.stringArray("up_modifiers") : a.stringArray("down_modifiers")
            for _ in 0..<min(abs(steps), 8) {
                keys.tap(modifiers: mods, key: key)
            }

        case "clip_prop":
            guard outputEnabled else { return }
            let lo = a.double("min", default: -1000)
            let hi = a.double("max", default: 1000)
            let prop = a.string("prop", default: "Pan")
            var val = lo + (hi - lo) * (Double(value) / 255.0)
            if ["Pan", "Tilt", "RotationAngle"].contains(prop) && abs(Double(value) - 127.5) <= 6 {
                val = 0.0
            }
            resolve.sendClipCommand([
                "op": "set", "cid": cid, "prop": prop, "value": (val * 1000).rounded() / 1000,
                "range": max(1.0, abs(hi - lo)), "pickup": a.bool("pickup", default: true),
                "smooth": a.double("smooth", default: 35) / 100.0,
            ])

        case "midi_cc":
            guard outputEnabled else { return }
            midi.sendCC(
                channel: max(0, a.int("channel", default: 1) - 1),
                control: a.int("cc"),
                value: value >> 1
            )

        default:
            break
        }
    }

    // MARK: - MIDI Feedback & Periodic Maintenance

    private func handleMidiFeedback(_ msg: MIDIBridge.FeedbackMessage) {
        let type = msg.status & 0xF0
        guard type == 0x90 || type == 0x80 else { return }
        let note = Int(msg.data1)
        let on = (type == 0x90) && (msg.data2 > 0)

        if note == 93 || note == 94 {
            var nextPlaying = isPlaying
            if note == 94 { nextPlaying = on }
            else if on { nextPlaying = false }
            if nextPlaying != isPlaying {
                isPlaying = nextPlaying
                cb.onPlaying(nextPlaying)
                cb.onLog("Resolve feedback: \(nextPlaying ? "playing" : "stopped")")
                updateLeds()
            }
        } else if msg.source == .virtual && (8...15).contains(note) {
            let strip = note - 8
            if (soloState[strip] ?? false) != on {
                soloState[strip] = on
                cb.onLog("Resolve feedback: strip \(strip + 1) solo \(on ? "on" : "off")")
                updateLeds()
            }
        }
    }

    private func periodicTick() {
        let now = ProcessInfo.processInfo.systemUptime

        let releaseS = Double(config.midi.faderReleaseMs) / 1000.0
        for (slot, info) in touchedFaders where now - info.lastTime > releaseS {
            midi.sendNoteOff(note: config.midi.faderTouchNoteBase + info.channel)
            touchedFaders.removeValue(forKey: slot)
        }

        for (cid, var st) in shuttleState where st.level != 0 {
            let idleS = Double(st.action.int("idle_ms", default: 350)) / 1000.0
            if now - st.last > idleS {
                st.level = 0
                st.acc = 0
                shuttleState[cid] = st
                isPlaying = false
                cb.onPlaying(false)
                if outputEnabled {
                    keys.tap(modifiers: [], key: st.action.string("stop", default: "k"))
                }
            }
        }

        if learnMode {
            flushLearn(now: now)
        }

        updateLeds()
    }

    // MARK: - LEDs

    private func updateLeds() {
        let target: [UInt8]
        if let test = ledTestOverride, test.count == 3 {
            target = test
        } else {
            var b: [UInt8] = [0, 0, 0]
            let now = ProcessInfo.processInfo.systemUptime
            let ctx = LedEvalContext(
                buttonState: buttonState,
                isPlaying: isPlaying,
                layer: activeLayer,
                heldModifiers: heldModifiers,
                soloState: soloState,
                bankOffset: bankOffset
            )
            for rule in config.currentProfile.ledRules {
                guard let def = config.leds[rule.led], (0..<3).contains(def.byte) else { continue }
                if evaluateCondition(rule.when, ctx: ctx) {
                    if rule.blink == true {
                        let ms = Double(max(50, rule.blinkMs ?? 400)) / 1000.0
                        if Int(now / ms) % 2 == 1 { continue }
                    }
                    b[def.byte] |= UInt8(def.maskInt & 0xFF)
                }
            }
            target = b
        }

        if target != prevLedBytes {
            prevLedBytes = target
            hid.sendLeds(target)
            cb.onLeds(target)
        }
    }

    // MARK: - Learn Mode

    private func feedLearn(pkt: [UInt8], now: TimeInterval) {
        guard let base = learnBase else {
            learnBase = pkt
            return
        }
        learnBase = pkt

        let lc = config.learn
        let btnLo = lc.buttonRange.first ?? 1
        let btnHi = lc.buttonRange.last ?? 5
        let anLo = lc.analogRange.first ?? 5
        let anHi = lc.analogRange.last ?? 20
        let ambSet = Set(lc.ambiguousBytes)
        let knownEncBytes = Set(config.controls.values.filter { $0.type == .encoder }.map(\.byte))

        for i in 1..<min(pkt.count, 24) {
            let old = base[i]
            let new = pkt[i]
            if old == new || now < (learnCooldown[i] ?? 0) { continue }

            if ambSet.contains(i) {
                var st = learnAmbiguous[i] ?? (vals: [old], last: now, firstOld: old, firstNew: new)
                st.vals.insert(new)
                st.last = now
                learnAmbiguous[i] = st
            } else if i >= btnLo && i <= btnHi {
                let rise = Int(new & ~old)
                for bit in 0..<8 where (rise & (1 << bit)) != 0 {
                    cb.onLearned(LearnedControl(kind: .button, byte: i, mask: 1 << bit))
                    return
                }
            } else if i >= anLo && i <= anHi {
                var st = learnAnalog[i] ?? (count: 0, wrap: false, last: now)
                st.count += 1
                st.last = now
                if abs(Int(new) - Int(old)) > 100 { st.wrap = true }
                if st.count >= lc.minChanges {
                    let kind: ControlType = (st.wrap || knownEncBytes.contains(i)) ? .encoder : .fader
                    cb.onLearned(LearnedControl(kind: kind, byte: i, mask: 0xFF))
                    learnAnalog.removeValue(forKey: i)
                    learnCooldown[i] = now + 1.0
                    return
                } else {
                    learnAnalog[i] = st
                }
            }
        }
    }

    private func flushLearn(now: TimeInterval) {
        for (i, st) in learnAmbiguous where now - st.last >= 0.3 {
            let rise = Int(st.firstNew & ~st.firstOld)
            if st.vals.count <= 2 && rise != 0 && rise.nonzeroBitCount == 1 {
                cb.onLearned(LearnedControl(kind: .button, byte: i, mask: rise))
            } else if st.vals.count > 2 {
                cb.onLearned(LearnedControl(kind: .fader, byte: i, mask: 0xFF))
                learnCooldown[i] = now + 1.0
            }
            learnAmbiguous.removeValue(forKey: i)
        }
        for (i, st) in learnAnalog where now - st.last > 1.0 {
            learnAnalog.removeValue(forKey: i)
        }
    }
}

/// `@MainActor` reactive facade for SwiftUI. All hardware I/O & action execution runs off-main in `RealtimeEngine`.
@MainActor
final class ControllerEngine: ObservableObject {
    @Published var config: AppConfig
    @Published var isConnected = false
    @Published var statusMessage = "Starting…"
    @Published var activeLayer = ""
    @Published var heldModifiers: [String] = []
    @Published var pressedControls: Set<String> = []
    @Published var faderPercents: [String: Int] = [:]
    @Published var ledBytes: [UInt8] = [0, 0, 0]
    @Published var rawPacket: [UInt8] = []
    @Published var trackFirst = 1
    @Published var trackLast = 2
    @Published var totalTracks = 8
    @Published var tracksDetected = false
    @Published var outputEnabled = true
    @Published var accessibilityGranted = true
    @Published var isPlaying = false
    @Published var logs: [String] = []
    @Published var learnMode = false
    @Published var lastLearned: LearnedControl?
    @Published var ledTestOverride: [UInt8]? = nil
    @Published var recoveredFromURL: URL?

    let store: ProfileStore
    private var rt: RealtimeEngine!

    private static let logTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    init() {
        let defaultsURL = AppResources.url(forResource: "profiles.default", withExtension: "json")!
        let loadedStore = try! ProfileStore(defaultsURL: defaultsURL)
        self.store = loadedStore
        self.config = loadedStore.config
        self.recoveredFromURL = loadedStore.recoveredFrom
        let initialLayer = loadedStore.config.currentProfile.defaultLayer
            ?? loadedStore.config.currentProfile.orderedLayerNames.first ?? ""
        self.activeLayer = initialLayer

        let callbacks = RealtimeEngine.Callbacks(
            onConnection: { [weak self] ok, msg in
                Task { @MainActor [weak self] in
                    self?.isConnected = ok
                    self?.statusMessage = msg
                }
            },
            onLayer: { [weak self] name in
                Task { @MainActor [weak self] in self?.activeLayer = name }
            },
            onModifiers: { [weak self] mods in
                Task { @MainActor [weak self] in self?.heldModifiers = mods }
            },
            onPressed: { [weak self] set in
                Task { @MainActor [weak self] in self?.pressedControls = set }
            },
            onFaderPercent: { [weak self] cid, pct in
                Task { @MainActor [weak self] in self?.faderPercents[cid] = pct }
            },
            onLeds: { [weak self] bytes in
                Task { @MainActor [weak self] in self?.ledBytes = bytes }
            },
            onRawPacket: { [weak self] pkt in
                Task { @MainActor [weak self] in self?.rawPacket = pkt }
            },
            onTracks: { [weak self] first, last, total, detected in
                Task { @MainActor [weak self] in
                    self?.trackFirst = first
                    self?.trackLast = last
                    self?.totalTracks = total
                    self?.tracksDetected = detected
                }
            },
            onPlaying: { [weak self] playing in
                Task { @MainActor [weak self] in self?.isPlaying = playing }
            },
            onLearned: { [weak self] learned in
                Task { @MainActor [weak self] in self?.lastLearned = learned }
            },
            onLog: { [weak self] msg in
                Task { @MainActor [weak self] in self?.appendLog(msg) }
            }
        )

        self.rt = RealtimeEngine(config: loadedStore.config, initialLayer: initialLayer, callbacks: callbacks)
        refreshPermissions()
        rt.start()
    }

    func stop() {
        rt.stop()
    }

    // MARK: - Permissions & Logging

    func refreshPermissions() {
        accessibilityGranted = KeySender.accessibilityTrusted(prompt: false)
    }

    func requestAccessibility() {
        _ = KeySender.accessibilityTrusted(prompt: true)
        KeySender.openAccessibilitySettings()
    }

    func appendLog(_ msg: String) {
        let line = "[\(Self.logTimeFormatter.string(from: Date()))] \(msg)"
        logs.append(line)
        if logs.count > 1000 {
            logs.removeFirst(logs.count - 1000)
        }
        writeToLogFile(line)
    }

    func clearLogs() {
        logs.removeAll()
    }

    static func logFileURL() -> URL {
        ProfileStore.defaultDataDir().appendingPathComponent("hercules-resolve.log")
    }

    private func writeToLogFile(_ line: String) {
        let url = Self.logFileURL()
        let data = (line + "\n").data(using: .utf8)!
        if FileManager.default.fileExists(atPath: url.path),
           let fh = try? FileHandle(forWritingTo: url) {
            fh.seekToEndOfFile()
            try? fh.write(contentsOf: data)
            try? fh.close()
        } else {
            try? data.write(to: url)
        }
    }

    // MARK: - Config & Control Actions

    func saveAndReload() {
        store.config = config
        do {
            try store.save()
        } catch {
            appendLog("Save failed: \(error.localizedDescription)")
        }
        let prof = config.currentProfile
        if prof.layers[activeLayer] == nil {
            activeLayer = prof.defaultLayer ?? prof.orderedLayerNames.first ?? ""
        }
        rt.updateConfig(config, layer: activeLayer)
    }

    func setActiveProfile(_ name: String) {
        guard config.profiles[name] != nil, name != config.activeProfile else { return }
        config.activeProfile = name
        let prof = config.currentProfile
        activeLayer = prof.defaultLayer ?? prof.orderedLayerNames.first ?? ""
        saveAndReload()
    }

    func setLayer(_ name: String) {
        guard config.currentProfile.layers[name] != nil else { return }
        activeLayer = name
        rt.setLayer(name)
    }

    func setPlaying(_ playing: Bool) {
        isPlaying = playing
        rt.setPlaying(playing)
    }

    func setOutputEnabled(_ enabled: Bool) {
        outputEnabled = enabled
        rt.setOutputEnabled(enabled)
    }

    func setLearnMode(_ on: Bool) {
        learnMode = on
        if on { lastLearned = nil }
        rt.setLearnMode(on)
    }

    func updateLeds() {
        rt.setLedTestOverride(ledTestOverride)
    }

    func restoreDefaults() throws {
        try store.restoreDefaults()
        config = store.config
        activeLayer = config.currentProfile.defaultLayer ?? config.currentProfile.orderedLayerNames.first ?? ""
        saveAndReload()
        appendLog("Restored default mappings")
    }

    func importConfig(from url: URL) throws {
        try store.importFrom(url)
        config = store.config
        activeLayer = config.currentProfile.defaultLayer ?? config.currentProfile.orderedLayerNames.first ?? ""
        saveAndReload()
        appendLog("Imported configuration from \(url.lastPathComponent)")
    }

    func exportConfig(to url: URL) throws {
        store.config = config
        try store.exportTo(url)
        appendLog("Exported configuration to \(url.lastPathComponent)")
    }
}
