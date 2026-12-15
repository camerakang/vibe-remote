import Foundation

public enum ActionCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case shortcut
    case navigation
    case promptMacro
    case system
    case mouse
    case disabled

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .shortcut: return "快捷键"
        case .navigation: return "导航与滚轮"
        case .promptMacro: return "Prompt 宏"
        case .system: return "伴侣动作"
        case .mouse: return "鼠标与媒体"
        case .disabled: return "未设置"
        }
    }
}

public struct KeyAction: Equatable, Codable, Sendable, Hashable {
    public var label: String
    public var category: ActionCategory
    public var shortcutDisplay: String?
    public var keyCode: UInt16?
    public var modifierRawFlags: UInt64
    public var promptMacroID: String?
    /// Preserves actions read from firmware even if their display labels change.
    public var hardwareAction: HardwareAction?

    public init(
        label: String,
        category: ActionCategory = .shortcut,
        shortcutDisplay: String? = nil,
        keyCode: UInt16? = nil,
        modifierRawFlags: UInt64 = 0,
        promptMacroID: String? = nil,
        hardwareAction: HardwareAction? = nil
    ) {
        self.label = label
        self.category = category
        self.shortcutDisplay = shortcutDisplay
        self.keyCode = keyCode
        self.modifierRawFlags = modifierRawFlags
        self.promptMacroID = promptMacroID
        self.hardwareAction = hardwareAction
    }

    public static let disabled = KeyAction(label: "未设置", category: .disabled)

    public static let commonPresets: [KeyAction] = [
        KeyAction(label: "Enter 发送", category: .shortcut, shortcutDisplay: "↩", keyCode: 36),
        KeyAction(label: "⇧Enter 换行", category: .shortcut, shortcutDisplay: "⇧↩", keyCode: 36),
        KeyAction(label: "Esc 打断 AI", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
        KeyAction(label: "Backspace", category: .shortcut, shortcutDisplay: "⌫", keyCode: 51),
        KeyAction(label: "清空整段", category: .shortcut, shortcutDisplay: "⌘A ⌫"),
        KeyAction(label: "⌘Z 撤销", category: .shortcut, shortcutDisplay: "⌘Z"),
        KeyAction(label: "⌘⇧Z 重做", category: .shortcut, shortcutDisplay: "⌘⇧Z"),
        KeyAction(label: "Tab", category: .shortcut, shortcutDisplay: "⇥", keyCode: 48),
        KeyAction(label: "切 Plan 模式", category: .shortcut, shortcutDisplay: "⇧⇥", keyCode: 48),
        KeyAction(label: "⌘K 面板", category: .shortcut, shortcutDisplay: "⌘K"),
        KeyAction(label: "⌘P 搜文件", category: .shortcut, shortcutDisplay: "⌘P"),
        KeyAction(label: "⌘N 新线程", category: .shortcut, shortcutDisplay: "⌘N"),
        KeyAction(label: "⌘Tab 秒切", category: .shortcut, shortcutDisplay: "⌘⇥"),
        KeyAction(label: "⌘V 粘贴", category: .shortcut, shortcutDisplay: "⌘V"),
        KeyAction(label: "⌘C 复制", category: .shortcut, shortcutDisplay: "⌘C"),
        KeyAction(label: "⌘X 剪切", category: .shortcut, shortcutDisplay: "⌘X"),
        KeyAction(label: "⌘R 刷新", category: .shortcut, shortcutDisplay: "⌘R"),
        KeyAction(label: "⌘⇧R 强刷", category: .shortcut, shortcutDisplay: "⌘⇧R"),
        KeyAction(label: "⌘W 关标签", category: .shortcut, shortcutDisplay: "⌘W"),
        KeyAction(label: "⌘T 新标签", category: .shortcut, shortcutDisplay: "⌘T"),
        KeyAction(label: "Ctrl+C 强杀", category: .shortcut, shortcutDisplay: "⌃C"),
        KeyAction(label: "⌃Space 输入法", category: .shortcut, shortcutDisplay: "⌃Space"),
        KeyAction(label: "⌘⇧4 截图", category: .shortcut, shortcutDisplay: "⌘⇧4"),
        KeyAction(label: "聚焦对话框", category: .system),
        KeyAction(label: "切 Profile", category: .system),
        KeyAction(label: "查电量 LED", category: .system),
        KeyAction(label: "会议常开麦", category: .system),
        KeyAction(label: "平滑滚 Diff", category: .navigation),
        KeyAction(label: "切滚动倍率", category: .navigation),
        KeyAction(label: "跳至底部", category: .navigation, shortcutDisplay: "⌘↓"),
        KeyAction(label: "跳至顶部", category: .navigation, shortcutDisplay: "⌘↑"),
        KeyAction(label: "页面缩放", category: .navigation, shortcutDisplay: "⌘+/-"),
        KeyAction(label: "鼠标左键", category: .mouse),
        KeyAction(label: "鼠标右键", category: .mouse),
        KeyAction(label: "音量 +", category: .mouse),
        KeyAction(label: "音量 -", category: .mouse),
        KeyAction(label: "播放 / 暂停", category: .mouse),
        KeyAction.disabled,
    ]
}

public struct MappingKey: Hashable, Codable, Sendable {
    public var layer: MappingLayer
    public var control: VibeControlID
    public var trigger: TriggerKind

