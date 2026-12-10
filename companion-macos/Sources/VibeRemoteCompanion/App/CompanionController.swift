import AppKit
import Foundation
import Observation
import ServiceManagement
import SwiftUI
import VibeRemoteCore

enum SettingsTab: String, CaseIterable, Identifiable {
    case general
    case permissions
    case device
    case voice
    case mapping
    case prompts
    case apps
    case about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "通用"
        case .permissions: return "权限与音频"
        case .device: return "我的设备"
        case .voice: return "语音集成"
        case .mapping: return "按键映射"
        case .prompts: return "常用语宏"
        case .apps: return "应用集成"
        case .about: return "关于固件"
        }
    }

    var systemImage: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .permissions: return "checkmark.shield"
        case .device: return "av.remote"
        case .voice: return "waveform"
        case .mapping: return "keyboard"
        case .prompts: return "text.bubble"
        case .apps: return "square.grid.2x2"
        case .about: return "info.circle"
        }
    }

    static let sidebarGroups: [[SettingsTab]] = [
        [.general, .permissions, .device, .voice],
        [.mapping, .apps],
        [.about],
    ]
}

/// Bounded ring log (max 120 lines) to guarantee O(1) negligible RAM usage.
@MainActor
final class DiagnosticRingLog {
    private var entries: [String] = []
    private let limit = 120

    func append(_ message: String) {
        let ts = Self.formatter.string(from: Date())
        entries.append("[\(ts)] \(message)")
        if entries.count > limit {
            entries.removeFirst(entries.count - limit)
        }
    }

    func dumpText() -> String {
        entries.isEmpty ? "(暂无诊断日志)" : entries.joined(separator: "\n")
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()
}

@Observable
@MainActor
final class CompanionController: VibeDeviceTransportDelegate {
    // Navigation
    var selectedTab: SettingsTab = .mapping
    var showOnboardingSheet = false
    var onboardingStartStep: Int = 0

    // Persisted Stores (`mappingStore` is loaded lazily for UI editing and released when settings close)
    var settings: VibeAppSettings
    private var _mappingStore: ButtonMappingStore?
    var mappingStore: ButtonMappingStore {
        get {
            if let existing = _mappingStore { return existing }
            let loaded = VibeConfigPersistence.load(ButtonMappingStore.self, filename: "mappings.json") ?? ButtonMappingStore()
            _mappingStore = loaded
            return loaded
        }
        set {
            _mappingStore = newValue
        }
    }
    var promptStore: PromptMacroStore

    // Live Hardware State
    var deviceStatus = DeviceStatusPayload()
    var isSimulatedDevice = true
    var isHardwareConnected = false
    var activeProfileID = "t3code"
    var activeAppName = "T3 Code"
    var activeAppBundleID = ""
    var livePressedControl: VibeControlID?
    var voiceState: VoiceState = .idle
    var lastSyncMessage = "已就绪"

    // Audio & Permissions
    var permissions = PermissionService.currentSnapshot()
    var availableInputMics: [AudioInputDeviceSummary] = []
    var currentDefaultMic: AudioInputDeviceSummary?
    var micGuardLastNotice: String?
    var micMeterLevel: Float = 0
    var isTestingMic = false
    var micTestError: String?
    var isSimulatingVoiceHUD = false

    // Services
    private let realTransport = IOKitVibeHIDTransport()
    private let mockTransport = MockVibeDeviceTransport()
    private let micService = CoreAudioMicService()
    private let appObserver = FrontmostAppObserver()
    let clipboardEngine = ClipboardMacroEngine()
    let voiceHUD = FloatingVoiceCapsuleController()
    let microToast = MicroToastController()
    let log = DiagnosticRingLog()

    var onMenuBarNeedsRefresh: (() -> Void)?
    var onDockVisibilityChanged: ((Bool) -> Void)?
    var onMenuBarVisibilityChanged: ((Bool) -> Void)?

    private var seq: UInt8 = 0
    private var manualProfilePinned = false
    private var activeTransport: VibeDeviceTransport {
        realTransport.isConnected ? realTransport : mockTransport
    }

