import Foundation

public struct AudioInputDeviceSummary: Equatable, Identifiable, Sendable {
    public var uid: String
    public var name: String
    public var isVibeRemoteMic: Bool

    public var id: String { uid }

    public init(uid: String, name: String, isVibeRemoteMic: Bool? = nil) {
        self.uid = uid
        self.name = name
        self.isVibeRemoteMic = isVibeRemoteMic ?? name.localizedCaseInsensitiveContains(VibeHardwareIDs.micDeviceNameMarker)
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
