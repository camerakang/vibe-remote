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

    public init(
        label: String,
        category: ActionCategory = .shortcut,
        shortcutDisplay: String? = nil,
        keyCode: UInt16? = nil,
        modifierRawFlags: UInt64 = 0,
        promptMacroID: String? = nil
    ) {
        self.label = label
        self.category = category
        self.shortcutDisplay = shortcutDisplay
        self.keyCode = keyCode
        self.modifierRawFlags = modifierRawFlags
        self.promptMacroID = promptMacroID
    }

    public static let disabled = KeyAction(label: "未设置", category: .disabled)

    public static let commonPresets: [KeyAction] = [
        // 常用发送与编辑
        KeyAction(label: "Enter 发送", category: .shortcut, shortcutDisplay: "↩", keyCode: 36),
        KeyAction(label: "⇧Enter 换行", category: .shortcut, shortcutDisplay: "⇧↩", keyCode: 36),
        KeyAction(label: "⌘↩ 队列/插话", category: .shortcut, shortcutDisplay: "⌘↩", keyCode: 36),
        KeyAction(label: "⌘⇧↩ 发首条队列", category: .shortcut, shortcutDisplay: "⌘⇧↩", keyCode: 36),
        KeyAction(label: "⌘⌥↩ 发送并新线程", category: .shortcut, shortcutDisplay: "⌘⌥↩", keyCode: 36),
        KeyAction(label: "⌥↑ 改上条队列", category: .shortcut, shortcutDisplay: "⌥↑", keyCode: 126),
        KeyAction(label: "⌘S 暂存草稿", category: .shortcut, shortcutDisplay: "⌘S", keyCode: 1),
        KeyAction(label: "⌘⇧D T3 听写", category: .shortcut, shortcutDisplay: "⌘⇧D", keyCode: 2),
        KeyAction(label: "Esc 打断 AI", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
        KeyAction(label: "Backspace", category: .shortcut, shortcutDisplay: "⌫", keyCode: 51),
        KeyAction(label: "清空整段", category: .shortcut, shortcutDisplay: "⌘A ⌫"),
        KeyAction(label: "⌘Z 撤销", category: .shortcut, shortcutDisplay: "⌘Z"),
        KeyAction(label: "⌘⇧Z 重做", category: .shortcut, shortcutDisplay: "⌘⇧Z"),
        KeyAction(label: "Tab", category: .shortcut, shortcutDisplay: "⇥", keyCode: 48),
        KeyAction(label: "切 Plan 模式", category: .shortcut, shortcutDisplay: "⇧⇥", keyCode: 48),

        // T3 Code 面板与导航
        KeyAction(label: "⌘K 命令面板", category: .shortcut, shortcutDisplay: "⌘K"),
        KeyAction(label: "⌘P 搜文件", category: .shortcut, shortcutDisplay: "⌘P"),
        KeyAction(label: "⌘⇧F 搜项目", category: .shortcut, shortcutDisplay: "⌘⇧F"),
        KeyAction(label: "⌘F 线程内查找", category: .shortcut, shortcutDisplay: "⌘F"),
        KeyAction(label: "⌘B 侧边栏", category: .shortcut, shortcutDisplay: "⌘B"),
        KeyAction(label: "⌘⌥B 右侧栏", category: .shortcut, shortcutDisplay: "⌘⌥B"),
        KeyAction(label: "⌘J 开关终端", category: .shortcut, shortcutDisplay: "⌘J"),
        KeyAction(label: "⌘D Diff 面板", category: .shortcut, shortcutDisplay: "⌘D"),
        KeyAction(label: "⌘[ 后退", category: .shortcut, shortcutDisplay: "⌘["),
        KeyAction(label: "⌘] 前进", category: .shortcut, shortcutDisplay: "⌘]"),
        KeyAction(label: "⌘F6 下一区域", category: .navigation, shortcutDisplay: "⌘F6"),
        KeyAction(label: "⌘⇧F6 上一区域", category: .navigation, shortcutDisplay: "⌘⇧F6"),

        // T3 Code 线程管理
        KeyAction(label: "⌘⇧O 新线程", category: .shortcut, shortcutDisplay: "⌘⇧O"),
        KeyAction(label: "⌘⌥N 无项目线程", category: .shortcut, shortcutDisplay: "⌘⌥N"),
        KeyAction(label: "上一线程", category: .navigation, shortcutDisplay: "⌘⇧["),
        KeyAction(label: "下一线程", category: .navigation, shortcutDisplay: "⌘⇧]"),
        KeyAction(label: "⌘⇧P 置顶线程", category: .shortcut, shortcutDisplay: "⌘⇧P"),
        KeyAction(label: "⌘⇧S 完结线程", category: .shortcut, shortcutDisplay: "⌘⇧S"),
        KeyAction(label: "⌘⇧B 线程详情", category: .shortcut, shortcutDisplay: "⌘⇧B"),
        KeyAction(label: "⌘⇧C 复制 PR 链接", category: .shortcut, shortcutDisplay: "⌘⇧C"),
        KeyAction(label: "⌘⇧K 复制 PR 号", category: .shortcut, shortcutDisplay: "⌘⇧K"),
        KeyAction(label: "⌘O 编辑器打开", category: .shortcut, shortcutDisplay: "⌘O"),

        // T3 Code 模型 / 权限 / 工作区选择器
        KeyAction(label: "⌘⇧M 选模型", category: .shortcut, shortcutDisplay: "⌘⇧M"),
        KeyAction(label: "⌘⇧E 推理强度", category: .shortcut, shortcutDisplay: "⌘⇧E"),
        KeyAction(label: "⌘⇧A 权限模式", category: .shortcut, shortcutDisplay: "⌘⇧A"),
        KeyAction(label: "⌘⇧G 选分支", category: .shortcut, shortcutDisplay: "⌘⇧G"),
        KeyAction(label: "⌘⇧X 选工作区", category: .shortcut, shortcutDisplay: "⌘⇧X"),
        KeyAction(label: "⌘⇧L 复用 Worktree", category: .shortcut, shortcutDisplay: "⌘⇧L"),
        KeyAction(label: "⌘⇧H 选主机", category: .shortcut, shortcutDisplay: "⌘⇧H"),
        KeyAction(label: "⌘⇧↑ 上一 Provider", category: .navigation, shortcutDisplay: "⌘⇧↑"),
        KeyAction(label: "⌘⇧↓ 下一 Provider", category: .navigation, shortcutDisplay: "⌘⇧↓"),

        // T3 Code 预览窗格 & 通用系统快捷键
        KeyAction(label: "⌘⇧J 开关预览", category: .shortcut, shortcutDisplay: "⌘⇧J"),
        KeyAction(label: "⌘R 刷新预览", category: .shortcut, shortcutDisplay: "⌘R"),
        KeyAction(label: "⌘L 聚焦预览地址", category: .shortcut, shortcutDisplay: "⌘L"),
        KeyAction(label: "⌘0 还原缩放", category: .shortcut, shortcutDisplay: "⌘0"),
        KeyAction(label: "⌘N 新建", category: .shortcut, shortcutDisplay: "⌘N"),
        KeyAction(label: "⌘Tab 秒切", category: .shortcut, shortcutDisplay: "⌘⇥"),
        KeyAction(label: "⌘V 粘贴", category: .shortcut, shortcutDisplay: "⌘V"),
        KeyAction(label: "⌘C 复制", category: .shortcut, shortcutDisplay: "⌘C"),
        KeyAction(label: "⌘X 剪切", category: .shortcut, shortcutDisplay: "⌘X"),
        KeyAction(label: "⌘⇧R 强刷", category: .shortcut, shortcutDisplay: "⌘⇧R"),
        KeyAction(label: "⌘W 关标签", category: .shortcut, shortcutDisplay: "⌘W"),
        KeyAction(label: "⌘T 新标签", category: .shortcut, shortcutDisplay: "⌘T"),
        KeyAction(label: "Ctrl+C 强杀", category: .shortcut, shortcutDisplay: "⌃C"),
        KeyAction(label: "⌃Space 输入法", category: .shortcut, shortcutDisplay: "⌃Space"),
        KeyAction(label: "⌘⇧4 截图", category: .shortcut, shortcutDisplay: "⌘⇧4"),

        // 常用 IDE / 终端 / 浏览器 / 微信快捷键
        KeyAction(label: "⌘⇧P 命令面板", category: .shortcut, shortcutDisplay: "⌘⇧P"),
        KeyAction(label: "⌘L 唤 Chat / 地址栏", category: .shortcut, shortcutDisplay: "⌘L"),
        KeyAction(label: "⌘I 唤 Composer", category: .shortcut, shortcutDisplay: "⌘I"),
        KeyAction(label: "⌘. 快速修复", category: .shortcut, shortcutDisplay: "⌘."),
        KeyAction(label: "⌘/ 注释行", category: .shortcut, shortcutDisplay: "⌘/"),
        KeyAction(label: "⌘\\ 分屏 / 侧栏", category: .shortcut, shortcutDisplay: "⌘\\"),
        KeyAction(label: "⌃` 开关终端", category: .shortcut, shortcutDisplay: "⌃`"),
        KeyAction(label: "⌃R 搜历史命令", category: .shortcut, shortcutDisplay: "⌃R"),
        KeyAction(label: "⌃U 清空整行", category: .shortcut, shortcutDisplay: "⌃U"),
        KeyAction(label: "⌃W 删前词", category: .shortcut, shortcutDisplay: "⌃W"),
        KeyAction(label: "⌘⇧T 恢复关页", category: .shortcut, shortcutDisplay: "⌘⇧T"),
        KeyAction(label: "⌘⌥I 开发者工具", category: .shortcut, shortcutDisplay: "⌘⌥I"),
        KeyAction(label: "⌃⌘A 微信截图", category: .shortcut, shortcutDisplay: "⌃⌘A"),
        KeyAction(label: "⌃↩ 微信换行", category: .shortcut, shortcutDisplay: "⌃↩"),

        // 伴侣与滚轮/鼠标动作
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
            bundleIdentifiers: ["com.t3.code", "dev.t3.code", "com.ping.t3code", "com.t3tools.t3code", "codes.t3.desktop"],
            description: "完整内置 T3 Code macOS 默认快捷键（线程切换、Diff/终端/预览、模型/强度/权限选择、队列发送）。"
        ),
        AppProfileDescriptor(
            id: "cursor",
            hardwareProfileIndex: 2,
            name: "Cursor / VS Code",
            bundleIdentifiers: ["com.todesktop.230313mzl4w4u92", "com.microsoft.VSCode"],
            description: "内置 Cursor/VS Code 快捷键：旋钮切 Tab、⌘I Composer、⌘L Chat、⌘K 内联编辑、⌃` 终端与快速修复。"
        ),
        AppProfileDescriptor(
            id: "claude",
            hardwareProfileIndex: 3,
            name: "Claude Code / Desktop",
            bundleIdentifiers: ["com.anthropic.claudefordesktop"],
            description: "内置 Claude 快捷键：旋钮切对话、⌘N 新对话、⌘\\ 侧栏、⌥Space 快捷浮窗与 ⌘⇧C 复制回复。"
        ),
        AppProfileDescriptor(
            id: "terminal",
            hardwareProfileIndex: 4,
            name: "终端（Ghostty / iTerm2）",
            bundleIdentifiers: ["com.mitchellh.ghostty", "com.googlecode.iterm2", "com.apple.Terminal", "dev.warp.Warp-Stable"],
            description: "内置终端快捷键：旋钮切标签、⌘D/⌘⇧D 分屏、⌘K 清屏、⌃R 搜历史、⌃U 清行与 Ctrl+C 强杀。"
        ),
        AppProfileDescriptor(
            id: "chrome",
            hardwareProfileIndex: 5,
            name: "Chrome / Safari / Arc",
            bundleIdentifiers: ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser"],
            description: "内置浏览器快捷键：旋钮切标签、K1 后退/恢复关页、K2 关标签、K4 地址栏/查找、K6 刷新与开发者工具。"
        ),
        AppProfileDescriptor(
            id: "wechat",
            hardwareProfileIndex: 6,
            name: "微信 WeChat",
            bundleIdentifiers: ["com.tencent.xinWeChat"],
            description: "内置微信 macOS 快捷键：旋钮切会话、⌃↩ 换行、⌃⌘A 微信截图、⌘F 搜联系人与 ⌘W 隐藏窗口。"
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

    private typealias DefaultRow = (MappingLayer, VibeControlID, TriggerKind, String, ActionCategory, String?, String?)

    public static func defaultGlobalBindings() -> [MappingKey: KeyAction] {
        let rows: [DefaultRow] = [
            // Layer 0 (Right-hand canonical logical slots)
            (.layer0Primary, .dial, .ccw, "上一项", .navigation, "⌥↑", nil),
            (.layer0Primary, .dial, .cw, "下一项", .navigation, "⌥↓", nil),
            (.layer0Primary, .nav, .single, "方向键", .navigation, nil, nil),
            (.layer0Primary, .nav, .long, "连发 70ms", .navigation, nil, nil),
            (.layer0Primary, .sideLeft, .hold, "切 Layer 1", .system, nil, nil),
            (.layer0Primary, .sideLeft, .dualSideHold, "锁机防误触", .system, nil, nil),
            (.layer0Primary, .ok, .single, "Enter 发送", .shortcut, "↩", nil),
            (.layer0Primary, .ok, .double, "Space", .shortcut, "Space", nil),
            (.layer0Primary, .ok, .long, "⇧Enter 换行", .shortcut, "⇧↩", nil),
            (.layer0Primary, .wheel, .scroll, "垂直平滑滚", .navigation, nil, nil),
            (.layer0Primary, .wheel, .single, "切滚动倍率", .navigation, nil, nil),
            (.layer0Primary, .wheel, .long, "跳至底部", .navigation, "⌘↓", nil),

            (.layer0Primary, .k1, .single, "Backspace", .shortcut, "⌫", nil),
            (.layer0Primary, .k1, .double, "⌘Z 撤销", .shortcut, "⌘Z", nil),
            (.layer0Primary, .k1, .long, "清空整段", .shortcut, "⌘A ⌫", nil),
            (.layer0Primary, .k2, .single, "Esc", .shortcut, "⎋", nil),
            (.layer0Primary, .k2, .double, "未设置", .disabled, nil, nil),
            (.layer0Primary, .k2, .long, "Ctrl+C", .shortcut, "⌃C", nil),
            (.layer0Primary, .k3, .single, "Tab", .shortcut, "⇥", nil),
            (.layer0Primary, .k3, .double, "未设置", .disabled, nil, nil),
            (.layer0Primary, .k3, .long, "Shift+Tab", .shortcut, "⇧⇥", nil),
            (.layer0Primary, .k4, .single, "⌘K 面板", .shortcut, "⌘K", nil),
            (.layer0Primary, .k4, .double, "⌘P 搜文件", .shortcut, "⌘P", nil),
            (.layer0Primary, .k4, .long, "聚焦输入框", .system, nil, nil),
            (.layer0Primary, .k5, .single, "⌘Tab 秒切", .shortcut, "⌘⇥", nil),
            (.layer0Primary, .k5, .double, "调度中心", .shortcut, "⌃↑", nil),
            (.layer0Primary, .k5, .long, "保持应用栏", .system, nil, nil),
            (.layer0Primary, .k6, .single, "⌘R 刷新", .shortcut, "⌘R", nil),
            (.layer0Primary, .k6, .double, "⌃Tab 切页", .shortcut, "⌃⇥", nil),
            (.layer0Primary, .k6, .long, "⌘⇧R 强刷", .shortcut, "⌘⇧R", nil),
            (.layer0Primary, .k7, .single, "⌘V 粘贴", .shortcut, "⌘V", nil),
            (.layer0Primary, .k7, .double, "⌘X 剪切", .shortcut, "⌘X", nil),
            (.layer0Primary, .k7, .long, "⌘C 复制", .shortcut, "⌘C", nil),
            (.layer0Primary, .k8, .single, "⌘N 新建", .shortcut, "⌘N", nil),
            (.layer0Primary, .k8, .double, "切 Profile", .system, nil, nil),
            (.layer0Primary, .k8, .long, "宏:继续执行", .promptMacro, nil, "continue"),

            // Layer 1 (Fn held)
            (.layer1Fn, .dial, .ccw, "音量 -", .mouse, nil, nil),
            (.layer1Fn, .dial, .cw, "音量 +", .mouse, nil, nil),
            (.layer1Fn, .nav, .single, "鼠标平滑移", .mouse, nil, nil),
            (.layer1Fn, .nav, .long, "加速光标", .mouse, nil, nil),
            (.layer1Fn, .sideLeft, .hold, "Layer 1 激活", .system, nil, nil),
            (.layer1Fn, .sideLeft, .dualSideHold, "锁机防误触", .system, nil, nil),
            (.layer1Fn, .ok, .single, "鼠标左键", .mouse, nil, nil),
            (.layer1Fn, .ok, .double, "左键双击", .mouse, nil, nil),
            (.layer1Fn, .ok, .long, "左键拖拽", .mouse, nil, nil),
            (.layer1Fn, .wheel, .scroll, "页面缩放", .navigation, "⌘+/-", nil),
            (.layer1Fn, .wheel, .single, "⌘0 还原", .shortcut, "⌘0", nil),
            (.layer1Fn, .wheel, .long, "鼠标中键", .mouse, nil, nil),
            (.layer1Fn, .k1, .single, "⌘⇧Z 重做", .shortcut, "⌘⇧Z", nil),
            (.layer1Fn, .k2, .single, "鼠标右键", .mouse, nil, nil),
            (.layer1Fn, .k2, .double, "⌘W 关闭", .shortcut, "⌘W", nil),
            (.layer1Fn, .k3, .single, "⌘⇧4 截图", .shortcut, "⌘⇧4", nil),
            (.layer1Fn, .k3, .long, "宏:先给计划", .promptMacro, nil, "plan"),
            (.layer1Fn, .k4, .single, "⌃Space 输入法", .shortcut, "⌃Space", nil),
            (.layer1Fn, .k4, .long, "宏:跑测试", .promptMacro, nil, "tests"),
            (.layer1Fn, .k5, .single, "⌘[ 后退", .shortcut, "⌘[", nil),
            (.layer1Fn, .k6, .single, "⌘] 前进", .shortcut, "⌘]", nil),
            (.layer1Fn, .k6, .long, "宏:查边界", .promptMacro, nil, "edge"),
            (.layer1Fn, .k7, .single, "播放 / 暂停", .mouse, nil, nil),
            (.layer1Fn, .k7, .long, "宏:总结改动", .promptMacro, nil, "summary"),
            (.layer1Fn, .k8, .single, "查电量 LED", .system, nil, nil),
            (.layer1Fn, .k8, .double, "会议常开麦", .system, nil, nil),
        ]
        var m = [MappingKey: KeyAction](minimumCapacity: rows.count)
        for r in rows {
            m[MappingKey(layer: r.0, control: r.1, trigger: r.2)] = KeyAction(label: r.3, category: r.4, shortcutDisplay: r.5, promptMacroID: r.6)
        }
        return m
    }

    public static func defaultProfileOverrides() -> [String: [MappingKey: KeyAction]] {
        var result: [String: [MappingKey: KeyAction]] = [:]

        // T3 Code overrides (complete macOS official defaults ergonomically laid out across Layer 0 + Layer 1 Fn)
        result["t3code"] = [
            // Layer 0 · 顶部 7 合 1 旋钮 + 滚轮（高频线程切换 / 发送 / Diff 浏览）
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一线程", category: .navigation, shortcutDisplay: "⌘⇧["),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一线程", category: .navigation, shortcutDisplay: "⌘⇧]"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .double): KeyAction(label: "⌘↩ 队列/插话", category: .shortcut, shortcutDisplay: "⌘↩", keyCode: 36),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .scroll): KeyAction(label: "平滑滚 Diff", category: .navigation),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘D Diff 面板", category: .shortcut, shortcutDisplay: "⌘D"),

            // Layer 0 · 上圆双键 K1 / K2（编辑中断与完结线程）
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "Esc 打断 AI", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "⌘⇧S 完结线程", category: .shortcut, shortcutDisplay: "⌘⇧S"),

            // Layer 0 · 左胶囊 K3/K5（模式推理 + 侧边栏/终端）& 右胶囊 K4/K6（命令聚焦 + 预览/编辑器）
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .double): KeyAction(label: "⌘⇧E 推理强度", category: .shortcut, shortcutDisplay: "⌘⇧E"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "切 Plan 模式", category: .shortcut, shortcutDisplay: "⇧⇥", keyCode: 48),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "聚焦对话框", category: .system),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘B 侧边栏", category: .shortcut, shortcutDisplay: "⌘B"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌘J 开关终端", category: .shortcut, shortcutDisplay: "⌘J"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .single): KeyAction(label: "⌘R 刷新预览", category: .shortcut, shortcutDisplay: "⌘R"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘⇧J 开关预览", category: .shortcut, shortcutDisplay: "⌘⇧J"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .long): KeyAction(label: "⌘O 编辑器打开", category: .shortcut, shortcutDisplay: "⌘O"),

            // Layer 0 · 底圆双键 K7 / K8（PR 链接与新建线程）
            MappingKey(layer: .layer0Primary, control: .k7, trigger: .double): KeyAction(label: "⌘⇧C 复制 PR 链接", category: .shortcut, shortcutDisplay: "⌘⇧C"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘⇧O 新线程", category: .shortcut, shortcutDisplay: "⌘⇧O"),

            // Layer 1 · 按住 Fn（模型/权限/分支选择器、草稿/队列、项目搜索与线程管理）
            MappingKey(layer: .layer1Fn, control: .wheel, trigger: .long): KeyAction(label: "⌘⇧J 开关预览", category: .shortcut, shortcutDisplay: "⌘⇧J"),
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .double): KeyAction(label: "⌘S 暂存草稿", category: .shortcut, shortcutDisplay: "⌘S", keyCode: 1),
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .long): KeyAction(label: "⌥↑ 改上条队列", category: .shortcut, shortcutDisplay: "⌥↑", keyCode: 126),
            MappingKey(layer: .layer1Fn, control: .k2, trigger: .double): KeyAction(label: "⌘⇧P 置顶线程", category: .shortcut, shortcutDisplay: "⌘⇧P"),
            MappingKey(layer: .layer1Fn, control: .k2, trigger: .long): KeyAction(label: "⌘⇧B 线程详情", category: .shortcut, shortcutDisplay: "⌘⇧B"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .single): KeyAction(label: "⌘⇧M 选模型", category: .shortcut, shortcutDisplay: "⌘⇧M"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .double): KeyAction(label: "⌘⇧A 权限模式", category: .shortcut, shortcutDisplay: "⌘⇧A"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .single): KeyAction(label: "⌘⇧F 搜项目", category: .shortcut, shortcutDisplay: "⌘⇧F"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 线程内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer1Fn, control: .k5, trigger: .double): KeyAction(label: "⌘⌥B 右侧栏", category: .shortcut, shortcutDisplay: "⌘⌥B"),
            MappingKey(layer: .layer1Fn, control: .k5, trigger: .long): KeyAction(label: "⌘⇧G 选分支", category: .shortcut, shortcutDisplay: "⌘⇧G"),
            MappingKey(layer: .layer1Fn, control: .k6, trigger: .double): KeyAction(label: "⌘L 聚焦预览地址", category: .shortcut, shortcutDisplay: "⌘L"),
            MappingKey(layer: .layer1Fn, control: .k7, trigger: .double): KeyAction(label: "⌘⇧K 复制 PR 号", category: .shortcut, shortcutDisplay: "⌘⇧K"),
            MappingKey(layer: .layer1Fn, control: .k8, trigger: .long): KeyAction(label: "⌘⌥N 无项目线程", category: .shortcut, shortcutDisplay: "⌘⌥N"),
        ]

        // Cursor / VS Code overrides (Layer 0 + Layer 1 Fn)
        result["cursor"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一标签", category: .navigation, shortcutDisplay: "⌘⇧["),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一标签", category: .navigation, shortcutDisplay: "⌘⇧]"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .double): KeyAction(label: "⌘↩ 接受/发送", category: .shortcut, shortcutDisplay: "⌘↩", keyCode: 36),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘\\ 分屏编辑", category: .shortcut, shortcutDisplay: "⌘\\"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "Esc 取消/打断", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "⌘W 关标签", category: .shortcut, shortcutDisplay: "⌘W"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .double): KeyAction(label: "⌘. 快速修复", category: .shortcut, shortcutDisplay: "⌘."),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "切 Agent 模式", category: .shortcut, shortcutDisplay: "⇧⇥", keyCode: 48),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .single): KeyAction(label: "⌘K 内联编辑", category: .shortcut, shortcutDisplay: "⌘K"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "⌘L 唤 Chat", category: .shortcut, shortcutDisplay: "⌘L"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘B 侧边栏", category: .shortcut, shortcutDisplay: "⌘B"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌃` 开关终端", category: .shortcut, shortcutDisplay: "⌃`"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .single): KeyAction(label: "⌘⇧P 命令面板", category: .shortcut, shortcutDisplay: "⌘⇧P"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘⇧F 全局搜索", category: .shortcut, shortcutDisplay: "⌘⇧F"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .long): KeyAction(label: "⌘S 保存文件", category: .shortcut, shortcutDisplay: "⌘S"),
            MappingKey(layer: .layer0Primary, control: .k7, trigger: .double): KeyAction(label: "⌘/ 注释行", category: .shortcut, shortcutDisplay: "⌘/"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘I Composer", category: .shortcut, shortcutDisplay: "⌘I"),
            // Layer 1 Fn
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .double): KeyAction(label: "⌘S 保存文件", category: .shortcut, shortcutDisplay: "⌘S"),
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .long): KeyAction(label: "⌥⌘S 全部保存", category: .shortcut, shortcutDisplay: "⌥⌘S"),
            MappingKey(layer: .layer1Fn, control: .k2, trigger: .double): KeyAction(label: "⌘⇧T 恢复关页", category: .shortcut, shortcutDisplay: "⌘⇧T"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .single): KeyAction(label: "⌘. 快速修复", category: .shortcut, shortcutDisplay: "⌘."),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .double): KeyAction(label: "⌘⇧E 资源管理器", category: .shortcut, shortcutDisplay: "⌘⇧E"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .single): KeyAction(label: "⌘⇧F 全局搜索", category: .shortcut, shortcutDisplay: "⌘⇧F"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer1Fn, control: .k5, trigger: .single): KeyAction(label: "⌃- 返回光标", category: .navigation, shortcutDisplay: "⌃-"),
            MappingKey(layer: .layer1Fn, control: .k5, trigger: .double): KeyAction(label: "⌘⌥B 右侧 AI 栏", category: .shortcut, shortcutDisplay: "⌘⌥B"),
            MappingKey(layer: .layer1Fn, control: .k5, trigger: .long): KeyAction(label: "⌃⇧G Git 面板", category: .shortcut, shortcutDisplay: "⌃⇧G"),
            MappingKey(layer: .layer1Fn, control: .k6, trigger: .single): KeyAction(label: "⌃⇧- 前进光标", category: .navigation, shortcutDisplay: "⌃⇧-"),
            MappingKey(layer: .layer1Fn, control: .k6, trigger: .double): KeyAction(label: "⌘⇧M 问题面板", category: .shortcut, shortcutDisplay: "⌘⇧M"),
        ]

        // Claude Code / Desktop overrides (Layer 0 + Layer 1 Fn)
        result["claude"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一对话", category: .navigation, shortcutDisplay: "⌘⇧["),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一对话", category: .navigation, shortcutDisplay: "⌘⇧]"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .double): KeyAction(label: "⌘↩ 发送", category: .shortcut, shortcutDisplay: "⌘↩", keyCode: 36),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘\\ 开关侧栏", category: .shortcut, shortcutDisplay: "⌘\\"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "Esc 停止生成", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "⌘⇧K 快捷对话", category: .shortcut, shortcutDisplay: "⌘⇧K"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "切 Plan/权限", category: .shortcut, shortcutDisplay: "⇧⇥", keyCode: 48),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .single): KeyAction(label: "⌘K 搜索对话", category: .shortcut, shortcutDisplay: "⌘K"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .double): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "聚焦对话框", category: .system),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘\\ 开关侧栏", category: .shortcut, shortcutDisplay: "⌘\\"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌘, 偏好设置", category: .shortcut, shortcutDisplay: "⌘,"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘⇧C 复制回复", category: .shortcut, shortcutDisplay: "⌘⇧C"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘N 新对话", category: .shortcut, shortcutDisplay: "⌘N"),
            // Layer 1 Fn
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .double): KeyAction(label: "⌘⇧⌫ 删除对话", category: .shortcut, shortcutDisplay: "⌘⇧⌫"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .single): KeyAction(label: "⌥Space 快捷浮窗", category: .shortcut, shortcutDisplay: "⌥Space"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .single): KeyAction(label: "⌘K 搜索历史", category: .shortcut, shortcutDisplay: "⌘K"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
        ]

        // Terminal (Ghostty / iTerm2 / Warp / Apple Terminal) overrides
        result["terminal"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一标签", category: .navigation, shortcutDisplay: "⌘⇧["),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一标签", category: .navigation, shortcutDisplay: "⌘⇧]"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .double): KeyAction(label: "⌃D 结束输入", category: .shortcut, shortcutDisplay: "⌃D"),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘D 垂直分屏", category: .shortcut, shortcutDisplay: "⌘D"),
            MappingKey(layer: .layer0Primary, control: .k1, trigger: .double): KeyAction(label: "⌃W 删前词", category: .shortcut, shortcutDisplay: "⌃W"),
            MappingKey(layer: .layer0Primary, control: .k1, trigger: .long): KeyAction(label: "⌃U 清空整行", category: .shortcut, shortcutDisplay: "⌃U"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "⌘W 关窗格", category: .shortcut, shortcutDisplay: "⌘W"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .long): KeyAction(label: "Ctrl+C 强杀", category: .shortcut, shortcutDisplay: "⌃C"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .single): KeyAction(label: "Tab 补全", category: .shortcut, shortcutDisplay: "⇥", keyCode: 48),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .double): KeyAction(label: "⌃R 搜历史命令", category: .shortcut, shortcutDisplay: "⌃R"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .single): KeyAction(label: "⌘K 清屏", category: .shortcut, shortcutDisplay: "⌘K"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .double): KeyAction(label: "⌘F 搜输出", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "⌃L 重绘清屏", category: .shortcut, shortcutDisplay: "⌃L"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘[ 上一分屏", category: .navigation, shortcutDisplay: "⌘["),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌘⇧D 水平分屏", category: .shortcut, shortcutDisplay: "⌘⇧D"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .single): KeyAction(label: "⌘] 下一分屏", category: .navigation, shortcutDisplay: "⌘]"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘⇧↩ 缩放分屏", category: .shortcut, shortcutDisplay: "⌘⇧↩"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .long): KeyAction(label: "⌃Z 挂起进程", category: .shortcut, shortcutDisplay: "⌃Z"),
            MappingKey(layer: .layer0Primary, control: .k7, trigger: .double): KeyAction(label: "⌃A 行首", category: .navigation, shortcutDisplay: "⌃A"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘T 新标签", category: .shortcut, shortcutDisplay: "⌘T"),
            // Layer 1 Fn
            MappingKey(layer: .layer1Fn, control: .k1, trigger: .double): KeyAction(label: "⌃E 行尾", category: .navigation, shortcutDisplay: "⌃E"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .single): KeyAction(label: "⌃R 搜历史命令", category: .shortcut, shortcutDisplay: "⌃R"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 搜输出", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer1Fn, control: .k8, trigger: .long): KeyAction(label: "⌘N 新窗口", category: .shortcut, shortcutDisplay: "⌘N"),
        ]

        // Chrome / Safari / Arc overrides
        result["chrome"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一标签", category: .navigation, shortcutDisplay: "⌥⌘←"),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一标签", category: .navigation, shortcutDisplay: "⌥⌘→"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .long): KeyAction(label: "⌘↩ 新标签打开", category: .shortcut, shortcutDisplay: "⌘↩"),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k1, trigger: .single): KeyAction(label: "⌘[ 后退", category: .navigation, shortcutDisplay: "⌘["),
            MappingKey(layer: .layer0Primary, control: .k1, trigger: .double): KeyAction(label: "⌘⇧T 恢复关页", category: .shortcut, shortcutDisplay: "⌘⇧T"),
            MappingKey(layer: .layer0Primary, control: .k1, trigger: .long): KeyAction(label: "⌘] 前进", category: .navigation, shortcutDisplay: "⌘]"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "⌘W 关标签", category: .shortcut, shortcutDisplay: "⌘W"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "Esc 停止加载", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .long): KeyAction(label: "⌘⇧T 恢复关页", category: .shortcut, shortcutDisplay: "⌘⇧T"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .double): KeyAction(label: "⌘D 收藏书签", category: .shortcut, shortcutDisplay: "⌘D"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "⌘⌥I 开发者工具", category: .shortcut, shortcutDisplay: "⌘⌥I"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .single): KeyAction(label: "⌘L 聚焦地址栏", category: .shortcut, shortcutDisplay: "⌘L"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .double): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "⌘⇧A 搜标签页", category: .shortcut, shortcutDisplay: "⌘⇧A"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘[ 后退", category: .navigation, shortcutDisplay: "⌘["),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌘⌥J 控制台", category: .shortcut, shortcutDisplay: "⌘⌥J"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .single): KeyAction(label: "⌘R 刷新页面", category: .shortcut, shortcutDisplay: "⌘R"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘] 前进", category: .navigation, shortcutDisplay: "⌘]"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .long): KeyAction(label: "⌘⇧R 强制刷新", category: .shortcut, shortcutDisplay: "⌘⇧R"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘T 新标签", category: .shortcut, shortcutDisplay: "⌘T"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .long): KeyAction(label: "⌘⇧N 无痕窗口", category: .shortcut, shortcutDisplay: "⌘⇧N"),
            // Layer 1 Fn
            MappingKey(layer: .layer1Fn, control: .k2, trigger: .double): KeyAction(label: "⌘⇧T 恢复关页", category: .shortcut, shortcutDisplay: "⌘⇧T"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .single): KeyAction(label: "⌘⌥I 开发者工具", category: .shortcut, shortcutDisplay: "⌘⌥I"),
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .double): KeyAction(label: "⌘⌥J 控制台", category: .shortcut, shortcutDisplay: "⌘⌥J"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .single): KeyAction(label: "⌘L 聚焦地址栏", category: .shortcut, shortcutDisplay: "⌘L"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 页内查找", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer1Fn, control: .k8, trigger: .long): KeyAction(label: "⌘N 新窗口", category: .shortcut, shortcutDisplay: "⌘N"),
        ]

        // WeChat macOS overrides
        result["wechat"] = [
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .ccw): KeyAction(label: "上一会话", category: .navigation, shortcutDisplay: "⌃⇧⇥"),
            MappingKey(layer: .layer0Primary, control: .dial, trigger: .cw): KeyAction(label: "下一会话", category: .navigation, shortcutDisplay: "⌃⇥"),
            MappingKey(layer: .layer0Primary, control: .ok, trigger: .long): KeyAction(label: "⌃↩ 换行", category: .shortcut, shortcutDisplay: "⌃↩"),
            MappingKey(layer: .layer0Primary, control: .wheel, trigger: .single): KeyAction(label: "⌘F 搜聊天", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .single): KeyAction(label: "Esc 关预览", category: .shortcut, shortcutDisplay: "⎋", keyCode: 53),
            MappingKey(layer: .layer0Primary, control: .k2, trigger: .double): KeyAction(label: "⌘W 隐藏窗口", category: .shortcut, shortcutDisplay: "⌘W"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .single): KeyAction(label: "⌃⌘A 微信截图", category: .shortcut, shortcutDisplay: "⌃⌘A"),
            MappingKey(layer: .layer0Primary, control: .k3, trigger: .long): KeyAction(label: "⌘⇧4 系统截图", category: .shortcut, shortcutDisplay: "⌘⇧4"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .single): KeyAction(label: "⌘F 搜联系人", category: .shortcut, shortcutDisplay: "⌘F"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .double): KeyAction(label: "⌘⇧F 搜记录", category: .shortcut, shortcutDisplay: "⌘⇧F"),
            MappingKey(layer: .layer0Primary, control: .k4, trigger: .long): KeyAction(label: "聚焦对话框", category: .system),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .double): KeyAction(label: "⌘1 聊天列表", category: .shortcut, shortcutDisplay: "⌘1"),
            MappingKey(layer: .layer0Primary, control: .k5, trigger: .long): KeyAction(label: "⌘2 通讯录", category: .shortcut, shortcutDisplay: "⌘2"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .single): KeyAction(label: "⌘3 收藏", category: .shortcut, shortcutDisplay: "⌘3"),
            MappingKey(layer: .layer0Primary, control: .k6, trigger: .double): KeyAction(label: "⌘, 微信设置", category: .shortcut, shortcutDisplay: "⌘,"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .single): KeyAction(label: "⌘N 发起群聊", category: .shortcut, shortcutDisplay: "⌘N"),
            MappingKey(layer: .layer0Primary, control: .k8, trigger: .long): KeyAction(label: "⌘L 锁定微信", category: .shortcut, shortcutDisplay: "⌘L"),
            // Layer 1 Fn
            MappingKey(layer: .layer1Fn, control: .k3, trigger: .single): KeyAction(label: "⌃⌘A 微信截图", category: .shortcut, shortcutDisplay: "⌃⌘A"),
            MappingKey(layer: .layer1Fn, control: .k4, trigger: .double): KeyAction(label: "⌘F 搜联系人", category: .shortcut, shortcutDisplay: "⌘F"),
        ]

        return result
    }
}
