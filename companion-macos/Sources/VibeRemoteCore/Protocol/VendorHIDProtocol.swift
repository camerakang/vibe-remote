import Foundation

/// USB / Vendor HID hardware identifiers shared between companion-macos and ESP32-S3 firmware.
public enum VibeHardwareIDs {
    /// Espressif community test VID; replace once dedicated PID allocation is finalized.
    public static let vendorID: Int = 0x303A
    public static let wiredRemoteProductID: Int = 0x8201
    public static let dongle24GProductID: Int = 0x8202
    public static let vendorUsagePage: Int = 0xFF00
    public static let vendorUsage: Int = 0x01
    public static let micDeviceNameMarker: String = "Vibe Remote"
}

/// 64-byte Vendor HID command opcodes (v1.0 contract).
public enum VendorHIDCommand: UInt8, Sendable, CaseIterable {
    case getStatus        = 0x01
    case setActiveProfile = 0x02
    case readConfig       = 0x03
    case writeConfig      = 0x04
    case audioDSPCfg      = 0x05
    case feedbackCfg      = 0x06
    case pairingCtrl      = 0x07
    case macroEvent       = 0x10
    case voiceTelemetry   = 0x11
    case liveInputEvent   = 0x12
    case meetingMicEvent  = 0x13
}

public enum VendorHIDError: Error, Equatable, Sendable {
    case invalidPacketLength(Int)
    case invalidReportID(UInt8)
    case unknownCommand(UInt8)
    case invalidPayloadLength(UInt8)
    case crcMismatch(expected: UInt16, actual: UInt16)
    case payloadTooLarge(Int)
}

/// CRC16-CCITT (polynomial 0x1021, initial value 0xFFFF).
public enum CRC16CCITT {
    public static func compute<C: Collection>(_ bytes: C) -> UInt16 where C.Element == UInt8 {
        var crc: UInt16 = 0xFFFF
        for byte in bytes {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                if (crc & 0x8000) != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc <<= 1
                }
            }
        }
        return crc
    }
}

/// Fixed 64-byte Vendor HID frame:
/// [0] ReportID (0x56 'V') | [1] Cmd | [2] Seq | [3] Len | [4..61] Payload | [62..63] CRC16-CCITT (LE)
public struct VendorHIDPacket: Equatable, Sendable {
    public static let reportID: UInt8 = 0x56
    public static let packetSize: Int = 64
    public static let maxPayloadSize: Int = 58

    public var command: VendorHIDCommand
    public var sequence: UInt8
    public var payload: Data

    public init(command: VendorHIDCommand, sequence: UInt8 = 0, payload: Data = Data()) {
        self.command = command
        self.sequence = sequence
        self.payload = payload
    }

    public func encode() throws -> Data {
        guard payload.count <= Self.maxPayloadSize else {
            throw VendorHIDError.payloadTooLarge(payload.count)
        }
        var buf = [UInt8](repeating: 0, count: Self.packetSize)
        buf[0] = Self.reportID
        buf[1] = command.rawValue
        buf[2] = sequence
        buf[3] = UInt8(payload.count)
        for (idx, b) in payload.enumerated() {
            buf[4 + idx] = b
        }
        let crc = CRC16CCITT.compute(buf[0..<62])
        buf[62] = UInt8(crc & 0xFF)
        buf[63] = UInt8((crc >> 8) & 0xFF)
        return Data(buf)
    }

    public static func decode(_ data: Data) throws -> VendorHIDPacket {
        guard data.count == packetSize else {
            throw VendorHIDError.invalidPacketLength(data.count)
        }
        let bytes = [UInt8](data)
        guard bytes[0] == reportID else {
            throw VendorHIDError.invalidReportID(bytes[0])
        }
        guard let cmd = VendorHIDCommand(rawValue: bytes[1]) else {
            throw VendorHIDError.unknownCommand(bytes[1])
        }
        let length = bytes[3]
        guard Int(length) <= maxPayloadSize else {
            throw VendorHIDError.invalidPayloadLength(length)
        }
        let expectedCRC = CRC16CCITT.compute(bytes[0..<62])
        let actualCRC = UInt16(bytes[62]) | (UInt16(bytes[63]) << 8)
        guard expectedCRC == actualCRC else {
            throw VendorHIDError.crcMismatch(expected: expectedCRC, actual: actualCRC)
        }
        let payload = Data(bytes[4..<(4 + Int(length))])
        return VendorHIDPacket(command: cmd, sequence: bytes[2], payload: payload)
    }
}

public struct FirmwareVersion: Equatable, Sendable, Codable {
    public var major: UInt8
    public var minor: UInt8
    public var patch: UInt8

    public init(_ major: UInt8, _ minor: UInt8, _ patch: UInt8) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var displayString: String { "v\(major).\(minor).\(patch)" }
}

