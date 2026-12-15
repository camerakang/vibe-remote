import SwiftUI
import VibeRemoteCore

private struct CloudProviderPreset: Identifiable {
    let id: String
    let name: String
    let badge: String
    let endpoint: String
    let model: String
    let hint: String

    static let presets: [CloudProviderPreset] = [
        CloudProviderPreset(
            id: "siliconflow",
            name: "硅基流动 · SenseVoiceSmall",
            badge: "中文极速 / 免费额度",
            endpoint: "https://api.siliconflow.cn/v1/audio/transcriptions",
            model: "FunAudioLLM/SenseVoiceSmall",
            hint: "国内直连毫秒级中英混排，几乎零延迟"
        ),
        CloudProviderPreset(
            id: "groq",
            name: "Groq · Whisper Large v3 Turbo",
            badge: "超低延迟",
            endpoint: "https://api.groq.com/openai/v1/audio/transcriptions",
            model: "whisper-large-v3-turbo",
            hint: "海外极速推理，英文与代码术语准确率极高"
        ),
        CloudProviderPreset(
            id: "openai",
            name: "OpenAI · GPT-4o Mini Transcribe",
            badge: "官方兼容",
            endpoint: "https://api.openai.com/v1/audio/transcriptions",
            model: "gpt-4o-mini-transcribe",
            hint: "支持所有 OpenAI 协议中转站"
        ),
        CloudProviderPreset(
            id: "local",
            name: "外部本地 HTTP (whisper-server)",
            badge: "自建免 Key",
            endpoint: "http://127.0.0.1:8080/v1/audio/transcriptions",
            model: "whisper-1",
            hint: "连接本机独立运行的 OpenAI 兼容语音服务"
        ),
    ]
}

struct VoiceToolsView: View {
    @Bindable var controller: CompanionController
    @State private var showHotkeySheet = false

