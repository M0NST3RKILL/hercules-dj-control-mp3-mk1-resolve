import Foundation
import HerculesResolveCore
import IOKit.hid

/// Native event-driven IOKit HID manager for the Hercules DJ Control MP3.
/// Runs its own background CFRunLoop thread for zero-polling USB input & LED output.
final class HIDDeviceManager {
    var onConnectionChanged: ((Bool, String) -> Void)?
    var onPacket: (([UInt8]) -> Void)?
    var onLog: ((String) -> Void)?

    private var config = DeviceConfig()
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var manager: IOHIDManager?
    private var activeDevice: IOHIDDevice?
    private var grabbedDevices: [IOHIDDevice] = []
    private var reportBuffer = [UInt8](repeating: 0, count: 64)
    private let stateLock = NSLock()
    private var lastLedSend: TimeInterval = 0

    func start(config: DeviceConfig) {
        stop()
        self.config = config
        let t = Thread { [weak self] in
            self?.runLoopMain()
        }
        t.name = "HerculesHID"
        t.qualityOfService = .userInteractive
        thread = t
        t.start()
    }

    func stop() {
        if let rl = runLoop {
            CFRunLoopStop(rl)
        }
        thread?.cancel()
        thread = nil
        runLoop = nil
    }

    func sendLeds(_ bytes: [UInt8]) {
        guard bytes.count >= 3 else { return }
        stateLock.lock()
        let dev = activeDevice
        let ledReportId = config.ledReportIdInt
        let now = ProcessInfo.processInfo.systemUptime
        let delta = now - lastLedSend
        if delta < 0.008 {
            usleep(useconds_t((0.008 - delta) * 1_000_000))
        }
        lastLedSend = ProcessInfo.processInfo.systemUptime
        stateLock.unlock()

        guard let dev else { return }
        var payload: [UInt8] = [UInt8(ledReportId & 0xFF), bytes[0], bytes[1], bytes[2]]
        let res = IOHIDDeviceSetReport(
            dev,
            kIOHIDReportTypeOutput,
            CFIndex(ledReportId),
            &payload,
            payload.count
        )
        if res != kIOReturnSuccess {
            // Fallback without report ID prefix
            var fallback: [UInt8] = [bytes[0], bytes[1], bytes[2]]
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, 0, &fallback, fallback.count)
        }
    }

    // MARK: - Private IOKit RunLoop

    private func runLoopMain() {
        let rl = CFRunLoopGetCurrent()!
        runLoop = rl

        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = mgr

        let match: [String: Any] = [
            kIOHIDVendorIDKey as String: config.vidInt,
            kIOHIDProductIDKey as String: config.pidInt,
        ]
        IOHIDManagerSetDeviceMatching(mgr, match as CFDictionary)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDDeviceManager>.fromOpaque(ctx).takeUnretainedValue()
            me.handleMatch(device)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let me = Unmanaged<HIDDeviceManager>.fromOpaque(ctx).takeUnretainedValue()
            me.handleRemoval(device)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
        let openRes = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if openRes != kIOReturnSuccess {
            onConnectionChanged?(false, "HID open failed (check Input Monitoring)")
            onLog?("IOHIDManagerOpen failed: \(openRes)")
        } else {
            onConnectionChanged?(false, "Waiting for Hercules DJ Control MP3…")
        }

        CFRunLoopRun()

        // Cleanup on stop
        stateLock.lock()
        let dev = activeDevice
        let grabbed = grabbedDevices
        activeDevice = nil
        grabbedDevices = []
        stateLock.unlock()

        if let dev {
            var off: [UInt8] = [UInt8(config.ledReportIdInt & 0xFF), 0, 0, 0]
            IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(config.ledReportIdInt), &off, off.count)
            IOHIDDeviceClose(dev, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        for g in grabbed {
            IOHIDDeviceClose(g, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        IOHIDManagerUnscheduleFromRunLoop(mgr, rl, CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        manager = nil
    }

    private func intProperty(_ dev: IOHIDDevice, key: String) -> Int? {
        guard let prop = IOHIDDeviceGetProperty(dev, key as CFString) else { return nil }
        return (prop as? NSNumber)?.intValue
    }

    private func handleMatch(_ device: IOHIDDevice) {
        let usagePage = intProperty(device, key: kIOHIDPrimaryUsagePageKey) ?? -1
        let usage = intProperty(device, key: kIOHIDPrimaryUsageKey) ?? -1
        let iface = intProperty(device, key: "InterfaceNumber") ?? -1

        // Primary controller interface (joystick / interface 0)
        let isMain = (usagePage == 1 && usage == 4) || iface == 0

        if isMain {
            let res = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
            guard res == kIOReturnSuccess else {
                onLog?("Failed to open main HID interface (err=\(res))")
                onConnectionChanged?(false, "Permission denied — enable Input Monitoring")
                return
            }

            stateLock.lock()
            activeDevice = device
            stateLock.unlock()

            let ctx = Unmanaged.passUnretained(self).toOpaque()
            IOHIDDeviceRegisterInputReportCallback(
                device,
                &reportBuffer,
                reportBuffer.count,
                { ctx, _, _, _, reportId, report, reportLength in
                    guard let ctx, reportLength > 0 else { return }
                    let me = Unmanaged<HIDDeviceManager>.fromOpaque(ctx).takeUnretainedValue()
                    var bytes = Array(UnsafeBufferPointer(start: report, count: reportLength))
                    // Ensure raw[0] is the report ID (matching hidapi layout in profiles.json)
                    if bytes.first != UInt8(reportId & 0xFF) && reportId > 0 {
                        bytes.insert(UInt8(reportId & 0xFF), at: 0)
                    }
                    me.handleReport(bytes)
                },
                ctx
            )
            onLog?("HID connected (page=\(usagePage) usage=\(usage))")
            onConnectionChanged?(true, "Connected")
        } else if config.grabOtherInterfaces {
            // Seize auxiliary mouse interface so joystick doesn't move the OS cursor
            let res = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
            if res == kIOReturnSuccess {
                stateLock.lock()
                grabbedDevices.append(device)
                stateLock.unlock()
                onLog?("Claimed auxiliary interface (page=\(usagePage) usage=\(usage)) — OS mouse blocked")
            }
        }
    }

    private func handleRemoval(_ device: IOHIDDevice) {
        stateLock.lock()
        let wasMain = (activeDevice === device)
        if wasMain { activeDevice = nil }
        grabbedDevices.removeAll { $0 === device }
        stateLock.unlock()

        if wasMain {
            onLog?("Controller disconnected")
            onConnectionChanged?(false, "Controller disconnected")
        }
    }

    private func handleReport(_ bytes: [UInt8]) {
        guard bytes.count >= config.minPacketLen else { return }
        guard Int(bytes[0]) == config.inputReportIdInt else { return }
        onPacket?(bytes)
    }
}