    public init(layer: MappingLayer, control: VibeControlID, trigger: TriggerKind) {
        self.layer = layer
        self.control = control
        self.trigger = trigger
    }
}

public struct AppProfileDescriptor: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var hardwareProfileIndex: UInt8
    public var name: String
    public var bundleIdentifiers: [String]
    public var description: String

    public init(
        id: String,
        hardwareProfileIndex: UInt8,
        name: String,
        bundleIdentifiers: [String],
        description: String
    ) {
        self.id = id
        self.hardwareProfileIndex = hardwareProfileIndex
        self.name = name
        self.bundleIdentifiers = bundleIdentifiers
        self.description = description
    }

    public static let builtIn: [AppProfileDescriptor] = [
        AppProfileDescriptor(
            id: "global",
            hardwareProfileIndex: 0,
            name: "全局默认（硬件基线）",
            bundleIdentifiers: [],
            description: "未单独覆写时的默认键位，直接写入遥控器 NVS。"
        ),
        AppProfileDescriptor(
            id: "t3code",
            hardwareProfileIndex: 1,
            name: "T3 Code",
            bundleIdentifiers: ["com.t3.code", "dev.t3.code", "com.ping.t3code"],
            description: "自动切至 T3 Code 键位层，开口前聚焦线程 Composer 输入框。"
        ),
        AppProfileDescriptor(
            id: "cursor",
            hardwareProfileIndex: 2,
            name: "Cursor",
            bundleIdentifiers: ["com.todesktop.230313mzl4w4u92"],
            description: "切 Tab 旋钮 + 优先聚焦 Agent Chat / Composer。"
        ),
        AppProfileDescriptor(
            id: "claude",
            hardwareProfileIndex: 3,
            name: "Claude Code / Desktop",
            bundleIdentifiers: ["com.anthropic.claudefordesktop"],
            description: "自动聚焦当前对话或项目输入框。"
        ),
        AppProfileDescriptor(
            id: "terminal",
            hardwareProfileIndex: 4,
            name: "终端（Ghostty / iTerm2）",
            bundleIdentifiers: ["com.mitchellh.ghostty", "com.googlecode.iterm2", "com.apple.Terminal", "dev.warp.Warp-Stable"],
            description: "K2 长按 Ctrl+C 强杀，滚轮切精细逐行滚动。"
        ),
        AppProfileDescriptor(
            id: "chrome",
            hardwareProfileIndex: 5,
            name: "Chrome / Safari",
            bundleIdentifiers: ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser"],
            description: "旋钮切标签页，K6 刷新预览、K2 关闭标签。"
        ),
    ]
}