    init() {
        self.settings = VibeConfigPersistence.load(VibeAppSettings.self, filename: "settings.json") ?? VibeAppSettings()
        self.promptStore = VibeConfigPersistence.load(PromptMacroStore.self, filename: "prompts.json") ?? PromptMacroStore()
        // Never allow persisted state to have both Menu Bar and Dock hidden simultaneously.
        if !settings.showMenuBarItem && !settings.showDockIcon {
            settings.showMenuBarItem = true
        }
    }

    func ensureUIEditingStoresLoaded() {
        _ = mappingStore
        // Lazily arm CoreAudio HAL when Settings opens so Permissions/Audio tab shows live devices.
        micService.start()
    }

    func releaseIdleUIState() {
        _mappingStore = nil
        micService.stopMicLevelTest(emitState: true)
        if !isHardwareConnected {
            micService.stop()
            availableInputMics = []
        }
    }

    func startServices() {
        applyAppearance(settings.appearance)

        realTransport.delegate = self
        mockTransport.delegate = self
        realTransport.start()
        if !realTransport.isConnected {
            mockTransport.start()
        }

        micService.onSnapshotUpdated = { [weak self] inputs, currentDefault, notice in
            guard let self else { return }
            self.availableInputMics = inputs
            self.currentDefaultMic = currentDefault
            if let notice {
                self.micGuardLastNotice = notice
                self.log.append("MicGuard: \(notice)")
                self.microToast.show(title: "防抢麦守护", detail: notice, tint: .green, enabled: self.settings.showMicroToastHUD)
            }
        }
        micService.onMeterLevel = { [weak self] lv in
            self?.micMeterLevel = lv
        }
        micService.onMicTestStateChanged = { [weak self] testing, errorMsg in
            guard let self else { return }
            self.isTestingMic = testing
            self.micTestError = errorMsg
            if let errorMsg {
                self.log.append("MicTest: \(errorMsg)")
            }
        }
        micService.updateGuardConfig(enabled: settings.protectDefaultMic, meetingMicMode: settings.feedback.meetingMicMode)
        // Defer CoreAudio HAL initialization until real hardware connects or Settings window opens.
        if realTransport.isConnected {
            micService.start()
        }

        appObserver.onFrontmostAppChanged = { [weak self] bundleID, appName in
            self?.handleFrontmostAppChanged(bundleID: bundleID, appName: appName)
        }
        appObserver.start()
        refreshPermissions()
    }

    func stopServices() {
        if voiceState.isActive && !isSimulatedDevice {
            VoiceHotkeyBridge.triggerVoiceStop(hotkey: settings.primaryVoiceHotkey, tapToToggle: settings.tapToToggleVoiceHotkey)
        }
        voiceState = .idle
        voiceHUD.dismissImmediately()
        microToast.dismissImmediately()
        micService.stop()
        appObserver.stop()
        realTransport.stop()
        mockTransport.stop()
    }

    func presentOnboarding(startStep: Int = 0) {
        onboardingStartStep = max(0, min(2, startStep))
        showOnboardingSheet = true
    }

    var vibeMicDetected: Bool {
        availableInputMics.contains(where: \.isVibeRemoteMic)
    }

    var activeProfileDescriptor: AppProfileDescriptor {
        AppProfileDescriptor.builtIn.first(where: { $0.id == activeProfileID }) ?? AppProfileDescriptor.builtIn[0]
    }

    var menuBarSummaryText: String {
        let mode = deviceStatus.connectionMode.rawValue
        let pct = "\(deviceStatus.batteryPercent)%"
        return "\(mode) · \(pct)"
    }

    /// True only when the ACTUAL frontmost application has `autoFocusComposer` enabled.
    var shouldAutoFocusCurrentApp: Bool {
        guard !activeAppBundleID.isEmpty else { return false }
        return settings.appIntegrations.first(where: { $0.bundleIDs.contains(activeAppBundleID) })?.autoFocusComposer == true
    }

    // MARK: - Actions & Persistence

    func saveSettings() {
        VibeConfigPersistence.save(settings, filename: "settings.json")
        micService.updateGuardConfig(enabled: settings.protectDefaultMic, meetingMicMode: settings.feedback.meetingMicMode)
        onMenuBarNeedsRefresh?()
    }

    func saveMappings(profileID: String? = nil) {
        VibeConfigPersistence.save(mappingStore, filename: "mappings.json")
        syncMappingsToDevice(profileID: profileID)
    }

