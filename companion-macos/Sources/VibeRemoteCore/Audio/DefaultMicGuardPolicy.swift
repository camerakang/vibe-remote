import Foundation

public struct AudioInputDeviceSummary: Equatable, Identifiable, Sendable {
    public var uid: String
    public var name: String
    public var isVibeRemoteMic: Bool
    public var modelUID: String

    public var id: String { uid }

    public init(uid: String, name: String, isVibeRemoteMic: Bool? = nil, modelUID: String = "") {
        self.uid = uid
        self.name = name
        self.modelUID = modelUID
        self.isVibeRemoteMic = isVibeRemoteMic ?? name.localizedCaseInsensitiveContains(VibeHardwareIDs.micDeviceNameMarker)
    }
}

/// Resolve a specific microphone without ever falling back to the system input.
public enum VibeMicSelection {
    public static func preferred(in inputs: [AudioInputDeviceSummary], selectedUID: String?,
                                 serial: String?, productID: Int?) -> AudioInputDeviceSummary? {
        let candidates = inputs.filter(\.isVibeRemoteMic)
        if let selectedUID, let selected = candidates.first(where: { $0.uid == selectedUID }) { return selected }
        if let serial, !serial.isEmpty {
            let matches = candidates.filter { $0.uid.localizedCaseInsensitiveContains(serial) }
            if matches.count == 1 { return matches[0] }
        }
        if let productID {
            let matches = candidates.filter { $0.vibeProductID == productID }
            if matches.count == 1 { return matches[0] }
        }
        // Same-name devices with no distinguishing USB metadata need explicit selection.
        return candidates.count == 1 ? candidates.first : nil
    }

    public static func rms(samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var power: Float = 0
        for sample in samples { power += sample * sample }
        let rms = (power / Float(samples.count)).squareRoot()
        return rms.isFinite ? min(1, rms) : 0
    }
}

extension AudioInputDeviceSummary {
    public var vibeProductID: Int? {
        let fields = (modelUID + ":" + uid).lowercased().split { !$0.isHexDigit }
        for pid in [VibeHardwareIDs.wiredRemoteProductID, VibeHardwareIDs.dongle24GProductID] {
            if fields.contains(where: { $0 == String(pid, radix: 16) || $0 == String(pid) }) { return pid }
        }
        return nil
    }

    public var sourceLabel: String {
        switch vibeProductID {
        case VibeHardwareIDs.wiredRemoteProductID: return "Type-C"
        case VibeHardwareIDs.dongle24GProductID: return "2.4G"
        default: return "USB"
        }
    }
}

public enum DefaultMicGuardAction: Equatable, Sendable {
    case none
    case restore(targetUID: String, reason: String)
}

/// Pure state machine preventing macOS from hijacking the user's system default microphone
/// (e.g. MacBook Mic / AirPods) when Vibe Remote's zero-driver UAC 1.0 dongle is plugged in.
public struct DefaultMicGuardPolicy: Equatable, Sendable {
    public private(set) var preferredNonVibeUID: String?

    public init(preferredNonVibeUID: String? = nil) {
        self.preferredNonVibeUID = preferredNonVibeUID
    }

    public mutating func handleDefaultInputChanged(
        currentDefault: AudioInputDeviceSummary?,
        availableInputs: [AudioInputDeviceSummary],
        guardEnabled: Bool,
        meetingMicMode: Bool
    ) -> DefaultMicGuardAction {
        guard let currentDefault else { return .none }

        // User intentionally switched to (or already uses) a non-Vibe mic: remember it.
        if !currentDefault.isVibeRemoteMic {
            preferredNonVibeUID = currentDefault.uid
            return .none
        }

        // Current default became Vibe Remote Mic.
        guard guardEnabled, !meetingMicMode else {
            return .none
        }

        // Restore previously remembered non-Vibe mic if still present.
        if let preferred = preferredNonVibeUID,
           availableInputs.contains(where: { $0.uid == preferred && !$0.isVibeRemoteMic }) {
            return .restore(targetUID: preferred, reason: "已自动还原原系统默认麦，防止会议静音")
        }

        // Otherwise fall back to built-in / first available non-Vibe input.
        if let builtIn = availableInputs.first(where: { !$0.isVibeRemoteMic && ($0.name.localizedCaseInsensitiveContains("MacBook") || $0.name.localizedCaseInsensitiveContains("Built-in") || $0.name.localizedCaseInsensitiveContains("内建")) }) {
            preferredNonVibeUID = builtIn.uid
            return .restore(targetUID: builtIn.uid, reason: "已还原至内建麦克风")
        }

        if let fallback = availableInputs.first(where: { !$0.isVibeRemoteMic }) {
            preferredNonVibeUID = fallback.uid
            return .restore(targetUID: fallback.uid, reason: "已还原至其他系统麦克风")
        }

        return .none
    }
}
