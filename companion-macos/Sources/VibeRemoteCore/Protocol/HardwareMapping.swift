import Foundation

/// Firmware actions use USB keyboard usage codes, not macOS virtual key codes.
public struct HardwareAction: Codable, Equatable, Hashable, Sendable {
    public let kind: UInt8
    public let a: UInt8
    public let b: UInt8

    public init(_ kind: UInt8, _ a: UInt8, _ b: UInt8) {
        self.kind = kind
        self.a = a
        self.b = b
    }

    public static let inherit = HardwareAction(0, 0, 0)
    public var bytes: [UInt8] { [kind, a, b] }

    private static let keys: [String: UInt8] = {
        var keys: [String: UInt8] = [
            "↩": 40, "⎋": 41, "⌫": 42, "⇥": 43, "SPACE": 44, "-": 45, "=": 46,
            "[": 47, "]": 48, "\\": 49, ";": 51, "'": 52, "\u{60}": 53, ",": 54, ".": 55, "/": 56,
            "HOME": 74, "PAGEUP": 75, "DELETE": 76, "END": 77, "PAGEDOWN": 78,
            "→": 79, "←": 80, "↓": 81, "↑": 82
        ]
        for (i, key) in "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890".enumerated() {
            keys[String(key)] = UInt8(i + 4)
        }
        for i in 1...12 { keys["F\(i)"] = UInt8(57 + i) }
        return keys
    }()

    private static let modifiers: [(String, UInt8)] = [("⌃", 1), ("⇧", 2), ("⌥", 4), ("⌘", 8)]

    public static func shortcut(_ display: String) -> HardwareAction? {
        var key = display.uppercased().replacingOccurrences(of: " ", with: "")
        for (word, glyph) in [("CTRL+", "⌃"), ("SHIFT+", "⇧"), ("ALT+", "⌥"), ("OPTION+", "⌥"), ("CMD+", "⌘"), ("WIN+", "⌘")] {
            key = key.replacingOccurrences(of: word, with: glyph)
        }
        var mask: UInt8 = 0
        while let modifier = modifiers.first(where: { key.hasPrefix($0.0) }) {
            mask |= modifier.1
            key.removeFirst()
        }
        let aliases = ["ENTER":"↩", "RETURN":"↩", "ESC":"⎋", "TAB":"⇥", "BACKSPACE":"⌫",
                       "UP":"↑", "DOWN":"↓", "LEFT":"←", "RIGHT":"→"]
        guard let usage = keys[aliases[key] ?? key] else { return nil }
        return HardwareAction(1, mask, usage)
    }

    public static func encode(_ action: KeyAction, prompts: PromptMacroStore) -> HardwareAction? {
        if let raw = action.hardwareAction { return raw }
        if action.category == .disabled { return HardwareAction(5, 0, 0) }
        if let id = action.promptMacroID {
            guard let slot = prompts.macros.first(where: { $0.id == id })?.assignedSlot else { return nil }
            return HardwareAction(3, slot.wireMacroID, 0)
        }
        if let shortcut = action.shortcutDisplay, let parsed = Self.shortcut(shortcut) { return parsed }
        switch action.label {
        case "聚焦对话框", "聚焦输入框": return HardwareAction(3, 0, 1)
        case "切 Profile": return HardwareAction(3, 0, 3)
        case "音量 +": return HardwareAction(2, 233, 0)
        case "音量 -": return HardwareAction(2, 234, 0)
        case "播放 / 暂停": return HardwareAction(2, 205, 0)
        case "鼠标左键": return HardwareAction(4, 1, 1)
        case "鼠标右键": return HardwareAction(4, 2, 1)
        case "鼠标中键": return HardwareAction(4, 4, 1)
        case "左键双击": return HardwareAction(4, 1, 2)
        default: return nil
        }
    }

