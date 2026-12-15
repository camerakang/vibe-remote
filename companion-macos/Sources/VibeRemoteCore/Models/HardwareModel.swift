import Foundation

/// All 14 mapped logical control slots covering the 16 switches + 2 rotary encoders on Vibe Remote PCB v5.3 / CAD v6.5.
public enum VibeControlID: String, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    // Left column (7 controls, top to bottom — zero wire crossing)
    case dial
    case nav
    case sideLeft
    case k1
    case k3
    case k5
    case k7

    // Right column (7 controls, top to bottom — zero wire crossing)
    case ok
    case sideRight
    case k2
    case wheel
    case k4
    case k6
    case k8

    public var id: String { rawValue }

    public static let leftColumn: [VibeControlID] = [.dial, .nav, .sideLeft, .k1, .k3, .k5, .k7]
    public static let rightColumn: [VibeControlID] = [.ok, .sideRight, .k2, .wheel, .k4, .k6, .k8]

    public var wireIndex: UInt8 {
        switch self {
        case .dial: return 0
        case .nav: return 1
        case .ok: return 2
        case .wheel: return 3
        case .sideLeft: return 4
        case .sideRight: return 5
        case .k1: return 6
        case .k2: return 7
        case .k3: return 8
        case .k4: return 9
        case .k5: return 10
        case .k6: return 11
        case .k7: return 12
        case .k8: return 13
        }
    }

    public static func fromWireIndex(_ idx: UInt8) -> VibeControlID? {
        allCases.first { $0.wireIndex == idx }
    }

    public var shortTag: String {
        switch self {
        case .dial: return "DIAL"
        case .nav: return "4向"
        case .ok: return "OK"
        case .wheel: return "滚轮"
        case .sideLeft: return "左侧"
        case .sideRight: return "右侧"
        case .k1: return "K1"
        case .k2: return "K2"
        case .k3: return "K3"
        case .k4: return "K4"
        case .k5: return "K5"
        case .k6: return "K6"
        case .k7: return "K7"
        case .k8: return "K8"
        }
    }

    public var displayName: String {
        switch self {
        case .dial: return "外圈旋钮"
        case .nav: return "四向导航"
        case .ok: return "中心确认"
        case .wheel: return "48齿滚轮"
        case .sideLeft: return "Fn 切层键"
        case .sideRight: return "语音侧键 PTT"
        case .k1: return "删除"
        case .k2: return "Esc / 打断"
        case .k3: return "Tab / 模式"
        case .k4: return "命令 / 聚焦"
        case .k5: return "切软件"
        case .k6: return "刷新 / 切页"
        case .k7: return "粘贴 / 复制"
        case .k8: return "新建 / 宏"
        }
    }

    /// Keycap laser-engraved glyph on CAD v6.5 matte black caps (35% light gray RAL 7040).
    public var keycapGlyph: String? {
        switch self {
        case .k1: return "⌫"
        case .k2: return "⎋"
        case .k3: return "⇥"
        case .k4: return "⌘"
        case .k5: return "⧉"
        case .k6: return "↻"
        case .k7: return "⌘V"
        case .k8: return "+"
        default: return nil
        }
    }

    /// Physical mirror partner when Left-Hand Mirror Mode is enabled.
    public var mirroredPartner: VibeControlID {
        switch self {
        case .sideLeft: return .sideRight
        case .sideRight: return .sideLeft
        case .k1: return .k2
        case .k2: return .k1
        case .k3: return .k4
        case .k4: return .k3
        case .k5: return .k6
        case .k6: return .k5
        case .k7: return .k8
        case .k8: return .k7
        case .dial, .nav, .ok, .wheel: return self
        }
    }

    public var supportedTriggers: [TriggerKind] {
        switch self {
        case .dial: return [.ccw, .cw]
        case .nav: return [.single, .long]
        case .wheel: return [.scroll, .single, .double, .long]
        case .sideLeft, .sideRight: return [.hold, .dualSideHold]
        default: return [.single, .double, .long]
        }
    }
}

