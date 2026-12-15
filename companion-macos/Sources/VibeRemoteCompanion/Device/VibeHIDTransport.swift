import Foundation
@preconcurrency import IOKit.hid
import VibeRemoteCore

@MainActor
protocol VibeDeviceTransportDelegate: AnyObject {
    func transportDidUpdateStatus(_ status: DeviceStatusPayload, isSimulated: Bool)
    func transportDidDisconnect(isSimulated: Bool)
    func transportDidReceiveMacro(_ event: MacroEventPayload)
    func transportDidReceiveVoiceTelemetry(_ telemetry: VoiceTelemetryPayload)
    func transportDidReceiveLiveInput(_ event: LiveInputEventPayload)
    func transportDidUpdateMeetingMic(_ enabled: Bool)
    func transportDidLog(_ line: String)
}

@MainActor
protocol VibeDeviceTransport: AnyObject {
    var delegate: VibeDeviceTransportDelegate? { get set }
    var isSimulated: Bool { get }
    var isConnected: Bool { get }
    func start()
    func stop()
    @discardableResult func sendPacket(_ packet: VendorHIDPacket) -> Bool
}

/// Real IOKit Vendor HID (64B) transport for Vibe Remote (USB-C Wired + 2.4G Ultra-Narrow Dongle).
/// Uses a dedicated heap-allocated raw report buffer so IOKit's async input callback pointer stays
/// valid for the full lifetime of the transport (avoiding Swift Array inout temporary-pointer UB).
@MainActor
final class IOKitVibeHIDTransport: VibeDeviceTransport {
    weak var delegate: VibeDeviceTransportDelegate?
    let isSimulated = false
    private(set) var isConnected = false

    private nonisolated(unsafe) var manager: IOHIDManager?
    private var attachedDevices: [IOHIDDevice] = []
    private nonisolated(unsafe) var activeDevice: IOHIDDevice?
    private nonisolated(unsafe) let reportBufferPtr: UnsafeMutablePointer<UInt8>
    private let reportBufferSize = VendorHIDPacket.packetSize
    var productID: Int? {
        guard let device = activeDevice else { return nil }
        return (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue
    }
    var serialNumber: String? {
        guard let device = activeDevice else { return nil }
        return IOHIDDeviceGetProperty(device, kIOHIDSerialNumberKey as CFString) as? String
    }

    private var seq = UInt8.random(in: 0...255)
    private(set) var session: UInt64 = 0
    private var pending: [UInt8: (VendorHIDCommand, CheckedContinuation<Data, Error>, Task<Void, Never>)] = [:]

    /// Match both command and sequence so asynchronous telemetry cannot satisfy a write.
    func request(_ command: VendorHIDCommand, _ payload: Data = Data()) async throws -> Data {
        guard isConnected, pending.count < 256 else { throw HardwareConfigError.disconnected }
        repeat { seq &+= 1 } while pending[seq] != nil
        let id = seq
        return try await withCheckedThrowingContinuation { continuation in
            let timeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
                self?.pending.removeValue(forKey: id)?.1.resume(throwing: HardwareConfigError.timedOut)
            }
            pending[id] = (command, continuation, timeout)
            if !sendPacket(VendorHIDPacket(command: command, sequence: id, payload: payload)) {
                timeout.cancel()
                pending.removeValue(forKey: id)?.1.resume(throwing: HardwareConfigError.sendFailed)
            }
        }
    }

    func writePage(_ payload: Data) async throws {
        let ack = try await request(.writeConfig, payload)
        guard ack == Data([0]) else { throw HardwareConfigError.rejected }
        let address = Data(payload.prefix(payload.first == 0x10 ? 2 : 3))
        let readback = try await request(.readConfig, address)
        guard readback == payload else { throw HardwareConfigError.mismatch }
    }

    func writeSetting(_ command: VendorHIDCommand, _ payload: Data) async throws {
        let echo = try await request(command, payload)
        guard echo == payload else { throw HardwareConfigError.rejected }
        let readback = try await request(command)
        guard readback == payload else { throw HardwareConfigError.mismatch }
    }

