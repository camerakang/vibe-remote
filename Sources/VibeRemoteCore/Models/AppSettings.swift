import Foundation

public enum VoiceToolID: String, CaseIterable, Identifiable, Codable, Sendable {
    case doubao
    case wechatIME
    case wisprFlow
    case typeless
    case macOSDictation
    case chatterfly
    case superwhisper
    case other

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .doubao: return "豆包输入法"
        case .wechatIME: return "微信输入法"
        case .wisprFlow: return "Wispr Flow"
        case .typeless: return "Typeless"
        case .macOSDictation: return "macOS 原生听写"
        case .chatterfly: return "腾讯 Chatterfly"
        case .superwhisper: return "Superwhisper"
        case .other: return "其他语音工具"
        }
    }

    public var summary: String {
        switch self {
        case .doubao: return "极速中文代码词库识别，选择 Vibe Remote Mic 免驱直连。"
        case .wechatIME: return "开启「快捷键全局生效」后避免 IDE 丢失光标焦点。"
        case .wisprFlow: return "中英混说自动润色，原生支持按住说话与开发者术语。"
        case .typeless: return "轻量 AI 语音听写，支持全局热键唤醒。"
        case .macOSDictation: return "系统自带听写，无需安装第三方输入法。"
        case .chatterfly: return "通过全局语音快捷键按住说话、松开结束。"
        case .superwhisper: return "本地离线模型转写，零云端延迟与隐私外泄。"
        case .other: return "自定义任意语音听写、AI 助手或录音工具。"
        }
    }
}

public struct VoiceHotkey: Equatable, Hashable, Codable, Sendable {
    public var displayString: String
    public var keyCode: UInt16
    public var useControl: Bool
    public var useShift: Bool
    public var useOption: Bool
    public var useCommand: Bool
    public var useFnOnly: Bool

    public init(
        displayString: String = "Ctrl (⌃) + Shift (⇧) + R",
        keyCode: UInt16 = 15, // 'R'
        useControl: Bool = true,
        useShift: Bool = true,
        useOption: Bool = false,
        useCommand: Bool = false,
        useFnOnly: Bool = false
    ) {
        self.displayString = displayString
        self.keyCode = keyCode
        self.useControl = useControl
        self.useShift = useShift
        self.useOption = useOption
        self.useCommand = useCommand
        self.useFnOnly = useFnOnly
    }

    /// True when the hotkey is a standalone modifier key (Fn, Right/Left Option/Cmd/Shift/Ctrl)
    /// that must be synthesized via `CGEventType.flagsChanged` rather than `keyDown`/`keyUp`.
    public var isModifierOnly: Bool {
        if useFnOnly { return true }
        // macOS virtual key codes for standalone modifier keys
        let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 58, 59, 60, 61, 62, 63]
        return modifierKeyCodes.contains(keyCode)
    }

    public static let presets: [VoiceHotkey] = [
        VoiceHotkey(displayString: "Ctrl (⌃) + Shift (⇧) + R", keyCode: 15, useControl: true, useShift: true),
        VoiceHotkey(displayString: "Ctrl (⌃) + Option (⌥) + V", keyCode: 9, useControl: true, useOption: true),
        VoiceHotkey(displayString: "Ctrl (⌃) + Shift (⇧) + V", keyCode: 9, useControl: true, useShift: true),
        VoiceHotkey(displayString: "Fn 键（按住 / 点按）", keyCode: 63, useControl: false, useShift: false, useFnOnly: true),
        VoiceHotkey(displayString: "右 Option (⌥)", keyCode: 61, useControl: false, useShift: false, useOption: true),
        VoiceHotkey(displayString: "Cmd (⌘) + Shift (⇧) + D（T3 Code 听写）", keyCode: 2, useControl: false, useShift: true, useCommand: true),
    ]
}

public enum AppAppearance: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public struct AppIntegrationEntry: Identifiable, Equatable, Codable, Sendable {
    public var id: String
    public var name: String
    public var bundleIDs: [String]
    public var profileID: String
    public var description: String
    public var autoSwitchProfile: Bool
    public var autoFocusComposer: Bool
    public var isCustom: Bool