public enum MappingLayer: Int, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case layer0Primary = 0
    case layer1Fn = 1

    public var id: Int { rawValue }
    public var displayTitle: String {
        switch self {
        case .layer0Primary: return "Layer 0 · 主力层"
        case .layer1Fn: return "Layer 1 · 按住 Fn"
        }
    }
}

public enum TriggerKind: String, CaseIterable, Identifiable, Codable, Sendable, Hashable {
    case single
    case double
    case long
    case ccw
    case cw
    case scroll
    case hold
    case dualSideHold

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .single: return "单击"
        case .double: return "双击"
        case .long: return "长按"
        case .ccw: return "逆时针"
        case .cw: return "顺时针"
        case .scroll: return "滑动"
        case .hold: return "按住"
        case .dualSideHold: return "双侧2s"
        }
    }
}

public enum ConnectionMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case wireless24G = "2.4G"
    case wiredUSBC = "USB-C"
    case bluetoothLE = "BLE"
    case disconnected = "Offline"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wireless24G: return "2.4G 接收器"
        case .wiredUSBC: return "Type-C 有线"
        case .bluetoothLE: return "BLE 备用"
        case .disconnected: return "未连接"
        }
    }

    public var supportsNativeUSBMic: Bool {
        self == .wireless24G || self == .wiredUSBC
    }

    public var wireCode: UInt8 {
        switch self {
        case .wiredUSBC: return 0
        case .wireless24G: return 1
        case .bluetoothLE: return 2
        case .disconnected: return 0xFF
        }
    }

    public static func fromWireCode(_ code: UInt8) -> ConnectionMode {
        switch code {
        case 0: return .wiredUSBC
        case 1: return .wireless24G
        case 2: return .bluetoothLE
        default: return .disconnected
        }
    }
}

public enum Handedness: String, CaseIterable, Identifiable, Codable, Sendable {
    case rightDefault
    case leftMirrored

    public var id: String { rawValue }

    public var shortLabel: String {
        switch self {
        case .rightDefault: return "右手"
        case .leftMirrored: return "左手镜像"
        }
    }

    public var fullLabel: String {
        switch self {
        case .rightDefault: return "右手默认"
        case .leftMirrored: return "左手镜像"
        }
    }

    public var voiceControl: VibeControlID {
        self == .rightDefault ? .sideRight : .sideLeft
    }

    public var fnControl: VibeControlID {
        self == .rightDefault ? .sideLeft : .sideRight
    }
}

public enum PTTTriggerMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case pushToTalk
    case smartToggle
    case handsFreeTap

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pushToTalk: return "按住说话"
        case .smartToggle: return "智能切换"
        case .handsFreeTap: return "点按免提"
        }
    }

    public var wireCode: UInt8 {
        switch self {
        case .pushToTalk: return 0
        case .smartToggle: return 1
        case .handsFreeTap: return 2
        }
    }

    public static func fromWireCode(_ code: UInt8) -> PTTTriggerMode {
        switch code {
        case 1: return .smartToggle
        case 2: return .handsFreeTap
        default: return .pushToTalk
        }
    }
}

public enum HapticLevel: Int, CaseIterable, Identifiable, Codable, Sendable {
    case off = 0
    case gentle = 1
    case standard = 2
    case crisp = 3

    public var id: Int { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "关"
        case .gentle: return "轻柔"
        case .standard: return "标准"
        case .crisp: return "清晰"
        }
    }

    public var wireCode: UInt8 { UInt8(rawValue) }

    public static func fromWireCode(_ code: UInt8) -> HapticLevel {
        HapticLevel(rawValue: Int(code)) ?? .standard
    }
}

public enum VoiceState: UInt8, Sendable, Equatable {
    case idle = 0
    case preWarm = 1
    case streaming = 2
    case handsFreeLock = 3
    case tailHold = 4

    public var wireCode: UInt8 { rawValue }

    public static func fromWireCode(_ code: UInt8) -> VoiceState {
        VoiceState(rawValue: code) ?? .idle
    }

    /// Aligned 1:1 with firmware `PTTStateMachine::isStreamingAudio()`:
    /// `.tailHold` keeps audio open for 150ms after release so final words are never clipped.
    public var isActive: Bool {
        self != .idle
    }
}