    func savePrompts() {
        VibeConfigPersistence.save(promptStore, filename: "prompts.json")
        syncMappingsToDevice()
    }

    func setHandedness(_ hand: Handedness) {
        settings.handedness = hand
        settings.feedback.mirrorLeftHand = (hand == .leftMirrored)
        saveSettings()
        syncFeedbackToDevice()
        microToast.show(title: "左右手镜像", detail: hand.fullLabel, tint: .blue, enabled: settings.showMicroToastHUD)
    }

    func setAppearance(_ appearance: AppAppearance) {
        settings.appearance = appearance
        saveSettings()
        applyAppearance(appearance)
    }

    func applyAppearance(_ appearance: AppAppearance) {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    func toggleDockIcon(_ show: Bool) {
        // Prevent stranding the app with neither Menu Bar nor Dock icon.
        if !show && !settings.showMenuBarItem {
            settings.showMenuBarItem = true
            onMenuBarVisibilityChanged?(true)
            microToast.show(title: "已保留菜单栏入口", detail: "至少需保留菜单栏或 Dock 之一", tint: .orange, enabled: true)
        }
        settings.showDockIcon = show
        saveSettings()
        onDockVisibilityChanged?(show)
    }

    func toggleMenuBarIcon(_ show: Bool) {
        if !show && !settings.showDockIcon {
            settings.showDockIcon = true
            onDockVisibilityChanged?(true)
            microToast.show(title: "已开启 Dock 图标", detail: "隐藏菜单栏时需保留 Dock 入口", tint: .orange, enabled: true)
        }
        settings.showMenuBarItem = show
        saveSettings()
        onMenuBarVisibilityChanged?(show)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        saveSettings()
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
            } catch {
                log.append("SMAppService error: \(error.localizedDescription)")
            }
        }
    }

    func addCustomAppIntegration(name: String, bundleID: String, profileID: String = "global") {
        let trimmedBundle = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedBundle.isEmpty else { return }
        if settings.appIntegrations.contains(where: { $0.bundleIDs.contains(trimmedBundle) }) {
            microToast.show(title: "应用已存在", detail: name, tint: .orange, enabled: true)
            return
        }
        let entry = AppIntegrationEntry(
            id: "custom-\(UUID().uuidString.prefix(8))",
            name: name,
            bundleIDs: [trimmedBundle],
            profileID: profileID,
            description: "自定义集成 (\(trimmedBundle))",
            autoSwitchProfile: true,
            autoFocusComposer: false,
            isCustom: true
        )
        settings.appIntegrations.append(entry)
        saveSettings()
    }

    func removeAppIntegration(id: String) {
        settings.appIntegrations.removeAll { $0.id == id && $0.isCustom }
        saveSettings()
    }

    func syncDSPToDevice() {
        saveSettings()
        seq &+= 1
        let pkt = VendorHIDPacket(command: .audioDSPCfg, sequence: seq, payload: settings.audioDSP.encode())
        if activeTransport.sendPacket(pkt) {
            lastSyncMessage = "已同步 DSP 至 NVS"
        }
    }

    func syncFeedbackToDevice() {
        saveSettings()
        seq &+= 1
        let pkt = VendorHIDPacket(command: .feedbackCfg, sequence: seq, payload: settings.feedback.encode())
        if activeTransport.sendPacket(pkt) {
            lastSyncMessage = "已同步硬件反馈"
        }
    }

    func syncMappingsToDevice(profileID: String? = nil) {
        seq &+= 1
        let targetID = profileID ?? activeProfileID
        let profileIdx = AppProfileDescriptor.builtIn.first(where: { $0.id == targetID })?.hardwareProfileIndex ?? 0
        let pkt = VendorHIDPacket(command: .writeConfig, sequence: seq, payload: Data([profileIdx, settings.handedness == .leftMirrored ? 1 : 0]))
        if activeTransport.sendPacket(pkt) {
            lastSyncMessage = "已写入硬件 NVS"
        }
    }