/// Persisted mapping table storing global defaults + per-app overrides.
public struct ButtonMappingStore: Equatable, Codable, Sendable {
    public var globalBindings: [MappingKey: KeyAction]
    /// Keyed by profileID ("t3code", "cursor", ...). Only overrides differing from global live here.
    public var profileOverrides: [String: [MappingKey: KeyAction]]

    public init(
        globalBindings: [MappingKey: KeyAction] = ButtonMappingStore.defaultGlobalBindings(),
        profileOverrides: [String: [MappingKey: KeyAction]] = ButtonMappingStore.defaultProfileOverrides()
    ) {
        self.globalBindings = globalBindings
        self.profileOverrides = profileOverrides
    }

    /// Resolves the logical control ID after applying Left-Hand Mirror transform.
    public static func logicalControl(for physical: VibeControlID, handedness: Handedness) -> VibeControlID {
        handedness == .leftMirrored ? physical.mirroredPartner : physical
    }

    public func action(
        profileID: String,
        layer: MappingLayer,
        physicalControl: VibeControlID,
        trigger: TriggerKind,
        handedness: Handedness
    ) -> KeyAction {
        let logical = Self.logicalControl(for: physicalControl, handedness: handedness)
        let key = MappingKey(layer: layer, control: logical, trigger: trigger)
        if profileID != "global", let override = profileOverrides[profileID]?[key] {
            return override
        }
        return globalBindings[key] ?? .disabled
    }

    public func isOverridden(
        profileID: String,
        layer: MappingLayer,
        physicalControl: VibeControlID,
        trigger: TriggerKind,
        handedness: Handedness
    ) -> Bool {
        guard profileID != "global" else { return false }
        let logical = Self.logicalControl(for: physicalControl, handedness: handedness)
        let key = MappingKey(layer: layer, control: logical, trigger: trigger)
        return profileOverrides[profileID]?[key] != nil
    }

    public mutating func setAction(
        _ action: KeyAction,
        profileID: String,
        layer: MappingLayer,
        physicalControl: VibeControlID,
        trigger: TriggerKind,
        handedness: Handedness
    ) {
        let logical = Self.logicalControl(for: physicalControl, handedness: handedness)
        let key = MappingKey(layer: layer, control: logical, trigger: trigger)
        if profileID == "global" {
            globalBindings[key] = action
            // Prune any per-app override that now equals the updated global binding.
            for pid in profileOverrides.keys {
                if profileOverrides[pid]?[key] == action {
                    profileOverrides[pid]?.removeValue(forKey: key)
                }
            }
        } else {
            var map = profileOverrides[profileID] ?? [:]
            if globalBindings[key] == action {
                map.removeValue(forKey: key)
            } else {
                map[key] = action
            }
            profileOverrides[profileID] = map
        }
    }

    public mutating func resetProfile(_ profileID: String) {
        if profileID == "global" {
            globalBindings = Self.defaultGlobalBindings()
        } else {
            profileOverrides[profileID] = Self.defaultProfileOverrides()[profileID] ?? [:]
        }
    }

    public mutating func clearOverride(
        profileID: String,
        layer: MappingLayer,
        physicalControl: VibeControlID,
        trigger: TriggerKind,
        handedness: Handedness
    ) {
        guard profileID != "global" else { return }
        let logical = Self.logicalControl(for: physicalControl, handedness: handedness)
        let key = MappingKey(layer: layer, control: logical, trigger: trigger)
        profileOverrides[profileID]?.removeValue(forKey: key)
    }

    // MARK: - Default Bindings aligned 1:1 with docs/INTERACTION_SPEC.md v1.7