    public init(
        id: String,
        name: String,
        bundleIDs: [String],
        profileID: String,
        description: String,
        autoSwitchProfile: Bool = true,
        autoFocusComposer: Bool = true,
        isCustom: Bool = false
    ) {
        self.id = id
        self.name = name
        self.bundleIDs = bundleIDs
        self.profileID = profileID
        self.description = description
        self.autoSwitchProfile = autoSwitchProfile
        self.autoFocusComposer = autoFocusComposer
        self.isCustom = isCustom
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, bundleIDs, profileID, description, autoSwitchProfile, autoFocusComposer, isCustom
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decode(String.self, forKey: .id)
        self.name = try c.decode(String.self, forKey: .name)
        self.bundleIDs = try c.decode([String].self, forKey: .bundleIDs)
        self.profileID = try c.decode(String.self, forKey: .profileID)
        self.description = try c.decodeIfPresent(String.self, forKey: .description) ?? ""
        self.autoSwitchProfile = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchProfile) ?? true
        self.autoFocusComposer = try c.decodeIfPresent(Bool.self, forKey: .autoFocusComposer) ?? false
        self.isCustom = try c.decodeIfPresent(Bool.self, forKey: .isCustom) ?? false
    }

    public static let defaults: [AppIntegrationEntry] = [
        AppIntegrationEntry(id: "t3code", name: "T3 Code", bundleIDs: ["com.t3.code", "dev.t3.code", "com.ping.t3code", "com.t3tools.t3code", "codes.t3.desktop"], profileID: "t3code", description: "自动切至 T3 Code 键位层（完整内置官方快捷键），开口前聚焦线程 Composer 输入框"),
        AppIntegrationEntry(id: "cursor", name: "Cursor", bundleIDs: ["com.todesktop.230313mzl4w4u92"], profileID: "cursor", description: "自动切至 Cursor 键位层，优先聚焦 Agent Chat / Composer"),
        AppIntegrationEntry(id: "claude", name: "Claude Code / Desktop", bundleIDs: ["com.anthropic.claudefordesktop"], profileID: "claude", description: "自动聚焦当前聊天或项目对话框"),
        AppIntegrationEntry(id: "antigravity", name: "Antigravity & Codex", bundleIDs: ["com.google.antigravity", "com.openai.codex"], profileID: "t3code", description: "定位当前窗口 Agent 对话输入框，支持语音分段"),
        AppIntegrationEntry(id: "vscode", name: "VS Code", bundleIDs: ["com.microsoft.VSCode"], profileID: "cursor", description: "切换编辑与 Copilot Chat 快捷键层"),
        AppIntegrationEntry(id: "terminal", name: "终端（Ghostty / iTerm2 / Terminal）", bundleIDs: ["com.mitchellh.ghostty", "com.googlecode.iterm2", "com.apple.Terminal", "dev.warp.Warp-Stable"], profileID: "terminal", description: "K2 长按 Ctrl+C，滚轮切精细逐行滚动", autoFocusComposer: false),
        AppIntegrationEntry(id: "chrome", name: "Chrome / Safari", bundleIDs: ["com.google.Chrome", "com.apple.Safari", "company.thebrowser.Browser"], profileID: "chrome", description: "旋钮切标签，K6 刷新预览、K2 关闭标签", autoFocusComposer: false),
        AppIntegrationEntry(id: "wechat", name: "微信", bundleIDs: ["com.tencent.xinWeChat"], profileID: "wechat", description: "自动切至微信键位层（旋钮切会话、⌃↩ 换行、⌃⌘A 截图），绝不读取聊天正文", autoSwitchProfile: true, autoFocusComposer: false),
    ]
}

public enum MenuBarIconStyle: String, CaseIterable, Identifiable, Codable, Sendable {
    case statusCapsule
    case compactRemote
    case waveform

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .statusCapsule: return "状态胶囊（模式 + 电量）"
        case .compactRemote: return "极简遥控器图标"
        case .waveform: return "声波指示"
        }
    }
}

public struct VibeAppSettings: Equatable, Codable, Sendable {
    public var handedness: Handedness
    public var audioDSP: AudioDSPConfig
    public var feedback: FeedbackConfig
    public var selectedVoiceTool: VoiceToolID
    public var primaryVoiceHotkey: VoiceHotkey
    public var tapToToggleVoiceHotkey: Bool
    public var wechatGlobalHotkeyEnabled: Bool
    public var protectDefaultMic: Bool
    public var showFloatingVoiceHUD: Bool
    public var showMicroToastHUD: Bool
    public var showMenuBarItem: Bool
    public var showDockIcon: Bool
    public var menuBarStyle: MenuBarIconStyle
    public var appearance: AppAppearance
    public var launchAtLogin: Bool
    public var enableBLEMonitoring: Bool
    public var enableDiagnosticsLogging: Bool
    public var completedOnboarding: Bool
    public var appIntegrations: [AppIntegrationEntry]