    func switchProfileManually(_ profileID: String) {
        activeProfileID = profileID
        manualProfilePinned = true
        let desc = activeProfileDescriptor
        seq &+= 1
        _ = activeTransport.sendPacket(VendorHIDPacket(command: .setActiveProfile, sequence: seq, payload: Data([desc.hardwareProfileIndex])))
        microToast.show(title: "Profile 切换", detail: desc.name, tint: .blue, enabled: settings.showMicroToastHUD)
        onMenuBarNeedsRefresh?()
    }

    func cycleToNextProfile() {
        let all = AppProfileDescriptor.builtIn
        guard !all.isEmpty else { return }
        let idx = all.firstIndex(where: { $0.id == activeProfileID }) ?? 0
        let next = all[(idx + 1) % all.count]
        switchProfileManually(next.id)
    }

    func trigger24GRepairing() {
        seq &+= 1
        _ = activeTransport.sendPacket(VendorHIDPacket(command: .pairingCtrl, sequence: seq, payload: Data([1])))
        microToast.show(title: "2.4G 重配对", detail: "请长按手柄 Fn + OK + K2 3 秒", tint: .orange, enabled: true)
    }

    func setSimulatedConnectionMode(_ mode: ConnectionMode) {
        guard isSimulatedDevice else { return }
        mockTransport.setSimulatedMode(mode)
        onMenuBarNeedsRefresh?()
    }

    func simulateKeyPressOnCanvas(_ control: VibeControlID) {
        guard isSimulatedDevice else { return }
        mockTransport.simulateKeyPress(control)
    }

    func toggleSimulatedVoiceHUD(handsFree: Bool = false) {
        if isSimulatingVoiceHUD {
            isSimulatingVoiceHUD = false
            mockTransport.stopSimulatedVoice()
        } else {
            isSimulatingVoiceHUD = true
            mockTransport.startSimulatedVoice(handsFree: handsFree)
        }
    }

    func runMicTest() {
        micTestError = nil
        micService.runShortMicLevelTest()
    }

    func refreshPermissions() {
        permissions = PermissionService.currentSnapshot()
    }

    func refreshAudioDevices() {
        micService.start()
        micService.refreshAndGuard()
    }

    func triggerPromptMacro(_ macro: PromptMacro) {
        if shouldAutoFocusCurrentApp {
            ComposerFocusService.ensureComposerFocusedIfNeeded()
        }
        let pasted = clipboardEngine.insertPrompt(macro.fullPrompt, autoSendEnter: macro.autoSendEnter)
        if pasted {
            microToast.show(title: "已上屏 Prompt", detail: macro.shortLabel, tint: .green, enabled: settings.showMicroToastHUD)
        } else {
            microToast.show(title: "已复制到剪贴板", detail: "需开启「辅助功能」才能自动粘贴", tint: .orange, enabled: true)
        }
    }

    // MARK: - Frontmost App Observer

    private func handleFrontmostAppChanged(bundleID: String, appName: String) {
        // Ignore our own settings window so editing stays stable
        if bundleID == Bundle.main.bundleIdentifier { return }
        activeAppName = appName
        activeAppBundleID = bundleID

        if let match = settings.appIntegrations.first(where: { $0.autoSwitchProfile && $0.bundleIDs.contains(bundleID) }) {
            manualProfilePinned = false
            if activeProfileID != match.profileID {
                activeProfileID = match.profileID
                let idx = AppProfileDescriptor.builtIn.first(where: { $0.id == match.profileID })?.hardwareProfileIndex ?? 0
                seq &+= 1
                _ = activeTransport.sendPacket(VendorHIDPacket(command: .setActiveProfile, sequence: seq, payload: Data([idx])))
                microToast.show(title: "Profile · \(match.name)", detail: "已自动切层", tint: .blue, enabled: settings.showMicroToastHUD)
                onMenuBarNeedsRefresh?()
            }
        } else if !manualProfilePinned && activeProfileID != "global" {
            activeProfileID = "global"
            seq &+= 1
            _ = activeTransport.sendPacket(VendorHIDPacket(command: .setActiveProfile, sequence: seq, payload: Data([0])))
            onMenuBarNeedsRefresh?()
        }
    }

    // MARK: - VibeDeviceTransportDelegate