    init() {
        self.reportBufferPtr = UnsafeMutablePointer<UInt8>.allocate(capacity: VendorHIDPacket.packetSize)
        self.reportBufferPtr.initialize(repeating: 0, count: VendorHIDPacket.packetSize)
    }

    deinit {
        if let device = activeDevice {
            IOHIDDeviceRegisterInputReportCallback(device, reportBufferPtr, reportBufferSize, nil, nil)
        }
        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        }
        reportBufferPtr.deinitialize(count: reportBufferSize)
        reportBufferPtr.deallocate()
    }

    func start() {
        guard manager == nil else { return }
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [
                kIOHIDVendorIDKey as String: VibeHardwareIDs.vendorID,
                kIOHIDProductIDKey as String: VibeHardwareIDs.wiredRemoteProductID,
                kIOHIDDeviceUsagePageKey as String: VibeHardwareIDs.vendorUsagePage,
                kIOHIDDeviceUsageKey as String: VibeHardwareIDs.vendorUsage,
            ],
            [
                kIOHIDVendorIDKey as String: VibeHardwareIDs.vendorID,
                kIOHIDProductIDKey as String: VibeHardwareIDs.dongle24GProductID,
                kIOHIDDeviceUsagePageKey as String: VibeHardwareIDs.vendorUsagePage,
                kIOHIDDeviceUsageKey as String: VibeHardwareIDs.vendorUsage,
            ],
        ]
        IOHIDManagerSetDeviceMatchingMultiple(mgr, matches as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let this = Unmanaged<IOKitVibeHIDTransport>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in this.handleDeviceMatched(device) }
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx else { return }
            let this = Unmanaged<IOKitVibeHIDTransport>.fromOpaque(ctx).takeUnretainedValue()
            Task { @MainActor in this.handleDeviceRemoved(device) }
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        let status = IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        if status == kIOReturnSuccess {
            manager = mgr
            delegate?.transportDidLog("IOHIDManager ready (VID 0x\(String(VibeHardwareIDs.vendorID, radix: 16)))")
        } else {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            delegate?.transportDidLog("IOHIDManagerOpen failed: \(status)")
        }
    }

    func stop() {
        detachActiveDeviceCallback()
        attachedDevices.removeAll()
        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
        isConnected = false
    }

    @discardableResult
    func sendPacket(_ packet: VendorHIDPacket) -> Bool {
        guard let device = activeDevice, let encoded = try? packet.encode() else { return false }
        return encoded.withUnsafeBytes { rawBuf -> Bool in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return false }
            let res = IOHIDDeviceSetReport(
                device,
                kIOHIDReportTypeOutput,
                CFIndex(VendorHIDPacket.reportID),
                ptr,
                encoded.count
            )
            if res != kIOReturnSuccess {
                delegate?.transportDidLog("IOHIDDeviceSetReport failed: 0x\(String(UInt32(bitPattern: res), radix: 16))")
            }
            return res == kIOReturnSuccess
        }
    }

    private func attachActiveDevice(_ device: IOHIDDevice) {
        if let current = activeDevice, CFEqual(current, device) {
            return
        }
        if activeDevice != nil {
            detachActiveDeviceCallback()
            delegate?.transportDidDisconnect(isSimulated: false)
        }
        activeDevice = device
        isConnected = true
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(
            device,
            reportBufferPtr,
            reportBufferSize,
            { ctx, result, sender, _, reportID, report, length in
                guard let ctx, result == kIOReturnSuccess, let sender else { return }
                let source = UInt(bitPattern: sender)
                let data: Data
                if length == VendorHIDPacket.packetSize {
                    data = Data(bytes: report, count: length)
                } else if length == VendorHIDPacket.packetSize - 1, reportID == UInt32(VendorHIDPacket.reportID) {
                    var full = Data(capacity: VendorHIDPacket.packetSize)
                    full.append(VendorHIDPacket.reportID)
                    full.append(report, count: length)
                    data = full
                } else {
                    return
                }
                let this = Unmanaged<IOKitVibeHIDTransport>.fromOpaque(ctx).takeUnretainedValue()
                Task { @MainActor in
                    guard let current = this.activeDevice,
                          UInt(bitPattern: Unmanaged.passUnretained(current).toOpaque()) == source else { return }
                    this.handleIncomingReport(data)
                }
            },
            ctx
        )
        delegate?.transportDidLog("Vibe Remote HID device attached")
        seq &+= 1
        _ = sendPacket(VendorHIDPacket(command: .getStatus, sequence: seq))
    }

    private func detachActiveDeviceCallback() {
        session &+= 1
        isConnected = false
        for (_, waiter, timer) in pending.values {
            timer.cancel()
            waiter.resume(throwing: HardwareConfigError.disconnected)
        }
        pending.removeAll()
        if let device = activeDevice {
            IOHIDDeviceRegisterInputReportCallback(device, reportBufferPtr, reportBufferSize, nil, nil)
            activeDevice = nil
        }
    }

    private func handleDeviceMatched(_ device: IOHIDDevice) {
        if !attachedDevices.contains(where: { CFEqual($0, device) }) {
            attachedDevices.append(device)
        }
        // Prefer wired USB-C Remote when both Remote and Dongle are plugged in simultaneously.
        let pid = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? NSNumber)?.intValue
        if activeDevice == nil || pid == VibeHardwareIDs.wiredRemoteProductID {
            attachActiveDevice(device)
        }
    }

    private func handleDeviceRemoved(_ device: IOHIDDevice) {
        attachedDevices.removeAll { CFEqual($0, device) }
        guard let current = activeDevice, CFEqual(current, device) else { return }
        detachActiveDeviceCallback()
        delegate?.transportDidDisconnect(isSimulated: false)

        if let fallback = attachedDevices.first {
            delegate?.transportDidLog("Primary HID detached; switching to secondary attached Vibe HID")
            attachActiveDevice(fallback)
        } else {
            isConnected = false
            delegate?.transportDidLog("Vibe Remote HID device detached")
        }
    }

    private func handleIncomingReport(_ data: Data) {
        autoreleasepool {
            guard let packet = try? VendorHIDPacket.decode(data) else { return }
            if let (expected, waiter, timer) = pending[packet.sequence], expected == packet.command {
                pending.removeValue(forKey: packet.sequence)
                timer.cancel()
                waiter.resume(returning: packet.payload)
            }
            switch packet.command {
            case .getStatus:
                if let status = DeviceStatusPayload.decode(packet.payload) {
                    delegate?.transportDidUpdateStatus(status, isSimulated: false)
                }
            case .macroEvent:
                if let ev = MacroEventPayload.decode(packet.payload) {
                    delegate?.transportDidReceiveMacro(ev)
                }
            case .voiceTelemetry:
                if let tel = VoiceTelemetryPayload.decode(packet.payload) {
                    delegate?.transportDidReceiveVoiceTelemetry(tel)
                }
            case .liveInputEvent:
                if let ev = LiveInputEventPayload.decode(packet.payload) {
                    delegate?.transportDidReceiveLiveInput(ev)
                }
            case .meetingMicEvent:
                if packet.payload.count == 1, let value = packet.payload.first, value <= 1 {
                    delegate?.transportDidUpdateMeetingMic(value == 1)
                }
            default:
                break
            }
        }
    }
}