/// Payload for 0x01 GET_STATUS (14 bytes).
public struct DeviceStatusPayload: Equatable, Sendable {
    public var remoteFirmware: FirmwareVersion
    public var dongleFirmware: FirmwareVersion
    public var batteryPercent: UInt8
    public var isCharging: Bool
    public var connectionMode: ConnectionMode
    public var activeProfileIndex: UInt8
    public var mirrorLeftHand: Bool
    public var wirelessChannel: UInt8
    public var rssiDBm: Int8
    public var isHoldLocked: Bool

    public init(
        remoteFirmware: FirmwareVersion = FirmwareVersion(1, 0, 0),
        dongleFirmware: FirmwareVersion = FirmwareVersion(1, 0, 0),
        batteryPercent: UInt8 = 88,
        isCharging: Bool = false,
        connectionMode: ConnectionMode = .wireless24G,
        activeProfileIndex: UInt8 = 1,
        mirrorLeftHand: Bool = false,
        wirelessChannel: UInt8 = 6,
        rssiDBm: Int8 = -42,
        isHoldLocked: Bool = false
    ) {
        self.remoteFirmware = remoteFirmware
        self.dongleFirmware = dongleFirmware
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.connectionMode = connectionMode
        self.activeProfileIndex = activeProfileIndex
        self.mirrorLeftHand = mirrorLeftHand
        self.wirelessChannel = wirelessChannel
        self.rssiDBm = rssiDBm
        self.isHoldLocked = isHoldLocked
    }

    public func encode() -> Data {
        Data([
            remoteFirmware.major, remoteFirmware.minor, remoteFirmware.patch,
            dongleFirmware.major, dongleFirmware.minor, dongleFirmware.patch,
            min(batteryPercent, 100),
            isCharging ? 1 : 0,
            connectionMode.wireCode,
            activeProfileIndex,
            mirrorLeftHand ? 1 : 0,
            wirelessChannel,
            UInt8(bitPattern: rssiDBm),
            isHoldLocked ? 1 : 0,
        ])
    }

    public static func decode(_ data: Data) -> DeviceStatusPayload? {
        guard data.count >= 14 else { return nil }
        let b = [UInt8](data)
        return DeviceStatusPayload(
            remoteFirmware: FirmwareVersion(b[0], b[1], b[2]),
            dongleFirmware: FirmwareVersion(b[3], b[4], b[5]),
            batteryPercent: min(b[6], 100),
            isCharging: b[7] != 0,
            connectionMode: ConnectionMode.fromWireCode(b[8]),
            activeProfileIndex: b[9],
            mirrorLeftHand: b[10] != 0,
            wirelessChannel: b[11],
            rssiDBm: Int8(bitPattern: b[12]),
            isHoldLocked: b[13] != 0
        )
    }
}

/// Payload for 0x05 AUDIO_DSP_CFG (8 bytes).
public struct AudioDSPConfig: Equatable, Sendable, Codable {
    public var micGainDB: UInt8         // 0..18 (default 6)
    public var softMuteMs: UInt8        // 0..60 (default 25)
    public var releaseDeclickMs: UInt8  // 0..40 (default 18)
    public var tailHoldMs: UInt16       // 0..300 (default 150)
    public var pttMode: PTTTriggerMode
    public var autoStopSec: UInt16      // 60..1800 (default 300)

    public init(
        micGainDB: UInt8 = 6,
        softMuteMs: UInt8 = 25,
        releaseDeclickMs: UInt8 = 18,
        tailHoldMs: UInt16 = 150,
        pttMode: PTTTriggerMode = .pushToTalk,
        autoStopSec: UInt16 = 300
    ) {
        self.micGainDB = min(micGainDB, 18)
        self.softMuteMs = min(softMuteMs, 60)
        self.releaseDeclickMs = min(releaseDeclickMs, 40)
        self.tailHoldMs = min(tailHoldMs, 300)
        self.pttMode = pttMode
        self.autoStopSec = max(60, min(autoStopSec, 1800))
    }

    public func encode() -> Data {
        let clampedGain = min(micGainDB, 18)
        let clampedSoft = min(softMuteMs, 60)
        let clampedDeclick = min(releaseDeclickMs, 40)
        let clampedTail = min(tailHoldMs, 300)
        let clampedAutoStop = max(60, min(autoStopSec, 1800))
        return Data([
            clampedGain,
            clampedSoft,
            clampedDeclick,
            UInt8(clampedTail & 0xFF),
            UInt8((clampedTail >> 8) & 0xFF),
            pttMode.wireCode,
            UInt8(clampedAutoStop & 0xFF),
            UInt8((clampedAutoStop >> 8) & 0xFF),
        ])
    }

    public static func decode(_ data: Data) -> AudioDSPConfig? {
        guard data.count >= 8 else { return nil }
        let b = [UInt8](data)
        return AudioDSPConfig(
            micGainDB: b[0],
            softMuteMs: b[1],
            releaseDeclickMs: b[2],
            tailHoldMs: UInt16(b[3]) | (UInt16(b[4]) << 8),
            pttMode: PTTTriggerMode.fromWireCode(b[5]),
            autoStopSec: UInt16(b[6]) | (UInt16(b[7]) << 8)
        )
    }
}