    public func keyAction(prompts: PromptMacroStore) -> KeyAction {
        var action: KeyAction
        switch kind {
        case 1:
            let prefix = Self.modifiers.filter { a & $0.1 != 0 }.map { $0.0 }.joined()
            let name = Self.keys.first { $0.value == b }?.key ?? "HID \(b)"
            action = KeyAction(label: prefix + name, shortcutDisplay: prefix + name)
        case 2:
            let usage = UInt16(a) | UInt16(b) << 8
            let names: [UInt16: String] = [233:"音量 +", 234:"音量 -", 205:"播放 / 暂停"]
            action = KeyAction(label: names[usage] ?? "媒体键 \(usage)", category: .mouse)
        case 3:
            if b == 0, let prompt = prompts.macro(forWireID: a) {
                action = KeyAction(label: "宏:\(prompt.shortLabel)", category: .promptMacro, promptMacroID: prompt.id)
            } else {
                let names: [UInt8: String] = [0:"伴侣宏 \(Int(a) + 1)", 1:"聚焦输入框", 2:"语音热键", 3:"切 Profile"]
                action = KeyAction(label: names[b] ?? "伴侣动作 \(b)", category: .system)
            }
        case 4:
            let names: [UInt8:String] = [1:b == 2 ? "左键双击" : "鼠标左键", 2:"鼠标右键", 4:"鼠标中键"]
            action = KeyAction(label: names[a] ?? "鼠标 \(a)", category: .mouse)
        case 5: action = .disabled
        case 6: action = KeyAction(label: "脱机宏 \(Int(a) + 1)", category: .promptMacro)
        default: action = KeyAction(label: "硬件动作 \(kind)", category: .system)
        }
        action.hardwareAction = self
        return action
    }
}

public enum HardwareConfigError: LocalizedError {
    case badResponse, disconnected, timedOut, sendFailed, rejected, mismatch
    case unsupported(String)

    public var errorDescription: String? {
        switch self {
        case .badResponse: return "设备响应格式错误"
        case .disconnected: return "设备连接已切换或断开"
        case .timedOut: return "设备应答超时"
        case .sendFailed: return "发送失败，请检查 USB 连接"
        case .rejected: return "硬件拒绝了配置"
        case .mismatch: return "配置回读不一致"
        case .unsupported(let name): return "硬件不支持「\(name)」"
        }
    }
}

public struct HardwareMappingPage: Sendable, Equatable {
    public let profile: UInt8
    public let layer: MappingLayer
    public let control: VibeControlID
    public var actions: [HardwareAction]

    public init(profile: UInt8, layer: MappingLayer, control: VibeControlID) {
        self.profile = profile
        self.layer = layer
        self.control = control
        self.actions = Array(repeating: .inherit, count: 3)
    }

    public var address: Data { Data([profile, UInt8(layer.rawValue), control.wireIndex]) }
    public var payload: Data { address + Data(actions.flatMap { $0.bytes }) }

    public static func decode(_ data: Data) throws -> Self {
        let bytes = [UInt8](data)
        guard bytes.count == 12, bytes[0] < 8,
              let layer = MappingLayer(rawValue: Int(bytes[1])),
              let control = VibeControlID.fromWireIndex(bytes[2]) else { throw HardwareConfigError.badResponse }
        var page = Self(profile: bytes[0], layer: layer, control: control)
        page.actions = stride(from: 3, to: 12, by: 3).map { HardwareAction(bytes[$0], bytes[$0 + 1], bytes[$0 + 2]) }
        return page
    }

    public var triggers: [TriggerKind] {
        switch control {
        case .dial: return [.ccw, .cw]
        case .nav: return [.single]
        case .sideLeft, .sideRight: return layer == .layer0Primary ? [.hold] : []
        default: return [.single, .double, .long]
        }
    }

    public static func all(profile: UInt8) -> [Self] {
        MappingLayer.allCases.flatMap { layer in
            VibeControlID.allCases.map { Self(profile: profile, layer: layer, control: $0) }
        }.filter { !$0.triggers.isEmpty }
    }

    /// Encode application overrides sparsely. A zero action falls through to the global layer.
    public mutating func apply(store: ButtonMappingStore, profileID: String, prompts: PromptMacroStore,
                               only changedKey: MappingKey? = nil) throws {
        let defaults = ButtonMappingStore.defaultGlobalBindings()
        for (slot, trigger) in triggers.enumerated() {
            let key = MappingKey(layer: layer, control: control, trigger: trigger)
            if let changedKey, changedKey != key { continue }
            let local = profile == 0 ? store.globalBindings[key] : store.profileOverrides[profileID]?[key]
            if let local, !(profile == 0 && local == defaults[key]) {
                guard let action = HardwareAction.encode(local, prompts: prompts) else {
                    throw HardwareConfigError.unsupported(local.label)
                }
                actions[slot] = action
            } else {
                actions[slot] = .inherit
            }
        }
    }

    public func read(into store: inout ButtonMappingStore, profileID: String, prompts: PromptMacroStore) {
        let defaults = ButtonMappingStore.defaultGlobalBindings()
        for (slot, trigger) in triggers.enumerated() {
            let key = MappingKey(layer: layer, control: control, trigger: trigger)
            let value = actions[slot] == .inherit ? nil : actions[slot].keyAction(prompts: prompts)
            if profile == 0 {
                store.globalBindings[key] = value ?? defaults[key]
            } else {
                store.profileOverrides[profileID, default: [:]][key] = value
            }
        }
    }
}