/// Zero-idle-timer hardware simulator exercising the exact same 64B VendorHIDPacket wire format.
@MainActor
final class MockVibeDeviceTransport: VibeDeviceTransport {
    weak var delegate: VibeDeviceTransportDelegate?
    let isSimulated = true
    private(set) var isConnected = false

    private var status = DeviceStatusPayload()
    private var voiceTimer: Timer?
    private var voicePhase: Double = 0

    func start() {
        isConnected = true
        delegate?.transportDidUpdateStatus(status, isSimulated: true)
    }

    func stop() {
        stopSimulatedVoice()
        isConnected = false
    }

    func setSimulatedMode(_ mode: ConnectionMode) {
        status.connectionMode = mode
        status.isCharging = (mode == .wiredUSBC)
        status.batteryPercent = mode == .wiredUSBC ? 94 : 88
        status.wirelessChannel = mode == .wireless24G ? 6 : 0
        status.rssiDBm = mode == .wireless24G ? -42 : 0
        delegate?.transportDidUpdateStatus(status, isSimulated: true)
    }

    func simulateKeyPress(_ control: VibeControlID) {
        let press = VendorHIDPacket(command: .liveInputEvent, payload: LiveInputEventPayload(control: control, phase: .pressed).encode())
        if let raw = try? press.encode(), let decoded = try? VendorHIDPacket.decode(raw),
           let ev = LiveInputEventPayload.decode(decoded.payload) {
            delegate?.transportDidReceiveLiveInput(ev)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            let rel = VendorHIDPacket(command: .liveInputEvent, payload: LiveInputEventPayload(control: control, phase: .released).encode())
            if let raw = try? rel.encode(), let decoded = try? VendorHIDPacket.decode(raw),
               let ev = LiveInputEventPayload.decode(decoded.payload) {
                self.delegate?.transportDidReceiveLiveInput(ev)
            }
        }
    }