    func transportDidUpdateStatus(_ status: DeviceStatusPayload, isSimulated: Bool) {
        if !isSimulated {
            if mockTransport.isConnected {
                mockTransport.stop()
                isSimulatingVoiceHUD = false
            }
            // Arm CoreAudio Default Mic Guard the instant real USB/2.4G hardware attaches.
            micService.start()
        }
        deviceStatus = status
        isSimulatedDevice = isSimulated
        isHardwareConnected = !isSimulated
        onMenuBarNeedsRefresh?()
    }

    func transportDidDisconnect(isSimulated: Bool) {
        if !isSimulated {
            // Release any active voice hotkey and dismiss HUD so unplugging mid-speech never sticks a modifier key.
            if voiceState.isActive {
                VoiceHotkeyBridge.triggerVoiceStop(hotkey: settings.primaryVoiceHotkey, tapToToggle: settings.tapToToggleVoiceHotkey)
                voiceState = .idle
                voiceHUD.dismissImmediately()
            }
            isHardwareConnected = false
            isSimulatedDevice = true
            if _mappingStore == nil {
                micService.stop()
                availableInputMics = []
            }
            mockTransport.start()
        }
        onMenuBarNeedsRefresh?()
    }

    func transportDidReceiveMacro(_ event: MacroEventPayload) {
        switch event.actionType {
        case .pastePhrase:
            if let macro = promptStore.macro(forWireID: event.macroID) {
                triggerPromptMacro(macro)
            }
        case .focusComposer:
            _ = ComposerFocusService.ensureComposerFocusedIfNeeded()
            microToast.show(title: "已聚焦输入框", detail: activeAppName, tint: .blue, enabled: settings.showMicroToastHUD)
        case .tempVoiceHotkey:
            let presetIndex = Int(event.macroID)
            let hotkey = (presetIndex < VoiceHotkey.presets.count) ? VoiceHotkey.presets[presetIndex] : settings.primaryVoiceHotkey
            VoiceHotkeyBridge.tapHotkey(hotkey)
            microToast.show(title: "临时语音热键", detail: hotkey.displayString, tint: .green, enabled: settings.showMicroToastHUD)
        case .switchProfile:
            if event.macroID == 0 {
                cycleToNextProfile()
            } else if let target = AppProfileDescriptor.builtIn.first(where: { $0.hardwareProfileIndex == event.macroID }) {
                switchProfileManually(target.id)
            } else {
                cycleToNextProfile()
            }
        case .holdLockNotice:
            let locked = event.macroID != 0
            deviceStatus.isHoldLocked = locked
            microToast.show(title: locked ? "已锁定防误触" : "已解除防误触", detail: "双侧键按住 2 秒切换", tint: .orange, enabled: true)
        }
    }

    func transportDidReceiveVoiceTelemetry(_ telemetry: VoiceTelemetryPayload) {
        let wasActive = voiceState.isActive
        voiceState = telemetry.voiceState

        if !wasActive && telemetry.voiceState.isActive && !isSimulatedDevice {
            if shouldAutoFocusCurrentApp {
                _ = ComposerFocusService.ensureComposerFocusedIfNeeded()
            }
            VoiceHotkeyBridge.triggerVoiceStart(hotkey: settings.primaryVoiceHotkey, tapToToggle: settings.tapToToggleVoiceHotkey)
        } else if wasActive && !telemetry.voiceState.isActive && !isSimulatedDevice {
            VoiceHotkeyBridge.triggerVoiceStop(hotkey: settings.primaryVoiceHotkey, tapToToggle: settings.tapToToggleVoiceHotkey)
        }

        voiceHUD.update(
            telemetry: telemetry,
            profileName: activeProfileDescriptor.name,
            modeName: deviceStatus.connectionMode.rawValue,
            enabled: settings.showFloatingVoiceHUD
        )
        if wasActive != telemetry.voiceState.isActive {
            onMenuBarNeedsRefresh?()
        }
    }

    func transportDidReceiveLiveInput(_ event: LiveInputEventPayload) {
        switch event.phase {
        case .pressed, .rotatedCW, .rotatedCCW:
            livePressedControl = event.control
        case .released:
            if livePressedControl == event.control {
                livePressedControl = nil
            }
        }
    }

    func transportDidLog(_ line: String) {
        if settings.enableDiagnosticsLogging || line.contains("attached") || line.contains("detached") || line.contains("failed") {
            log.append(line)
        }
    }
}