    public static func defaultGlobalBindings() -> [MappingKey: KeyAction] {
        var m: [MappingKey: KeyAction] = [:]
        func put(_ l: MappingLayer, _ c: VibeControlID, _ t: TriggerKind, _ label: String, _ cat: ActionCategory = .shortcut, _ disp: String? = nil, macro: String? = nil) {
            m[MappingKey(layer: l, control: c, trigger: t)] = KeyAction(label: label, category: cat, shortcutDisplay: disp, promptMacroID: macro)
        }

        // Layer 0 (Right-hand canonical logical slots)
        put(.layer0Primary, .dial, .ccw, "上一项", .navigation, "⌥↑")
        put(.layer0Primary, .dial, .cw, "下一项", .navigation, "⌥↓")
        put(.layer0Primary, .nav, .single, "方向键", .navigation)
        put(.layer0Primary, .nav, .long, "连发 70ms", .navigation)
        put(.layer0Primary, .sideRight, .hold, "语音 PTT", .system)
        put(.layer0Primary, .sideLeft, .hold, "切 Layer 1", .system)
        put(.layer0Primary, .sideLeft, .dualSideHold, "锁机防误触", .system)
        put(.layer0Primary, .ok, .single, "Enter 发送", .shortcut, "↩")
        put(.layer0Primary, .ok, .double, "Space", .shortcut, "Space")
        put(.layer0Primary, .ok, .long, "⇧Enter 换行", .shortcut, "⇧↩")
        put(.layer0Primary, .wheel, .scroll, "垂直平滑滚", .navigation)
        put(.layer0Primary, .wheel, .single, "切滚动倍率", .navigation)
        put(.layer0Primary, .wheel, .long, "跳至底部", .navigation, "⌘↓")

        put(.layer0Primary, .k1, .single, "Backspace", .shortcut, "⌫")
        put(.layer0Primary, .k1, .double, "⌘Z 撤销", .shortcut, "⌘Z")
        put(.layer0Primary, .k1, .long, "清空整段", .shortcut, "⌘A ⌫")

        put(.layer0Primary, .k2, .single, "Esc", .shortcut, "⎋")
        put(.layer0Primary, .k2, .double, "未设置", .disabled)
        put(.layer0Primary, .k2, .long, "Ctrl+C", .shortcut, "⌃C")

        put(.layer0Primary, .k3, .single, "Tab", .shortcut, "⇥")
        put(.layer0Primary, .k3, .double, "未设置", .disabled)
        put(.layer0Primary, .k3, .long, "Shift+Tab", .shortcut, "⇧⇥")

        put(.layer0Primary, .k4, .single, "⌘K 面板", .shortcut, "⌘K")
        put(.layer0Primary, .k4, .double, "⌘P 搜文件", .shortcut, "⌘P")
        put(.layer0Primary, .k4, .long, "聚焦输入框", .system)

        put(.layer0Primary, .k5, .single, "⌘Tab 秒切", .shortcut, "⌘⇥")
        put(.layer0Primary, .k5, .double, "调度中心", .shortcut, "⌃↑")
        put(.layer0Primary, .k5, .long, "保持应用栏", .system)

        put(.layer0Primary, .k6, .single, "⌘R 刷新", .shortcut, "⌘R")
        put(.layer0Primary, .k6, .double, "⌃Tab 切页", .shortcut, "⌃⇥")
        put(.layer0Primary, .k6, .long, "⌘⇧R 强刷", .shortcut, "⌘⇧R")

        put(.layer0Primary, .k7, .single, "⌘V 粘贴", .shortcut, "⌘V")
        put(.layer0Primary, .k7, .double, "⌘X 剪切", .shortcut, "⌘X")
        put(.layer0Primary, .k7, .long, "⌘C 复制", .shortcut, "⌘C")

        put(.layer0Primary, .k8, .single, "⌘N 新建", .shortcut, "⌘N")
        put(.layer0Primary, .k8, .double, "切 Profile", .system)
        put(.layer0Primary, .k8, .long, "宏:继续执行", .promptMacro, nil, macro: "continue")

        // Layer 1 (Fn held)
        put(.layer1Fn, .dial, .ccw, "音量 -", .mouse)
        put(.layer1Fn, .dial, .cw, "音量 +", .mouse)
        put(.layer1Fn, .nav, .single, "鼠标平滑移", .mouse)
        put(.layer1Fn, .nav, .long, "加速光标", .mouse)
        put(.layer1Fn, .sideLeft, .hold, "Layer 1 激活", .system)
        put(.layer1Fn, .sideLeft, .dualSideHold, "锁机防误触", .system)
        put(.layer1Fn, .ok, .single, "鼠标左键", .mouse)
        put(.layer1Fn, .ok, .double, "左键双击", .mouse)
        put(.layer1Fn, .ok, .long, "左键拖拽", .mouse)
        put(.layer1Fn, .wheel, .scroll, "页面缩放", .navigation, "⌘+/-")
        put(.layer1Fn, .wheel, .single, "⌘0 还原", .shortcut, "⌘0")
        put(.layer1Fn, .wheel, .long, "鼠标中键", .mouse)

        put(.layer1Fn, .k1, .single, "⌘⇧Z 重做", .shortcut, "⌘⇧Z")
        put(.layer1Fn, .k2, .single, "鼠标右键", .mouse)
        put(.layer1Fn, .k2, .double, "⌘W 关闭", .shortcut, "⌘W")
        put(.layer1Fn, .k3, .single, "⌘⇧4 截图", .shortcut, "⌘⇧4")
        put(.layer1Fn, .k3, .long, "宏:先给计划", .promptMacro, nil, macro: "plan")
        put(.layer1Fn, .k4, .single, "⌃Space 输入法", .shortcut, "⌃Space")
        put(.layer1Fn, .k4, .long, "宏:跑测试", .promptMacro, nil, macro: "tests")
        put(.layer1Fn, .k5, .single, "⌘[ 后退", .shortcut, "⌘[")
        put(.layer1Fn, .k6, .single, "⌘] 前进", .shortcut, "⌘]")
        put(.layer1Fn, .k6, .long, "宏:查边界", .promptMacro, nil, macro: "edge")
        put(.layer1Fn, .k7, .single, "播放 / 暂停", .mouse)
        put(.layer1Fn, .k7, .long, "宏:总结改动", .promptMacro, nil, macro: "summary")
        put(.layer1Fn, .k8, .single, "查电量 LED", .system)
        put(.layer1Fn, .k8, .double, "会议常开麦", .system)

        return m
    }