    public init(
        handedness: Handedness = .rightDefault,
        audioDSP: AudioDSPConfig = AudioDSPConfig(),
        feedback: FeedbackConfig = FeedbackConfig(),
        selectedVoiceTool: VoiceToolID = .doubao,
        primaryVoiceHotkey: VoiceHotkey = VoiceHotkey(),
        tapToToggleVoiceHotkey: Bool = false,
        wechatGlobalHotkeyEnabled: Bool = true,
        protectDefaultMic: Bool = true,
        showFloatingVoiceHUD: Bool = true,
        showMicroToastHUD: Bool = true,
        showMenuBarItem: Bool = true,
        showDockIcon: Bool = false,
        menuBarStyle: MenuBarIconStyle = .statusCapsule,
        appearance: AppAppearance = .system,
        launchAtLogin: Bool = false,
        enableBLEMonitoring: Bool = false,
        enableDiagnosticsLogging: Bool = false,
        completedOnboarding: Bool = false,
        appIntegrations: [AppIntegrationEntry] = AppIntegrationEntry.defaults
    ) {
        self.handedness = handedness
        self.audioDSP = audioDSP
        self.feedback = feedback
        self.selectedVoiceTool = selectedVoiceTool
        self.primaryVoiceHotkey = primaryVoiceHotkey
        self.tapToToggleVoiceHotkey = tapToToggleVoiceHotkey
        self.wechatGlobalHotkeyEnabled = wechatGlobalHotkeyEnabled
        self.protectDefaultMic = protectDefaultMic
        self.showFloatingVoiceHUD = showFloatingVoiceHUD
        self.showMicroToastHUD = showMicroToastHUD
        self.showMenuBarItem = showMenuBarItem
        self.showDockIcon = showDockIcon
        self.menuBarStyle = menuBarStyle
        self.appearance = appearance
        self.launchAtLogin = launchAtLogin
        self.enableBLEMonitoring = enableBLEMonitoring
        self.enableDiagnosticsLogging = enableDiagnosticsLogging
        self.completedOnboarding = completedOnboarding
        self.appIntegrations = appIntegrations
    }

    private enum CodingKeys: String, CodingKey {
        case handedness, audioDSP, feedback, selectedVoiceTool, primaryVoiceHotkey
        case tapToToggleVoiceHotkey, wechatGlobalHotkeyEnabled, protectDefaultMic
        case showFloatingVoiceHUD, showMicroToastHUD, showMenuBarItem, showDockIcon
        case menuBarStyle, appearance, launchAtLogin, enableBLEMonitoring
        case enableDiagnosticsLogging, completedOnboarding, appIntegrations
    }

    /// Resilient decoder so older persisted settings.json files upgrade seamlessly without losing user data.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VibeAppSettings()
        self.handedness = try c.decodeIfPresent(Handedness.self, forKey: .handedness) ?? d.handedness
        self.audioDSP = try c.decodeIfPresent(AudioDSPConfig.self, forKey: .audioDSP) ?? d.audioDSP
        self.feedback = try c.decodeIfPresent(FeedbackConfig.self, forKey: .feedback) ?? d.feedback
        self.selectedVoiceTool = try c.decodeIfPresent(VoiceToolID.self, forKey: .selectedVoiceTool) ?? d.selectedVoiceTool
        self.primaryVoiceHotkey = try c.decodeIfPresent(VoiceHotkey.self, forKey: .primaryVoiceHotkey) ?? d.primaryVoiceHotkey
        self.tapToToggleVoiceHotkey = try c.decodeIfPresent(Bool.self, forKey: .tapToToggleVoiceHotkey) ?? d.tapToToggleVoiceHotkey
        self.wechatGlobalHotkeyEnabled = try c.decodeIfPresent(Bool.self, forKey: .wechatGlobalHotkeyEnabled) ?? d.wechatGlobalHotkeyEnabled
        self.protectDefaultMic = try c.decodeIfPresent(Bool.self, forKey: .protectDefaultMic) ?? d.protectDefaultMic
        self.showFloatingVoiceHUD = try c.decodeIfPresent(Bool.self, forKey: .showFloatingVoiceHUD) ?? d.showFloatingVoiceHUD
        self.showMicroToastHUD = try c.decodeIfPresent(Bool.self, forKey: .showMicroToastHUD) ?? d.showMicroToastHUD
        self.showMenuBarItem = try c.decodeIfPresent(Bool.self, forKey: .showMenuBarItem) ?? d.showMenuBarItem
        self.showDockIcon = try c.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? d.showDockIcon
        self.menuBarStyle = try c.decodeIfPresent(MenuBarIconStyle.self, forKey: .menuBarStyle) ?? d.menuBarStyle
        self.appearance = try c.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? d.appearance
        self.launchAtLogin = try c.decodeIfPresent(Bool.self, forKey: .launchAtLogin) ?? d.launchAtLogin
        self.enableBLEMonitoring = try c.decodeIfPresent(Bool.self, forKey: .enableBLEMonitoring) ?? d.enableBLEMonitoring
        self.enableDiagnosticsLogging = try c.decodeIfPresent(Bool.self, forKey: .enableDiagnosticsLogging) ?? d.enableDiagnosticsLogging
        self.completedOnboarding = try c.decodeIfPresent(Bool.self, forKey: .completedOnboarding) ?? d.completedOnboarding
        self.appIntegrations = try c.decodeIfPresent([AppIntegrationEntry].self, forKey: .appIntegrations) ?? d.appIntegrations
    }
}

/// Lightweight JSON persistence in ~/Library/Application Support/VibeRemote.
public enum VibeConfigPersistence {
    public static func appSupportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("VibeRemote", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func load<T: Decodable>(_ type: T.Type, filename: String) -> T? {
        let url = appSupportDirectory().appendingPathComponent(filename)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    public static func save<T: Encodable>(_ value: T, filename: String) {
        let url = appSupportDirectory().appendingPathComponent(filename)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(value) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
