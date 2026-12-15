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
        case .voice: return "语音引擎"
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

    // Persisted Stores
    var settings: VibeAppSettings
    var mappingStore: ButtonMappingStore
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
    var micRMS: Float = 0
    var micPeakRMS: Float?
    var selectedMicUID: String?
    private var suppressTestPTT = false
    var isTestingMic = false
    var micTestError: String?
    var isSimulatingVoiceHUD = false

    // Local Metal GPU & Cloud Direct ASR State (v2.0.0)
    var localGPUAvailable = false
    var localEngineBackend = "正在探测 Apple Metal / CPU…"
    var localEngineVersion = LocalASREngine.engineVersion()
    var loadedLocalModelID: String?
    var isLoadingLocalModel = false
    var isTranscribingVoice = false
    var isDirectVoiceTesting = false
    var modelDownloads: [String: LocalASREngine.DownloadProgress] = [:]
    var modelDownloadError: String?
    var modelCatalogRevision: Int = 0
    var lastTranscript: String?
    var lastASRError: String?
    var lastASRLatencyMs: Int?
    var delayedHotkeyCountdown: Int?

    // Services
    private let realTransport = IOKitVibeHIDTransport()
    private let mockTransport = MockVibeDeviceTransport()
    private let micService = CoreAudioMicService()
    private let appObserver = FrontmostAppObserver()
    private let directCapture = DirectVoiceCaptureService()
    let localASREngine = LocalASREngine()
    let clipboardEngine = ClipboardMacroEngine()
    let voiceHUD = FloatingVoiceCapsuleController()
    let microToast = MicroToastController()
    let log = DiagnosticRingLog()

    var onMenuBarNeedsRefresh: (() -> Void)?
    var onDockVisibilityChanged: ((Bool) -> Void)?
    var onMenuBarVisibilityChanged: ((Bool) -> Void)?

    private var seq: UInt8 = 0
    private var manualProfilePinned = false
    @ObservationIgnored private var syncTask: Task<Void, Never>?
    @ObservationIgnored private var companionLease: Task<Void, Never>?
    @ObservationIgnored private var voiceTimeout: Task<Void, Never>?
    @ObservationIgnored private var heldVoiceShortcut: (VoiceHotkey, Bool)?
    @ObservationIgnored private var directVoiceCaptureOwned = false
    @ObservationIgnored private var delayedHotkeyTask: Task<Void, Never>?

    init() {
        self.settings = VibeConfigPersistence.load(VibeAppSettings.self, filename: "settings.json") ?? VibeAppSettings()
        self.mappingStore = VibeConfigPersistence.load(ButtonMappingStore.self, filename: "mappings.json") ?? ButtonMappingStore()
        self.promptStore = VibeConfigPersistence.load(PromptMacroStore.self, filename: "prompts.json") ?? PromptMacroStore()
        settings.feedback.meetingMicMode = false
        // Never allow persisted state to have both Menu Bar and Dock hidden simultaneously.
        if !settings.showMenuBarItem && !settings.showDockIcon {
            settings.showMenuBarItem = true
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
            if let uid = self.selectedMicUID, !inputs.contains(where: { $0.uid == uid }) {
                self.selectedMicUID = nil
            }
            self.currentDefaultMic = currentDefault
            if let notice {
                self.micGuardLastNotice = notice
                self.log.append("MicGuard: \(notice)")
                self.microToast.show(title: "防抢麦守护", detail: notice, tint: .green, enabled: self.settings.showMicroToastHUD)
            }
        }
        micService.onMeterLevel = { [weak self] lv in
            guard let self else { return }
            self.micRMS = lv
            self.micMeterLevel = lv == 0 ? 0 : min(1, max(0, (20 * log10(lv) + 72) / 72))
            if self.isTestingMic { self.micPeakRMS = max(self.micPeakRMS ?? 0, lv) }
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
        micService.start()

        directCapture.onLiveBands = { [weak self] bands in
            Task { @MainActor [weak self] in
                guard let self, self.isDirectVoiceTesting || self.directVoiceCaptureOwned else { return }
                self.voiceHUD.updateLiveBands(bands)
            }
        }

        appObserver.onFrontmostAppChanged = { [weak self] bundleID, appName in
            self?.handleFrontmostAppChanged(bundleID: bundleID, appName: appName)
        }
        appObserver.start()
        refreshPermissions()

        // Probe Apple Metal GPU / CPU accelerator in background and warm-preload active model if downloaded.
        Task { @MainActor [weak self] in
            guard let self else { return }
            let probe = await Task.detached(priority: .utility) {
                LocalASREngine.detectedAcceleratorSummary()
            }.value
            self.localGPUAvailable = probe.gpuAvailable
            self.localEngineBackend = probe.summary
            self.log.append("LocalASR: \(probe.summary) (transcribe.cpp v\(self.localEngineVersion))")

            if self.settings.voiceDeliveryMode == .localOffline && self.settings.localASR.preloadOnStart,
               let activeSpec = LocalASRModelSpec.find(self.settings.localASR.activeModelID),
               LocalASREngine.isDownloaded(activeSpec) {
                await self.loadLocalModel(id: activeSpec.id, silent: true)
            }
        }
    }

    func stopServices() {
        syncTask?.cancel()
        companionLease?.cancel()
        delayedHotkeyTask?.cancel()
        sendCompanionPresence(false)
        releaseVoiceHotkey()
        if directVoiceCaptureOwned || isDirectVoiceTesting {
            _ = directCapture.stopAndDrain()
            directVoiceCaptureOwned = false
            isDirectVoiceTesting = false
        }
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

    var vibeInputs: [AudioInputDeviceSummary] { availableInputMics.filter(\.isVibeRemoteMic) }

    var testMic: AudioInputDeviceSummary? {
        let serial = isSimulatedDevice ? nil : realTransport.serialNumber
        let pid = isSimulatedDevice ? nil : realTransport.productID
        return VibeMicSelection.preferred(in: availableInputMics, selectedUID: selectedMicUID, serial: serial, productID: pid)
    }

    var activeLocalModelSpec: LocalASRModelSpec? {
        LocalASRModelSpec.find(settings.localASR.activeModelID)
    }

    var voiceEngineBadgeText: String {
        switch settings.voiceDeliveryMode {
        case .localOffline:
            if settings.localASR.accelerator == .cpu { return "CPU" }
            return localGPUAvailable ? "Metal" : "CPU"
        case .cloudDirect:
            return "云端"
        case .externalHotkey:
            return "热键"
        }
    }

    var voiceEngineSummaryText: String {
        switch settings.voiceDeliveryMode {
        case .localOffline:
            let modelName = activeLocalModelSpec?.family ?? "GGUF"
            if loadedLocalModelID != nil {
                return "本地 \(voiceEngineBadgeText) · \(modelName) 就绪"
            }
            if let spec = activeLocalModelSpec, LocalASREngine.isDownloaded(spec) {
                return "本地 \(voiceEngineBadgeText) · \(modelName)"
            }
            return "本地离线 · 待下载模型"
        case .cloudDirect:
            return "云端 API · \(settings.cloudASR.provider)"
        case .externalHotkey:
            return "热键 · \(settings.selectedVoiceTool.displayName)"
        }
    }

    var activeProfileDescriptor: AppProfileDescriptor {
        AppProfileDescriptor.builtIn.first(where: { $0.id == activeProfileID }) ?? AppProfileDescriptor.builtIn[0]
    }

    var menuBarSummaryText: String {
        let mode = deviceStatus.connectionMode.rawValue
        let pct = "\(deviceStatus.batteryPercent)%"
        if isSimulatedDevice { return "模拟 · \(mode) · \(pct)" }
        return isHardwareConnected ? "\(mode) · \(pct)" : "遥控器离线"
    }

    /// True only when the ACTUAL frontmost application has `autoFocusComposer` enabled.
    var shouldAutoFocusCurrentApp: Bool {
        guard !activeAppBundleID.isEmpty else { return false }
        return settings.appIntegrations.first(where: { $0.bundleIDs.contains(activeAppBundleID) })?.autoFocusComposer == true
    }

    private var preferredASRInputUID: String? {
        let preferVibe: Bool
        switch settings.voiceDeliveryMode {
        case .localOffline: preferVibe = settings.localASR.preferVibeMic
        case .cloudDirect: preferVibe = settings.cloudASR.preferVibeMic
        case .externalHotkey: preferVibe = true
        }
        guard preferVibe else { return nil }
        return testMic?.uid ?? vibeInputs.first?.uid
    }

    // MARK: - Local Metal GPU & Cloud ASR Operations

    func isLocalModelDownloaded(_ spec: LocalASRModelSpec) -> Bool {
        _ = modelCatalogRevision
        return LocalASREngine.isDownloaded(spec)
    }

    func localModelDiskSizeBytes(_ spec: LocalASRModelSpec) -> Int64 {
        _ = modelCatalogRevision
        return LocalASREngine.fileSizeBytes(for: spec)
    }

    func downloadLocalModel(_ spec: LocalASRModelSpec) {
        modelDownloadError = nil
        modelDownloads[spec.id] = LocalASREngine.DownloadProgress(
            modelID: spec.id,
            downloadedBytes: 0,
            totalBytes: Int64(spec.sizeMB) * 1024 * 1024
        )
        localASREngine.startDownload(
            spec: spec,
            useChinaMirror: settings.localASR.useChinaMirror,
            onProgress: { [weak self] progress in
                Task { @MainActor [weak self] in
                    self?.modelDownloads[progress.modelID] = progress
                }
            },
            onComplete: { [weak self] result in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.modelDownloads.removeValue(forKey: spec.id)
                    self.modelCatalogRevision &+= 1
                    switch result {
                    case .success:
                        self.modelDownloadError = nil
                        self.log.append("LocalASR: downloaded \(spec.filename)")
                        self.microToast.show(title: "模型下载完成", detail: spec.name, tint: .green, enabled: true)
                        await self.loadLocalModel(id: spec.id, silent: false)
                    case let .failure(error):
                        let nsErr = error as NSError
                        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                            self.log.append("LocalASR: download cancelled for \(spec.id)")
                        } else {
                            self.modelDownloadError = error.localizedDescription
                            self.log.append("LocalASR download error: \(error.localizedDescription)")
                            self.microToast.show(title: "模型下载失败", detail: error.localizedDescription, tint: .orange, enabled: true)
                        }
                    }
                    self.onMenuBarNeedsRefresh?()
                }
            }
        )
    }

    func cancelLocalModelDownload(_ modelID: String) {
        localASREngine.cancelDownload(modelID: modelID)
        modelDownloads.removeValue(forKey: modelID)
    }

    func loadLocalModel(id: String, silent: Bool = false) async {
        settings.localASR.activeModelID = id
        saveSettings()
        isLoadingLocalModel = true
        lastASRError = nil
        defer { isLoadingLocalModel = false }

        do {
            let backend = try await localASREngine.loadModel(id: id, accelerator: settings.localASR.accelerator)
            loadedLocalModelID = id
            localEngineBackend = backend
            log.append("LocalASR: hot-loaded \(id) on \(backend)")
            if !silent {
                let name = LocalASRModelSpec.find(id)?.name ?? id
                microToast.show(title: "本地模型已热加载", detail: "\(name) · \(backend)", tint: .green, enabled: true)
            }
        } catch {
            loadedLocalModelID = localASREngine.currentLoadedModelID
            lastASRError = error.localizedDescription
            log.append("LocalASR load error: \(error.localizedDescription)")
            if !silent {
                microToast.show(title: "本地模型加载失败", detail: error.localizedDescription, tint: .orange, enabled: true)
            }
        }
        onMenuBarNeedsRefresh?()
    }

    func unloadLocalModel() {
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.localASREngine.unload()
            self.loadedLocalModelID = nil
            self.log.append("LocalASR: model unloaded from memory")
            self.microToast.show(title: "已释放本地模型内存", detail: "下次语音时自动按需加载", tint: .blue, enabled: self.settings.showMicroToastHUD)
            self.onMenuBarNeedsRefresh?()
        }
    }

    func deleteLocalModel(_ spec: LocalASRModelSpec) {
        do {
            try localASREngine.deleteModel(spec: spec)
            if loadedLocalModelID == spec.id {
                loadedLocalModelID = nil
            }
            modelCatalogRevision &+= 1
            log.append("LocalASR: deleted \(spec.filename)")
            microToast.show(title: "已删除本地模型", detail: spec.name, tint: .orange, enabled: self.settings.showMicroToastHUD)
        } catch {
            modelDownloadError = error.localizedDescription
        }
        onMenuBarNeedsRefresh?()
    }

    func updateLocalAccelerator(_ accelerator: LocalASRAccelerator) {
        settings.localASR.accelerator = accelerator
        saveSettings()
        if let loaded = loadedLocalModelID {
            Task { @MainActor [weak self] in
                await self?.loadLocalModel(id: loaded, silent: false)
            }
        }
    }

    func openModelsFolderInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([LocalASREngine.modelsDirectory])
    }

    func toggleDirectVoiceTest() {
        guard !isTranscribingVoice && !isLoadingLocalModel else { return }
        if isDirectVoiceTesting {
            isDirectVoiceTesting = false
            voiceState = .idle
            stopDirectCaptureAndTranscribe(pasteToFrontmost: false)
            onMenuBarNeedsRefresh?()
            return
        }

        if settings.voiceDeliveryMode == .localOffline {
            guard let spec = activeLocalModelSpec, LocalASREngine.isDownloaded(spec) else {
                lastASRError = "请先下载一个本地 GGUF 模型后再试录。"
                return
            }
        }

        lastASRError = nil
        if let err = directCapture.start(preferredUID: preferredASRInputUID) {
            lastASRError = err
            microToast.show(title: "无法启动拾音", detail: err, tint: .orange, enabled: true)
            return
        }

        isDirectVoiceTesting = true
        voiceState = .streaming
        let telemetry = VoiceTelemetryPayload(voiceState: .streaming, rmsLevel: 80, bands11: Array(repeating: 36, count: 11))
        voiceHUD.update(
            telemetry: telemetry,
            profileName: "本机试录",
            modeName: voiceEngineBadgeText,
            engineBadge: voiceEngineBadgeText,
            enabled: settings.showFloatingVoiceHUD
        )
        onMenuBarNeedsRefresh?()
    }

    func emitVirtualHotkeyDelayed(_ hotkey: VoiceHotkey, delaySeconds: Int = 3) {
        delayedHotkeyTask?.cancel()
        delayedHotkeyCountdown = delaySeconds
        delayedHotkeyTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for remaining in stride(from: delaySeconds, through: 1, by: -1) {
                self.delayedHotkeyCountdown = remaining
                do { try await Task.sleep(for: .seconds(1)) } catch {
                    self.delayedHotkeyCountdown = nil
                    return
                }
            }
            self.delayedHotkeyCountdown = nil
            VoiceHotkeyBridge.tapHotkey(hotkey)
            self.microToast.show(title: "已发送虚拟热键", detail: hotkey.displayString, tint: .green, enabled: true)
        }
    }

    private func startDirectVoiceCaptureForHardware() {
        guard !directVoiceCaptureOwned else { return }
        lastASRError = nil
        if let err = directCapture.start(preferredUID: preferredASRInputUID) {
            lastASRError = err
            microToast.show(title: "语音采集启动失败", detail: err, tint: .orange, enabled: true)
            return
        }
        directVoiceCaptureOwned = true
    }

    private func stopDirectCaptureAndTranscribe(pasteToFrontmost: Bool) {
        directVoiceCaptureOwned = false
        let pcm = directCapture.stopAndDrain()

        // Ignore sub-150ms accidental micro-clicks
        guard pcm.count >= 2400 else {
            voiceHUD.dismissImmediately()
            return
        }

        let mode = settings.voiceDeliveryMode
        let localCfg = settings.localASR
        let cloudCfg = settings.cloudASR
        let hudEnabled = settings.showFloatingVoiceHUD
        let badge = voiceEngineBadgeText

        isTranscribingVoice = true
        voiceHUD.showTranscribing(
            label: mode == .localOffline ? "本地 \(badge) 极速转写中…" : "云端 API 静默转写中…",
            engineBadge: badge,
            enabled: hudEnabled
        )

        Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.isTranscribingVoice = false
                self.voiceHUD.finishTranscribing()
                self.onMenuBarNeedsRefresh?()
            }

            do {
                let text: String
                let latencyMs: Int
                let autoSend: Bool
                let toastPrefix: String

                if mode == .localOffline {
                    let result = try await self.localASREngine.transcribeLocal(pcm16k: pcm, settings: localCfg)
                    text = result.text
                    latencyMs = result.latencyMs
                    autoSend = localCfg.autoSendEnter
                    toastPrefix = "离线已上屏"
                    self.loadedLocalModelID = self.localASREngine.currentLoadedModelID
                    self.localEngineBackend = result.backend
                } else {
                    let result = try await self.localASREngine.transcribeCloud(pcm16k: pcm, settings: cloudCfg)
                    text = result.text
                    latencyMs = result.latencyMs
                    autoSend = cloudCfg.autoSendEnter
                    toastPrefix = "云端已上屏"
                }

                self.lastASRError = nil
                self.lastASRLatencyMs = latencyMs
                self.lastTranscript = text.isEmpty ? "（未检测到有效语音内容）" : text

                guard !text.isEmpty else {
                    self.microToast.show(title: "未识别到语音", detail: "请靠近麦克风重试", tint: .orange, enabled: self.settings.showMicroToastHUD)
                    return
                }

                if pasteToFrontmost {
                    if self.settings.experimentalAutoFocus && self.shouldAutoFocusCurrentApp {
                        _ = ComposerFocusService.ensureComposerFocusedIfNeeded()
                    }
                    let pasted = self.clipboardEngine.insertPrompt(text, autoSendEnter: autoSend)
                    let preview = text.count > 26 ? "\(text.prefix(26))…" : text
                    if pasted {
                        self.microToast.show(
                            title: "\(toastPrefix) · \(latencyMs)ms",
                            detail: preview,
                            tint: .green,
                            enabled: self.settings.showMicroToastHUD
                        )
                    } else {
                        self.microToast.show(
                            title: "已复制到剪贴板 · \(latencyMs)ms",
                            detail: "需开启「辅助功能」才能自动粘贴",
                            tint: .orange,
                            enabled: true
                        )
                    }
                } else {
                    let preview = text.count > 26 ? "\(text.prefix(26))…" : text
                    self.microToast.show(title: "试录完成 · \(latencyMs)ms", detail: preview, tint: .green, enabled: true)
                }
            } catch {
                self.lastASRError = error.localizedDescription
                self.log.append("ASR error: \(error.localizedDescription)")
                self.microToast.show(title: "语音转写失败", detail: error.localizedDescription, tint: .orange, enabled: true)
            }
        }
    }

    // MARK: - Actions & Persistence

    func saveSettings() {
        var persisted = settings
        persisted.feedback.meetingMicMode = false
        VibeConfigPersistence.save(persisted, filename: "settings.json")
        micService.updateGuardConfig(enabled: settings.protectDefaultMic, meetingMicMode: settings.feedback.meetingMicMode)
        onMenuBarNeedsRefresh?()
    }

    func saveMappings(profileID: String? = nil, only changedKey: MappingKey? = nil) {
        VibeConfigPersistence.save(mappingStore, filename: "mappings.json")
        syncMappingsToDevice(profileID: profileID, only: changedKey)
    }

    func savePrompts() {
        VibeConfigPersistence.save(promptStore, filename: "prompts.json")
        let store = promptStore
        synchronize("脱机宏写入与回读") { transport in
            for slot in PromptMacroSlot.allCases {
                let text = store.macro(forSlot: slot)?.hardwareASCIIFallback ?? ""
                guard PromptMacro.isValidHardwareASCII(text) else { throw HardwareConfigError.badResponse }
                let address = Data([0x10, slot.wireMacroID])
                let original = try await transport.request(.readConfig, address)
                guard original.starts(with: address) else { throw HardwareConfigError.badResponse }
                let payload = address + Data(text.utf8)
                if payload != original { try await transport.writePage(payload) }
            }
        }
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

    /// Complete configuration changes in order. Never continue an older job on a newly attached device.
    private func synchronize(_ label: String, allowOfflineReceiver: Bool = false,
                             operation: @escaping @MainActor (IOKitVibeHIDTransport) async throws -> Void) {
        guard realTransport.isConnected, isHardwareConnected || allowOfflineReceiver else {
            lastSyncMessage = "仅保存在本机，遥控器未连接"
            return
        }
        let previous = syncTask
        let session = realTransport.session
        syncTask = Task { @MainActor [weak self] in
            await previous?.value
            guard let self, self.realTransport.session == session, !Task.isCancelled else { return }
            self.lastSyncMessage = "\(label)中…"
            do {
                try await operation(self.realTransport)
                guard session == self.realTransport.session else { return }
                self.lastSyncMessage = "\(label)完成"
            } catch {
                self.lastSyncMessage = error.localizedDescription
                self.log.append("\(label)失败：\(error.localizedDescription)")
                self.microToast.show(title: "\(label)失败", detail: error.localizedDescription, tint: .orange, enabled: self.settings.showMicroToastHUD)
            }
        }
    }

    func syncDSPToDevice() {
        saveSettings()
        let data = settings.audioDSP.encode()
        synchronize("DSP 写入与回读") { try await $0.writeSetting(.audioDSPCfg, data) }
    }

    func syncFeedbackToDevice() {
        saveSettings()
        let requested = settings.feedback
        synchronize("反馈写入与回读") { transport in
            let current = try await transport.request(.feedbackCfg)
            guard let live = FeedbackConfig.decode(current), live.encode() == current else { throw HardwareConfigError.badResponse }
            var merged = requested
            merged.meetingMicMode = live.meetingMicMode
            try await transport.writeSetting(.feedbackCfg, merged.encode())
        }
    }

    var canUseMeetingMic: Bool { isHardwareConnected && deviceStatus.connectionMode == .wiredUSBC }

    func setMeetingMic(_ enabled: Bool) {
        guard canUseMeetingMic else { return }
        synchronize("USB 会议麦切换") { [weak self] transport in
            let current = try await transport.request(.feedbackCfg)
            guard var live = FeedbackConfig.decode(current), live.encode() == current else { throw HardwareConfigError.badResponse }
            live.meetingMicMode = enabled
            try await transport.writeSetting(.feedbackCfg, live.encode())
            self?.transportDidUpdateMeetingMic(enabled)
        }
    }

    func transportDidUpdateMeetingMic(_ enabled: Bool) {
        settings.feedback.meetingMicMode = enabled && canUseMeetingMic
        micService.updateGuardConfig(enabled: settings.protectDefaultMic, meetingMicMode: settings.feedback.meetingMicMode)
        onMenuBarNeedsRefresh?()
    }

    func syncMappingsToDevice(profileID: String? = nil, only changedKey: MappingKey? = nil) {
        let targetID = profileID ?? activeProfileID
        guard let profile = AppProfileDescriptor.builtIn.first(where: { $0.id == targetID }) else { return }
        let store = mappingStore
        let prompts = promptStore
        synchronize("键位写入与回读") { transport in
            var changes = [Data]()
            for source in HardwareMappingPage.all(profile: profile.hardwareProfileIndex) {
                if let changedKey, source.control != changedKey.control || source.layer != changedKey.layer { continue }
                let original = try await transport.request(.readConfig, source.address)
                var page = try HardwareMappingPage.decode(original)
                guard page.address == source.address else { throw HardwareConfigError.badResponse }
                try page.apply(store: store, profileID: targetID, prompts: prompts, only: changedKey)
                if page.payload != original { changes.append(page.payload) }
            }
            for page in changes { try await transport.writePage(page) }
        }
    }

    func readHardwareSettings(profileID: String? = nil) {
        let profiles = AppProfileDescriptor.builtIn.filter { $0.id == "global" || $0.id == profileID }
        synchronize("读取硬件") { [weak self] transport in
            guard let self else { return }
            let dspData = try await transport.request(.audioDSPCfg)
            let fbData = try await transport.request(.feedbackCfg)
            guard let dsp = AudioDSPConfig.decode(dspData), let fb = FeedbackConfig.decode(fbData),
                  dsp.encode() == dspData, fb.encode() == fbData else { throw HardwareConfigError.badResponse }
            // Pull mappings only on explicit request so offline edits survive reconnects.
            if profileID != nil {
                let previousMappings = self.mappingStore
                let previousPrompts = self.promptStore
                var store = previousMappings
                var prompts = previousPrompts
                for slot in PromptMacroSlot.allCases {
                    let address = Data([0x10, slot.wireMacroID])
                    let data = try await transport.request(.readConfig, address)
                    guard data.starts(with: address), let text = String(data: data.dropFirst(2), encoding: .ascii),
                          PromptMacro.isValidHardwareASCII(text) else { throw HardwareConfigError.badResponse }
                    if let idx = prompts.macros.firstIndex(where: { $0.assignedSlot == slot }) {
                        prompts.macros[idx].hardwareASCIIFallback = text
                    }
                }
                for profile in profiles {
                    for source in HardwareMappingPage.all(profile: profile.hardwareProfileIndex) {
                        let raw = try await transport.request(.readConfig, source.address)
                        let page = try HardwareMappingPage.decode(raw)
                        guard page.address == source.address else { throw HardwareConfigError.badResponse }
                        page.read(into: &store, profileID: profile.id, prompts: prompts)
                    }
                }
                guard previousMappings == self.mappingStore, previousPrompts == self.promptStore else {
                    throw HardwareConfigError.mismatch
                }
                self.mappingStore = store
                self.promptStore = prompts
                VibeConfigPersistence.save(store, filename: "mappings.json")
                VibeConfigPersistence.save(prompts, filename: "prompts.json")
            }
            self.settings.audioDSP = dsp
            self.settings.feedback = fb
            self.settings.handedness = fb.mirrorLeftHand ? .leftMirrored : .rightDefault
            self.saveSettings()
        }
    }

    private func activateProfile(_ index: UInt8) {
        if isSimulatedDevice {
            mockTransport.sendPacket(VendorHIDPacket(command: .setActiveProfile, payload: Data([index])))
            return
        }
        synchronize("切换配置") { transport in
            let ack = try await transport.request(.setActiveProfile, Data([index]))
            guard ack == Data([0]) else { throw HardwareConfigError.rejected }
        }
    }

    private func startCompanionLease() {
        companionLease?.cancel()
        let session = realTransport.session
        companionLease = Task { @MainActor [weak self] in
            while !Task.isCancelled, self?.realTransport.session == session, self?.isHardwareConnected == true {
                self?.sendCompanionPresence(true)
                do { try await Task.sleep(for: .seconds(10)) } catch { break }
            }
        }
    }

    private func sendCompanionPresence(_ present: Bool) {
        guard realTransport.isConnected else { return }
        seq &+= 1
        realTransport.sendPacket(VendorHIDPacket(command: .liveInputEvent, sequence: seq, payload: Data([present ? 1 : 0])))
    }

    func switchProfileManually(_ profileID: String) {
        activeProfileID = profileID
        manualProfilePinned = true
        let desc = activeProfileDescriptor
        activateProfile(desc.hardwareProfileIndex)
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
        synchronize("开启配对", allowOfflineReceiver: true) { [weak self] transport in
            let reply = try await transport.request(.pairingCtrl, Data([1]))
            guard reply.count == 7, reply[0] == 1, reply[1] == 1 else { throw HardwareConfigError.rejected }
            guard let self else { return }
            let hint = self.deviceStatus.connectionMode == .wiredUSBC
                ? "请在接收器上开启配对后切换到无线档"
                : "60 秒内，在 2.4G 档按住 Fn + OK + K2 三秒"
            self.microToast.show(title: "2.4G 重配对", detail: hint, tint: .orange, enabled: true)
        }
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
        guard isSimulatedDevice else {
            microToast.show(title: "实机已接入", detail: "按下语音键可测试悬浮窗", tint: .blue, enabled: true)
            return
        }
        if isSimulatingVoiceHUD {
            isSimulatingVoiceHUD = false
            mockTransport.stopSimulatedVoice()
        } else {
            isSimulatingVoiceHUD = true
            mockTransport.startSimulatedVoice(handsFree: handsFree)
        }
    }

    func runMicTest() {
        guard !voiceState.isActive else {
            micTestError = "请先结束当前语音输入。"
            return
        }
        guard let target = testMic else {
            micTestError = vibeMicDetected ? "请选择要测试的 Vibe Remote Mic。" : "未检测到 Vibe Remote Mic。"
            return
        }
        micPeakRMS = nil
        micTestError = nil
        micService.runShortMicLevelTest(uid: target.uid)
    }

    func stopMicTest() {
        if isTestingMic { micService.stopMicLevelTest() }
    }

    func refreshPermissions() {
        permissions = PermissionService.currentSnapshot()
    }

    func refreshAudioDevices() {
        micService.refreshAndGuard()
    }

    func triggerPromptMacro(_ macro: PromptMacro) {
        if settings.experimentalAutoFocus && shouldAutoFocusCurrentApp {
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
                activateProfile(idx)
                microToast.show(title: "Profile · \(match.name)", detail: "已自动切层", tint: .blue, enabled: settings.showMicroToastHUD)
                onMenuBarNeedsRefresh?()
            }
        } else if !manualProfilePinned && activeProfileID != "global" {
            activeProfileID = "global"
            activateProfile(0)
            onMenuBarNeedsRefresh?()
        }
    }

    // MARK: - VibeDeviceTransportDelegate

    func transportDidUpdateStatus(_ status: DeviceStatusPayload, isSimulated: Bool) {
        if !isSimulated && mockTransport.isConnected {
            mockTransport.stop()
            isSimulatingVoiceHUD = false
        }
        let wasOnline = isHardwareConnected
        deviceStatus = status
        isSimulatedDevice = isSimulated
        isHardwareConnected = !isSimulated && status.connectionMode != .disconnected
        if !wasOnline && isHardwareConnected {
            startCompanionLease()
            readHardwareSettings()
            if manualProfilePinned || !activeAppBundleID.isEmpty {
                activateProfile(activeProfileDescriptor.hardwareProfileIndex)
            } else if let match = AppProfileDescriptor.builtIn.first(where: { $0.hardwareProfileIndex == status.activeProfileIndex }) {
                activeProfileID = match.id
            }
        } else if wasOnline && !isHardwareConnected {
            companionLease?.cancel()
            transportDidUpdateMeetingMic(false)
            releaseVoiceHotkey()
            lastSyncMessage = "遥控器离线"
        }
        onMenuBarNeedsRefresh?()
    }

    func transportDidDisconnect(isSimulated: Bool) {
        if !isSimulated {
            companionLease?.cancel()
            syncTask?.cancel()
            releaseVoiceHotkey()
            livePressedControl = nil
            lastSyncMessage = "设备已断开"
            isHardwareConnected = false
            transportDidUpdateMeetingMic(false)
            isSimulatedDevice = true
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
            guard !isTestingMic && !suppressTestPTT else { return }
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

    private func releaseVoiceHotkey() {
        voiceTimeout?.cancel()
        voiceTimeout = nil
        suppressTestPTT = false
        if directVoiceCaptureOwned {
            stopDirectCaptureAndTranscribe(pasteToFrontmost: true)
        }
        if let (hotkey, toggle) = heldVoiceShortcut {
            VoiceHotkeyBridge.triggerVoiceStop(hotkey: hotkey, tapToToggle: toggle)
            heldVoiceShortcut = nil
        }
        voiceState = .idle
        if !isTranscribingVoice {
            voiceHUD.dismissImmediately()
        }
    }

    func transportDidReceiveVoiceTelemetry(_ telemetry: VoiceTelemetryPayload) {
        // A test press may outlast the meter. Do not start dictation halfway through it.
        if isTestingMic || suppressTestPTT {
            suppressTestPTT = telemetry.voiceState.isActive
            voiceTimeout?.cancel()
            if suppressTestPTT {
                voiceTimeout = Task { @MainActor [weak self] in
                    do { try await Task.sleep(for: .seconds(1)) } catch { return }
                    self?.suppressTestPTT = false
                }
            }
            return
        }
        if isDirectVoiceTesting { return }

        let wasActive = voiceState.isActive
        voiceState = telemetry.voiceState

        if telemetry.voiceState.isActive && isHardwareConnected && !isSimulatingVoiceHUD {
            if !wasActive {
                switch settings.voiceDeliveryMode {
                case .localOffline, .cloudDirect:
                    startDirectVoiceCaptureForHardware()
                case .externalHotkey:
                    if settings.experimentalAutoFocus && shouldAutoFocusCurrentApp {
                        _ = ComposerFocusService.ensureComposerFocusedIfNeeded()
                    }
                    let hotkey = settings.primaryVoiceHotkey
                    let toggle = settings.tapToToggleVoiceHotkey
                    if VoiceHotkeyBridge.triggerVoiceStart(hotkey: hotkey, tapToToggle: toggle) {
                        heldVoiceShortcut = (hotkey, toggle)
                    } else {
                        microToast.show(title: "未触发语音快捷键", detail: "请开启辅助功能权限", tint: .orange, enabled: true)
                    }
                }
            }
            // Recover even if the last (Idle) telemetry frame is lost over ESP-NOW.
            voiceTimeout?.cancel()
            voiceTimeout = Task { @MainActor [weak self] in
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                self?.releaseVoiceHotkey()
                self?.onMenuBarNeedsRefresh?()
            }
        } else if !telemetry.voiceState.isActive {
            releaseVoiceHotkey()
        }

        if !isTranscribingVoice {
            voiceHUD.update(
                telemetry: telemetry,
                profileName: activeProfileDescriptor.name,
                modeName: deviceStatus.connectionMode.rawValue,
                engineBadge: voiceEngineBadgeText,
                enabled: settings.showFloatingVoiceHUD
            )
        }
        if wasActive != telemetry.voiceState.isActive {
            onMenuBarNeedsRefresh?()
        }
    }

    func transportDidReceiveLiveInput(_ event: LiveInputEventPayload) {
        switch event.phase {
        case .pressed:
            livePressedControl = event.control
        case .rotatedCW, .rotatedCCW:
            livePressedControl = event.control
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                if self?.livePressedControl == event.control { self?.livePressedControl = nil }
            }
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