    public static func defaultProfileOverrides() -> [String: [MappingKey: KeyAction]] {
        var result: [String: [MappingKey: KeyAction]] = [:]

        // T3 Code overrides
        result["t3code"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一线程", category: .navigation, shortcutDisplay: "⌥↑"),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一线程", category: .navigation, shortcutDisplay: "⌥↓"),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .scroll): KeyAction(label: "平滑滚 Diff", category: .navigation),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "Esc 打断 AI", category: .shortcut, shortcutDisplay: "⎋"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "切 Plan 模式", category: .shortcut, shortcutDisplay: "⇧⇥"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "聚焦对话框", category: .system),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘N 新线程", category: .shortcut, shortcutDisplay: "⌘N"),
        ]

        // Cursor overrides
        result["cursor"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "切 Tab 左", category: .navigation, shortcutDisplay: "⌘⇧["),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "切 Tab 右", category: .navigation, shortcutDisplay: "⌘⇧]"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "切 Agent 模式", category: .shortcut, shortcutDisplay: "⇧⇥"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘L 唤 Chat", category: .shortcut, shortcutDisplay: "⌘L"),
        ]

        // Chrome overrides
        result["chrome"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一标签", category: .navigation, shortcutDisplay: "⌥⌘←"),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一标签", category: .navigation, shortcutDisplay: "⌥⌘→"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "⌘W 关标签", category: .shortcut, shortcutDisplay: "⌘W"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘T 新标签", category: .shortcut, shortcutDisplay: "⌘T"),
        ]

        return result
    }
}