    private var mode: VoiceDeliveryMode { controller.settings.voiceDeliveryMode }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "语音识别引擎与防串台配置",
                subtitle: "原生内嵌 transcribe.cpp (Apple Metal GPU) 本地极速推理，也支持云端 API 静默直出或零冲突 F19 热键桥接"
            ) {
                HStack(spacing: 8) {
                    Button(controller.isSimulatingVoiceHUD ? "停止 HUD 演示" : "预览语音胶囊") {
                        controller.toggleSimulatedVoiceHUD()
                    }
                    .controlSize(.small)

                    Button("试说引导") {
                        controller.presentOnboarding(startStep: 2)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            // Top 3 Delivery Mode Selector Cards
            HStack(alignment: .top, spacing: 10) {
                modeCard(
                    target: .localOffline,
                    icon: "cpu.fill",
                    tint: .green,
                    badge: mode == .localOffline ? "主力推荐" : "100% 离线",
                    title: "本地离线极速 (GGUF)",
                    desc: "内嵌 transcribe.cpp 直跑 SenseVoice / Qwen3-ASR，Apple Silicon Metal GPU 加速，零联网零弹窗。"
                )
                modeCard(
                    target: .cloudDirect,
                    icon: "cloud.fill",
                    tint: .accentColor,
                    badge: mode == .cloudDirect ? "已启用" : "OpenAI 协议",
                    title: "云端 API 静默直出",
                    desc: "直连硅基流动 / Groq / OpenAI 接口，不弹第三方悬浮窗，无损剪贴板静默落字。"
                )
                modeCard(
                    target: .externalHotkey,
                    icon: "keyboard.fill",
                    tint: .orange,
                    badge: mode == .externalHotkey ? "已启用" : "兼容第三方",
                    title: "零冲突热键桥接",
                    desc: "驱动豆包 / 微信输入法 / Wispr Flow / Superwhisper，内置 F19–F20 零冲突虚拟键。"
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            switch mode {
            case .localOffline:
                localOfflineSection
            case .cloudDirect:
                cloudDirectSection
            case .externalHotkey:
                externalHotkeySection
            }
        }
        .sheet(isPresented: $showHotkeySheet) {
            hotkeyPickerSheet
        }
    }

    // MARK: - Mode Selector Card

    private func modeCard(
        target: VoiceDeliveryMode,
        icon: String,
        tint: Color,
        badge: String,
        title: String,
        desc: String
    ) -> some View {
        let selected = (mode == target)
        return Button {
            withAnimation(.easeInOut(duration: 0.16)) {
                controller.settings.voiceDeliveryMode = target
                controller.saveSettings()
            }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                    Spacer()
                    StatusBadge(text: badge, tint: selected ? tint : .secondary)
                }
                Text(title)
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(.primary)
                Text(desc)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(selected ? tint.opacity(0.10) : Color(nsColor: .controlBackgroundColor))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(selected ? tint.opacity(0.75) : Color.primary.opacity(0.08), lineWidth: selected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - 1. Local Offline Metal GPU GGUF Section

    private var localOfflineSection: some View {
        let activeDownloaded = controller.activeLocalModelSpec.map { controller.isLocalModelDownloaded($0) } ?? false

        return VStack(alignment: .leading, spacing: 12) {
            // Toolbar Header
            GroupedCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text("本地 GGUF 模型管理（进程内 transcribe.cpp · 零 Python 依赖）")
                                    .font(.system(size: 12.5, weight: .bold))
                                StatusBadge(
                                    text: controller.localGPUAvailable ? "Metal GPU 就绪" : "CPU 模式",
                                    tint: controller.localGPUAvailable ? .green : .secondary
                                )
                            }
                            Text("计算后端：\(controller.localEngineBackend) · 模型存放：~/Library/Application Support/VibeRemote/models")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()

                        Button {
                            controller.openModelsFolderInFinder()
                        } label: {
                            Image(systemName: "folder")
                        }
                        .controlSize(.small)
                        .help("在 Finder 中打开模型目录")

                        if controller.loadedLocalModelID != nil {
                            Button("释放内存") {
                                controller.unloadLocalModel()
                            }
                            .controlSize(.small)
                        }

                        Button {
                            controller.toggleDirectVoiceTest()
                        } label: {
                            HStack(spacing: 5) {
                                if controller.isLoadingLocalModel || controller.isTranscribingVoice {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: controller.isDirectVoiceTesting ? "stop.fill" : "mic.fill")
                                }
                                Text(directTestButtonTitle(local: true))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(controller.isDirectVoiceTesting ? .red : .accentColor)
                        .controlSize(.small)
                        .disabled(controller.isLoadingLocalModel || controller.isTranscribingVoice || !activeDownloaded)
                    }

                    HStack(spacing: 10) {
                        Text("下载镜像源")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: Binding(
                            get: { controller.settings.localASR.useChinaMirror },
                            set: { controller.settings.localASR.useChinaMirror = $0; controller.saveSettings() }
                        )) {
                            Text("国内镜像 hf-mirror（推荐）").tag(true)
                            Text("HuggingFace 官方").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        Spacer()
                    }

                    if let dlErr = controller.modelDownloadError {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(dlErr).font(.system(size: 11.5)).foregroundStyle(.primary)
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
                    }

                    // 2x2 GGUF Model Catalog
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        ForEach(LocalASRModelSpec.catalog) { spec in
                            modelCatalogCard(spec)
                        }
                    }

                    transcriptResultBanner
                }
            }

            // Local Inference & Silent Paste Options
            Text("本地推理与静默上屏选项")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Apple Silicon 计算加速后端")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("默认自动优先使用 Metal GPU 加速推理；切换后自动热重载当前模型。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.settings.localASR.accelerator },
                        set: { controller.updateLocalAccelerator($0) }
                    )) {
                        ForEach(LocalASRAccelerator.allCases) { accel in
                            Text(accel.displayName).tag(accel)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                Divider().padding(.leading, 14)

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认识别语言")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("SenseVoice / Qwen3-ASR 指定中文时同样原生支持中英代码术语混说。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: Binding(
                        get: { controller.settings.localASR.language },
                        set: { controller.settings.localASR.language = $0; controller.saveSettings() }
                    )) {
                        Text("中文（含中英代码混说）").tag("zh")
                        Text("自动识别 (Auto)").tag("")
                        Text("English").tag("en")
                        Text("粤语").tag("yue")
                        Text("日本語").tag("ja")
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)

                Divider().padding(.leading, 14)

                optionToggleRow(
                    title: "自动输出标点、大小写与数字规范化 (ITN)",
                    subtitle: "开启后“二零二六年”自动转为“2026年”并补全自然逗号句号。",
                    isOn: Binding(
                        get: { controller.settings.localASR.enableITN },
                        set: { controller.settings.localASR.enableITN = $0; controller.saveSettings() }
                    )
                )

                Divider().padding(.leading, 14)

                optionToggleRow(
                    title: "启动后后台自动热加载模型",
                    subtitle: "提前 mmap 进统一内存，首次按下遥控器即可毫秒级响应无冷启动等待。",
                    isOn: Binding(
                        get: { controller.settings.localASR.preloadOnStart },
                        set: { controller.settings.localASR.preloadOnStart = $0; controller.saveSettings() }
                    )
                )

                Divider().padding(.leading, 14)

                optionToggleRow(
                    title: "优先直采 Vibe Remote 硬件麦克风",
                    subtitle: "通过 CoreAudio 直连硬件 UAC 1.0 麦，绝不改动系统默认会议麦；拔出硬件自动回退默认麦。",
                    isOn: Binding(
                        get: { controller.settings.localASR.preferVibeMic },
                        set: { controller.settings.localASR.preferVibeMic = $0; controller.saveSettings() }
                    )
                )

                Divider().padding(.leading, 14)

                optionToggleRow(
                    title: "静默粘贴完成后自动按回车发送",
                    subtitle: "通过剪贴板无损粘贴到目标 AI 输入框后自动发送 Return 键，粘贴后还原原剪贴板。",
                    isOn: Binding(
                        get: { controller.settings.localASR.autoSendEnter },
                        set: { controller.settings.localASR.autoSendEnter = $0; controller.saveSettings() }
                    )
                )
            }
        }
    }

    private func modelCatalogCard(_ spec: LocalASRModelSpec) -> some View {
        let isLoaded = controller.loadedLocalModelID == spec.id
        let isSelected = controller.settings.localASR.activeModelID == spec.id
        let isDownloaded = controller.isLocalModelDownloaded(spec)
        let dlProgress = controller.modelDownloads[spec.id]
        let diskBytes = controller.localModelDiskSizeBytes(spec)

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(spec.name)
                            .font(.system(size: 12.5, weight: .bold))
                            .lineLimit(1)
                        if spec.recommended && !isLoaded {
                            StatusBadge(text: "首选", tint: .green)
                        }
                    }
                    Text("\(spec.sizeMB) MB · \(spec.speedHint)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 4)
                if isLoaded {
                    StatusBadge(text: "热加载就绪", tint: .green)
                } else if let dl = dlProgress {
                    StatusBadge(text: "下载中 \(Int((dl.fraction * 100).rounded()))%", tint: .orange)
                } else if isDownloaded {
                    StatusBadge(text: "已下载", tint: .accentColor)
                } else {
                    StatusBadge(text: "未下载", tint: .secondary)
                }
            }

            Text(spec.description)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)

            Text("语种：\(spec.languages)")
                .font(.system(size: 10))
                .foregroundStyle(.tertiary)
                .lineLimit(1)

            Spacer(minLength: 2)

            if let dl = dlProgress {
                VStack(spacing: 5) {
                    ProgressView(value: dl.fraction)
                        .progressViewStyle(.linear)
                    HStack {
                        Text(String(format: "%.1f / %.1f MB", Double(dl.downloadedBytes) / 1_048_576.0, Double(dl.totalBytes) / 1_048_576.0))
                            .font(.system(size: 10.5, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("取消") {
                            controller.cancelLocalModelDownload(spec.id)
                        }
                        .controlSize(.mini)
                    }
                }
            } else if isDownloaded {
                HStack(spacing: 6) {
                    Text(String(format: "磁盘 %.1f MB", Double(diskBytes) / 1_048_576.0))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(isLoaded ? "重新加载" : "启用并热加载") {
                        Task { await controller.loadLocalModel(id: spec.id, silent: false) }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(isLoaded ? .secondary : .accentColor)
                    .controlSize(.small)
                    .disabled(controller.isLoadingLocalModel)

                    Button {
                        controller.deleteLocalModel(spec)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .controlSize(.small)
                    .help("删除此模型文件")
                }
            } else {
                HStack {
                    Text(spec.filename)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("一键下载 (\(spec.sizeMB)MB)") {
                        controller.downloadLocalModel(spec)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isLoaded ? Color.green.opacity(0.08) : Color(nsColor: .windowBackgroundColor).opacity(0.65))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isLoaded ? Color.green.opacity(0.65) : (isSelected ? Color.accentColor.opacity(0.45) : Color.primary.opacity(0.08)),
                    lineWidth: isLoaded ? 1.4 : 1
                )
        )
    }

    // MARK: - 2. Cloud Direct OpenAI-Compatible API Section

    private var cloudDirectSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            GroupedCard {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("云端 OpenAI 兼容语音识别接口")
                                .font(.system(size: 12.5, weight: .bold))
                            Text("按下 PTT 直采音频并异步 POST，静默粘贴上屏，绝不弹出第三方听写框。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            controller.toggleDirectVoiceTest()
                        } label: {
                            HStack(spacing: 5) {
                                if controller.isTranscribingVoice {
                                    ProgressView().controlSize(.mini)
                                } else {
                                    Image(systemName: controller.isDirectVoiceTesting ? "stop.fill" : "mic.fill")
                                }
                                Text(directTestButtonTitle(local: false))
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(controller.isDirectVoiceTesting ? .red : .accentColor)
                        .controlSize(.small)
                        .disabled(controller.isTranscribingVoice)
                    }

                    // Provider Presets Grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                        ForEach(CloudProviderPreset.presets) { preset in
                            let active = controller.settings.cloudASR.provider == preset.id
                            Button {
                                controller.settings.cloudASR.provider = preset.id
                                controller.settings.cloudASR.endpoint = preset.endpoint
                                controller.settings.cloudASR.model = preset.model
                                controller.saveSettings()
                            } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(preset.name)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Spacer()
                                        StatusBadge(text: preset.badge, tint: active ? .accentColor : .secondary)
                                    }
                                    Text(preset.hint)
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                .padding(9)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(active ? Color.accentColor.opacity(0.10) : Color(nsColor: .windowBackgroundColor).opacity(0.6))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(active ? Color.accentColor.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    // Credentials & Endpoint Form
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("API Endpoint URL").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                TextField("https://api.siliconflow.cn/v1/audio/transcriptions", text: Binding(
                                    get: { controller.settings.cloudASR.endpoint },
                                    set: { controller.settings.cloudASR.endpoint = $0; controller.saveSettings() }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text(controller.settings.cloudASR.provider == "local" ? "API Key（本地服务可留空）" : "API Key（仅存本机）")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                SecureField("sk-...", text: Binding(
                                    get: { controller.settings.cloudASR.apiKey },
                                    set: { controller.settings.cloudASR.apiKey = $0; controller.saveSettings() }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            }
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("模型名称 (model)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                TextField("FunAudioLLM/SenseVoiceSmall", text: Binding(
                                    get: { controller.settings.cloudASR.model },
                                    set: { controller.settings.cloudASR.model = $0; controller.saveSettings() }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5, design: .monospaced))
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("主要语种").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                Picker("", selection: Binding(
                                    get: { controller.settings.cloudASR.language },
                                    set: { controller.settings.cloudASR.language = $0; controller.saveSettings() }
                                )) {
                                    Text("中文（含中英混说）").tag("zh")
                                    Text("English").tag("en")
                                    Text("自动识别").tag("")
                                }
                                .labelsHidden()
                                .frame(width: 150)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("术语词库提示 (prompt)").font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                                TextField("如 T3 Code, SwiftUI, Metal", text: Binding(
                                    get: { controller.settings.cloudASR.prompt },
                                    set: { controller.settings.cloudASR.prompt = $0; controller.saveSettings() }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                            }
                        }
                    }

                    transcriptResultBanner
                }
            }

            GroupedCard(padding: 0) {
                optionToggleRow(
                    title: "优先直采 Vibe Remote 硬件麦克风",
                    subtitle: "不改动系统默认输入设备；拔出硬件自动使用 MacBook 麦克风。",
                    isOn: Binding(
                        get: { controller.settings.cloudASR.preferVibeMic },
                        set: { controller.settings.cloudASR.preferVibeMic = $0; controller.saveSettings() }
                    )
                )
                Divider().padding(.leading, 14)
                optionToggleRow(
                    title: "静默粘贴完成后自动按回车发送",
                    subtitle: "适用于 AI 对话框免手直发；粘贴后自动还原原剪贴板。",
                    isOn: Binding(
                        get: { controller.settings.cloudASR.autoSendEnter },
                        set: { controller.settings.cloudASR.autoSendEnter = $0; controller.saveSettings() }
                    )
                )
            }
        }
    }

    // MARK: - 3. External Hotkey Bridge Section

    private var externalHotkeySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                GroupedCard {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("零冲突语音触发快捷键")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            StatusBadge(text: controller.settings.primaryVoiceHotkey.isModifierOnly ? "修饰键模式" : "组合键 / 功能键", tint: .orange)
                        }
                        Text(controller.settings.primaryVoiceHotkey.displayString)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                        Toggle("点按模式（开始/结束各点按一次快捷键）", isOn: Binding(
                            get: { controller.settings.tapToToggleVoiceHotkey },
                            set: { controller.settings.tapToToggleVoiceHotkey = $0; controller.saveSettings() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))

                        HStack(spacing: 8) {
                            Button("选择快捷键…") { showHotkeySheet = true }
                                .controlSize(.small)

                            Button(controller.delayedHotkeyCountdown.map { "\($0) 秒后发送虚拟热键…" } ?? "3 秒后发送虚拟热键（方便录入 F19）") {
                                controller.emitVirtualHotkeyDelayed(controller.settings.primaryVoiceHotkey, delaySeconds: 3)
                            }
                            .controlSize(.small)
                            .disabled(controller.delayedHotkeyCountdown != nil)
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }

                GroupedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("当前桥接工具")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            StatusBadge(text: controller.settings.selectedVoiceTool.displayName, tint: .green)
                        }
                        Text("推荐使用 F19 / F20 虚拟键，与任何 IDE 或浏览器零冲突。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Text("并在工具的麦克风设置中选择「自动检测」或「Vibe Remote Mic」。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Spacer(minLength: 4)
                        if controller.settings.selectedVoiceTool == .wechatIME {
                            Toggle("已开启「快捷键全局生效」（防 IDE 丢焦点）", isOn: Binding(
                                get: { controller.settings.wechatGlobalHotkeyEnabled },
                                set: { controller.settings.wechatGlobalHotkeyEnabled = $0; controller.saveSettings() }
                            ))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .font(.system(size: 11))
                        } else {
                            Text("触发模式：\(controller.settings.audioDSP.pttMode.displayName)（可在「我的设备」切换）")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            Text("支持的第三方语音工具（点击切换）")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(VoiceToolID.allCases) { tool in
                    let selected = controller.settings.selectedVoiceTool == tool
                    Button {
                        controller.settings.selectedVoiceTool = tool
                        controller.saveSettings()
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(tool.displayName)
                                    .font(.system(size: 12.5, weight: .bold))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selected {
                                    StatusBadge(text: "当前使用", tint: .green)
                                }
                            }
                            Text(tool.summary)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.leading)
                                .lineLimit(2)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(selected ? Color.green.opacity(0.08) : Color(nsColor: .controlBackgroundColor))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(selected ? Color.green.opacity(0.65) : Color.primary.opacity(0.08), lineWidth: selected ? 1.4 : 1)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    // MARK: - Shared Helpers

    @ViewBuilder
    private var transcriptResultBanner: some View {
        if controller.lastTranscript != nil || controller.lastASRError != nil {
            let isError = controller.lastASRError != nil
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(isError ? "最近一次语音转写异常" : "最近一次识别结果")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isError ? .orange : .green)
                    Spacer()
                    if !isError, let ms = controller.lastASRLatencyMs {
                        Text("推理耗时 \(ms) ms · \(controller.voiceEngineBadgeText)")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.green)
                    }
                }
                Text(controller.lastASRError ?? controller.lastTranscript ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(isError ? Color.orange.opacity(0.10) : Color.green.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(isError ? Color.orange.opacity(0.45) : Color.green.opacity(0.35), lineWidth: 1)
            )
        }
    }

    private func directTestButtonTitle(local: Bool) -> String {
        if controller.isLoadingLocalModel { return "加载模型中…" }
        if controller.isTranscribingVoice { return local ? "本地推理中…" : "云端转写中…" }
        if controller.isDirectVoiceTesting { return local ? "停止并离线转写" : "停止并转写" }
        return local ? "离线试录一句" : "试录一句"
    }

    private func optionToggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Toggle("", isOn: isOn)
                .toggleStyle(.switch)
                .labelsHidden()
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8.5)
    }

    private var hotkeyPickerSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("选择语音触发快捷键")
                .font(.system(size: 15, weight: .bold))
            Text("优先推荐零冲突虚拟键 F19 / F20；点击「3 秒后发送虚拟热键」可直接录入到豆包或微信输入法。")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)

            ForEach(VoiceHotkey.presets, id: \.displayString) { preset in
                Button {
                    controller.settings.primaryVoiceHotkey = preset
                    controller.saveSettings()
                    showHotkeySheet = false
                } label: {
                    HStack {
                        Text(preset.displayString)
                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                        Spacer()
                        if controller.settings.primaryVoiceHotkey == preset {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }

            HStack {
                Spacer()
                Button("关闭") { showHotkeySheet = false }
            }
        }
        .padding(18)
        .frame(width: 400)
    }
}