/// Payload for 0x06 FEEDBACK_CFG (5 bytes).
public struct FeedbackConfig: Equatable, Sendable, Codable {
    public var mirrorLeftHand: Bool
    public var hapticLevel: HapticLevel
    public var ledBrightness: UInt8   // 0..100
    public var ledRMSBreath: Bool
    public var meetingMicMode: Bool

    public init(
        mirrorLeftHand: Bool = false,
        hapticLevel: HapticLevel = .standard,
        ledBrightness: UInt8 = 75,
        ledRMSBreath: Bool = true,
        meetingMicMode: Bool = false
    ) {
        self.mirrorLeftHand = mirrorLeftHand
        self.hapticLevel = hapticLevel
        self.ledBrightness = min(ledBrightness, 100)
        self.ledRMSBreath = ledRMSBreath
        self.meetingMicMode = meetingMicMode
    }

    public func encode() -> Data {
        Data([
            mirrorLeftHand ? 1 : 0,
            hapticLevel.wireCode,
            min(ledBrightness, 100),
            ledRMSBreath ? 1 : 0,
            meetingMicMode ? 1 : 0,
        ])
    }

    public static func decode(_ data: Data) -> FeedbackConfig? {
        guard data.count >= 5 else { return nil }
        let b = [UInt8](data)
        return FeedbackConfig(
            mirrorLeftHand: b[0] != 0,
            hapticLevel: HapticLevel.fromWireCode(b[1]),
            ledBrightness: min(b[2], 100),
            ledRMSBreath: b[3] != 0,
            meetingMicMode: b[4] != 0
        )
    }
}

/// Payload for 0x10 MACRO_EVENT (2 bytes).
public enum MacroEventActionType: UInt8, Sendable {
    case pastePhrase     = 0
    case focusComposer   = 1
    case tempVoiceHotkey = 2
    case switchProfile   = 3
    case holdLockNotice  = 4
}

public struct MacroEventPayload: Equatable, Sendable {
    public var macroID: UInt8
    public var actionType: MacroEventActionType

    public init(macroID: UInt8, actionType: MacroEventActionType) {
        self.macroID = macroID
        self.actionType = actionType
    }

    public func encode() -> Data { Data([macroID, actionType.rawValue]) }

    public static func decode(_ data: Data) -> MacroEventPayload? {
        guard data.count >= 2, let type = MacroEventActionType(rawValue: data[1]) else { return nil }
        return MacroEventPayload(macroID: data[0], actionType: type)
    }
}

/// Payload for 0x11 VOICE_TELEMETRY (13 bytes: voiceState + rms + 11 bands).
public struct VoiceTelemetryPayload: Equatable, Sendable {
    public var voiceState: VoiceState
    public var rmsLevel: UInt8
    public var bands11: [UInt8] // exactly 11 entries, 0..255

    public init(voiceState: VoiceState, rmsLevel: UInt8, bands11: [UInt8]) {
        self.voiceState = voiceState
        self.rmsLevel = rmsLevel
        if bands11.count == 11 {
            self.bands11 = bands11
        } else {
            var padded = Array(bands11.prefix(11))
            while padded.count < 11 { padded.append(rmsLevel) }
            self.bands11 = padded
        }
    }

    public func encode() -> Data {
        var bytes: [UInt8] = [voiceState.wireCode, rmsLevel]
        bytes.append(contentsOf: bands11)
        return Data(bytes)
    }

    public static func decode(_ data: Data) -> VoiceTelemetryPayload? {
        guard data.count >= 13 else { return nil }
        let b = [UInt8](data)
        return VoiceTelemetryPayload(
            voiceState: VoiceState.fromWireCode(b[0]),
            rmsLevel: b[1],
            bands11: Array(b[2..<13])
        )
    }
}

/// Payload for 0x12 LIVE_INPUT_EVENT (2 bytes).
public enum LiveInputPhase: UInt8, Sendable {
    case released = 0
    case pressed  = 1
    case rotatedCW = 2
    case rotatedCCW = 3
}

public struct LiveInputEventPayload: Equatable, Sendable {
    public var control: VibeControlID
    public var phase: LiveInputPhase

    public init(control: VibeControlID, phase: LiveInputPhase) {
        self.control = control
        self.phase = phase
    }

    public func encode() -> Data { Data([control.wireIndex, phase.rawValue]) }

    public static func decode(_ data: Data) -> LiveInputEventPayload? {
        guard data.count >= 2,
              let control = VibeControlID.fromWireIndex(data[0]),
              let phase = LiveInputPhase(rawValue: data[1]) else { return nil }
        return LiveInputEventPayload(control: control, phase: phase)
    }
}
