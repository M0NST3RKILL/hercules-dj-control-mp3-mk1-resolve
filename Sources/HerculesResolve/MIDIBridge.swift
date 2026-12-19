import CoreMIDI
import Foundation
import HerculesResolveCore

/// Native CoreMIDI virtual ports + optional IAC Driver bridge for DaVinci Resolve Fairlight MCU.
final class MIDIBridge {
    enum FeedbackSource {
        case virtual
        case iac
    }

    struct FeedbackMessage {
        let source: FeedbackSource
        let status: UInt8
        let data1: UInt8
        let data2: UInt8
    }

    private var client = MIDIClientRef()
    private var virtualSource = MIDIEndpointRef()
    private var virtualDest = MIDIEndpointRef()
    private var outPort = MIDIPortRef()
    private var inPort = MIDIPortRef()
    private var iacDest: MIDIEndpointRef = 0
    private var iacSrc: MIDIEndpointRef = 0

    var onFeedback: ((FeedbackMessage) -> Void)?
    var onLog: ((String) -> Void)?

    func start(config: MidiConfig) {
        stop()

        let status = MIDIClientCreateWithBlock("HerculesResolve" as CFString, &client) { _ in }
        guard status == noErr else {
            onLog?("CoreMIDI client error (\(status))")
            return
        }

        // Virtual source (Resolve sees this as MIDI Input)
        let srcStatus = MIDISourceCreate(client, config.virtualPortName as CFString, &virtualSource)
        if srcStatus == noErr {
            onLog?("Virtual MIDI output '\(config.virtualPortName)' online")
        } else {
            onLog?("Virtual MIDI output error (\(srcStatus))")
        }

        // Virtual destination (Resolve sends MCU LED feedback here)
        let dstStatus = MIDIDestinationCreateWithBlock(
            client,
            config.feedbackPortName as CFString,
            &virtualDest
        ) { [weak self] packetList, _ in
            self?.handlePacketList(packetList, source: .virtual)
        }
        if dstStatus == noErr {
            onLog?("Listening for Resolve feedback on '\(config.feedbackPortName)'")
        }

        // Optional IAC Driver bus
        if config.useIac {
            MIDIOutputPortCreate(client, "HerculesOut" as CFString, &outPort)
            MIDIInputPortCreateWithBlock(client, "HerculesIn" as CFString, &inPort) { [weak self] packetList, _ in
                self?.handlePacketList(packetList, source: .iac)
            }

            let destCount = MIDIGetNumberOfDestinations()
            for i in 0..<destCount {
                let ep = MIDIGetDestination(i)
                if let name = endpointName(ep), name.localizedCaseInsensitiveContains("IAC") {
                    iacDest = ep
                    break
                }
            }

            let srcCount = MIDIGetNumberOfSources()
            for i in 0..<srcCount {
                let ep = MIDIGetSource(i)
                if let name = endpointName(ep), name.localizedCaseInsensitiveContains("IAC") {
                    iacSrc = ep
                    MIDIPortConnectSource(inPort, ep, nil)
                    onLog?("Connected IAC feedback on '\(name)'")
                    break
                }
            }
        }
    }

    func stop() {
        if iacSrc != 0 && inPort != 0 {
            MIDIPortDisconnectSource(inPort, iacSrc)
        }
        if virtualSource != 0 { MIDIEndpointDispose(virtualSource) }
        if virtualDest != 0 { MIDIEndpointDispose(virtualDest) }
        if outPort != 0 { MIDIPortDispose(outPort) }
        if inPort != 0 { MIDIPortDispose(inPort) }
        if client != 0 { MIDIClientDispose(client) }
        client = 0
        virtualSource = 0
        virtualDest = 0
        outPort = 0
        inPort = 0
        iacDest = 0
        iacSrc = 0
    }

    deinit {
        stop()
    }

    // MARK: - Sending

    func sendNoteOn(channel: Int = 0, note: Int, velocity: Int = 127) {
        let s = UInt8(0x90 | (channel & 0x0F))
        sendBytes([s, UInt8(note & 0x7F), UInt8(velocity & 0x7F)])
    }

    func sendNoteOff(channel: Int = 0, note: Int, velocity: Int = 0) {
        let s = UInt8(0x80 | (channel & 0x0F))
        sendBytes([s, UInt8(note & 0x7F), UInt8(velocity & 0x7F)])
    }

    func sendCC(channel: Int, control: Int, value: Int) {
        let s = UInt8(0xB0 | (channel & 0x0F))
        sendBytes([s, UInt8(control & 0x7F), UInt8(value & 0x7F)])
    }

    /// 14-bit pitch wheel: value14 in 0...16383
    func sendPitchWheel(channel: Int, value14: Int) {
        let clamped = max(0, min(16383, value14))
        let lsb = UInt8(clamped & 0x7F)
        let msb = UInt8((clamped >> 7) & 0x7F)
        let s = UInt8(0xE0 | (channel & 0x0F))
        sendBytes([s, lsb, msb])
    }

    private func sendBytes(_ bytes: [UInt8]) {
        guard !bytes.isEmpty else { return }
        var packetList = MIDIPacketList()
        var packet = MIDIPacketListInit(&packetList)
        packet = MIDIPacketListAdd(&packetList, MemoryLayout<MIDIPacketList>.size, packet, 0, bytes.count, bytes)
        _ = packet

        if virtualSource != 0 {
            MIDIReceived(virtualSource, &packetList)
        }
        if iacDest != 0 && outPort != 0 {
            MIDISend(outPort, iacDest, &packetList)
        }
    }

    // MARK: - Receiving

    private func handlePacketList(_ listPtr: UnsafePointer<MIDIPacketList>, source: FeedbackSource) {
        var packet = listPtr.pointee.packet
        for _ in 0..<listPtr.pointee.numPackets {
            let count = Int(packet.length)
            if count >= 3 {
                let bytes = withUnsafeBytes(of: packet.data) { Array($0.prefix(count)) }
                var idx = 0
                while idx + 2 < bytes.count {
                    let status = bytes[idx]
                    if status & 0x80 != 0 {
                        let msg = FeedbackMessage(
                            source: source,
                            status: status,
                            data1: bytes[idx + 1],
                            data2: bytes[idx + 2]
                        )
                        onFeedback?(msg)
                        idx += 3
                    } else {
                        idx += 1
                    }
                }
            }
            packet = MIDIPacketNext(&packet).pointee
        }
    }

    private func endpointName(_ ep: MIDIEndpointRef) -> String? {
        var name: Unmanaged<CFString>?
        let status = MIDIObjectGetStringProperty(ep, kMIDIPropertyDisplayName, &name)
        if status == noErr, let str = name?.takeRetainedValue() {
            return str as String
        }
        return nil
    }
}