    func startSimulatedVoice(handsFree: Bool = false) {
        stopSimulatedVoice()
        voicePhase = 0
        let state: VoiceState = handsFree ? .handsFreeLock : .streaming
        // 25 Hz telemetry ONLY while actively simulating voice; released immediately on stop.
        voiceTimer = Timer.scheduledTimer(withTimeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.voicePhase += 0.34
                var bands = [UInt8]()
                bands.reserveCapacity(11)
                for i in 0..<11 {
                    let wave = (sin(self.voicePhase + Double(i) * 0.65) + 1.0) * 0.5
                    let envelope = 1.0 - abs(Double(i) - 5.0) * 0.11
                    let val = UInt8(max(24, min(250, Int(wave * envelope * 235.0))))
                    bands.append(val)
                }
                let rms = bands[5]
                let pkt = VendorHIDPacket(
                    command: .voiceTelemetry,
                    payload: VoiceTelemetryPayload(voiceState: state, rmsLevel: rms, bands11: bands).encode()
                )
                if let raw = try? pkt.encode(), let decoded = try? VendorHIDPacket.decode(raw),
                   let tel = VoiceTelemetryPayload.decode(decoded.payload) {
                    self.delegate?.transportDidReceiveVoiceTelemetry(tel)
                }
            }
        }
    }

    func stopSimulatedVoice() {
        voiceTimer?.invalidate()
        voiceTimer = nil
        let idle = VoiceTelemetryPayload(voiceState: .idle, rmsLevel: 0, bands11: Array(repeating: 0, count: 11))
        delegate?.transportDidReceiveVoiceTelemetry(idle)
    }

    @discardableResult
    func sendPacket(_ packet: VendorHIDPacket) -> Bool {
        guard let wire = try? packet.encode(),
              let decoded = try? VendorHIDPacket.decode(wire) else {
            return false
        }
        switch decoded.command {
        case .getStatus:
            delegate?.transportDidUpdateStatus(status, isSimulated: true)
        case .setActiveProfile:
            if let profileIndex = decoded.payload.first {
                status.activeProfileIndex = profileIndex
                delegate?.transportDidLog("Sim NVS ← SET_ACTIVE_PROFILE(\(profileIndex)) [64B CRC OK]")
            }
        case .audioDSPCfg:
            if let cfg = AudioDSPConfig.decode(decoded.payload) {
                delegate?.transportDidLog("Sim NVS ← AUDIO_DSP(gain=+\(cfg.micGainDB)dB softMute=\(cfg.softMuteMs)ms tail=\(cfg.tailHoldMs)ms autoStop=\(cfg.autoStopSec)s) [64B CRC OK]")
            }
        case .feedbackCfg:
            if let cfg = FeedbackConfig.decode(decoded.payload) {
                status.mirrorLeftHand = cfg.mirrorLeftHand
                delegate?.transportDidUpdateStatus(status, isSimulated: true)
                delegate?.transportDidLog("Sim NVS ← FEEDBACK(mirror=\(cfg.mirrorLeftHand) haptic=\(cfg.hapticLevel.rawValue) led=\(cfg.ledBrightness)%) [64B CRC OK]")
            }
        case .writeConfig:
            delegate?.transportDidLog("Sim NVS ← WRITE_CONFIG(\(decoded.payload.count)B) [64B CRC OK]")
        case .pairingCtrl:
            delegate?.transportDidLog("Sim ← PAIRING_CTRL entered 2.4G pairing window")
        default:
            break
        }
        return true
    }
}
