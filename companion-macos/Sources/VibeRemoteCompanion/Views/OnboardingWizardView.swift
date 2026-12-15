import SwiftUI
import VibeRemoteCore

struct OnboardingWizardView: View {
    @Bindable var controller: CompanionController
    var initialStep: Int = 0
    @Environment(\.dismiss) private var dismiss
    @State private var step = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 10) {
                BrandGlyphView(size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Vibe Remote 快速设置（步骤 \(step + 1) / 3）")
                        .font(.system(size: 15, weight: .bold))
                    Text("专为 Vibe Coding 硬件定制，无需虚拟声卡驱动，30 秒完成配置")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            Divider()

            Group {
                if step == 0 {
                    step1Connect
                } else if step == 1 {
                    step2Permissions
                } else {
                    step3VoiceTest
                }
            }
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)

            Divider()

            HStack {
                if step > 0 {
                    Button("上一步") { step -= 1 }
                }
                Spacer()
                Button("跳过") {
                    controller.settings.completedOnboarding = true
                    controller.saveSettings()
                    dismiss()
                }
                .foregroundStyle(.secondary)
                if step < 2 {
                    Button("下一步") { step += 1 }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("完成并进入 Vibe Remote") {
                        controller.settings.completedOnboarding = true
                        controller.saveSettings()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(22)
        .frame(width: 540)
        .onAppear {
            step = max(0, min(2, initialStep))
        }
        .task(id: step) {
            // Poll permissions at 1 Hz ONLY while on Step 2 so badges flip green live.
            guard step == 1 else { return }
            while !Task.isCancelled {
                controller.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var step1Connect: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("1. 插入超窄 2.4G 接收器或 Type-C 线")
                .font(.system(size: 14, weight: .bold))
            Text("将超窄 USB-C 接收器插入 Mac（绝不阻挡相邻雷电口），把遥控器右上侧滑钮拨至 2.4G 即可免驱识别。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            GroupedCard {
                HStack(spacing: 12) {
                    VibeRemoteHardwareView(
                        width: 52,
                        handedness: controller.settings.handedness,
                        connectionMode: controller.deviceStatus.connectionMode
                    )
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(controller.isHardwareConnected ? Color.green : Color.accentColor)
                                .frame(width: 8, height: 8)
                            Text(controller.isSimulatedDevice ? "当前为模拟联调态（实机插入后自动切真机）" : "已连接 Vibe Remote")
                                .font(.system(size: 12.5, weight: .semibold))
                        }
                        Text("连接方式：\(controller.deviceStatus.connectionMode.displayName) · 电量 \(controller.deviceStatus.batteryPercent)%")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        Picker("握持习惯", selection: Binding(
                            get: { controller.settings.handedness },
                            set: { controller.setHandedness($0) }
                        )) {
                            Text("右手默认（右 PTT / 左 Fn）").tag(Handedness.rightDefault)
                            Text("左手镜像（左 PTT / 右 Fn）").tag(Handedness.leftMirrored)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .padding(.top, 4)
                    }
                }
            }
        }
    }

    private var step2Permissions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("2. 授权系统权限与开启防抢麦")
                .font(.system(size: 14, weight: .bold))
            Text("仅需辅助功能与输入监控，无需安装任何虚拟麦克风驱动。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                HStack {
                    Text("辅助功能（聚焦输入框 & 中文宏）").font(.system(size: 12, weight: .medium))
                    Spacer()
                    StatusBadge(text: controller.permissions.accessibilityGranted ? "已开启" : "未开启", tint: controller.permissions.accessibilityGranted ? .green : .orange)
                    Button("前往开启") { PermissionService.promptAccessibility() }.controlSize(.small)
                }
                .padding(10)
                Divider()
                HStack {
                    Text("输入监控（读取复合按键事件）").font(.system(size: 12, weight: .medium))
                    Spacer()
                    StatusBadge(text: controller.permissions.inputMonitoringGranted ? "已开启" : "未开启", tint: controller.permissions.inputMonitoringGranted ? .green : .orange)
                    Button("前往开启") { PermissionService.promptInputMonitoring() }.controlSize(.small)
                }
                .padding(10)
                Divider()
                HStack {
                    Text("麦克风访问（本地 Metal GPU 离线语音识别）").font(.system(size: 12, weight: .medium))
                    Spacer()
                    StatusBadge(text: controller.permissions.microphoneGranted ? "已开启" : "未开启", tint: controller.permissions.microphoneGranted ? .green : .orange)
                    Button(controller.permissions.microphoneGranted ? "系统设置" : "前往授权") { PermissionService.promptMicrophone() }.controlSize(.small)
                }
                .padding(10)
                Divider()
                HStack {
                    Toggle("开启「防劫持系统默认麦克风」（防止飞书/Zoom 会议静音）", isOn: Binding(
                        get: { controller.settings.protectDefaultMic },
                        set: { controller.settings.protectDefaultMic = $0; controller.saveSettings() }
                    ))
                    .font(.system(size: 12, weight: .medium))
                }
                .padding(10)
            }
        }
    }

    private var step3VoiceTest: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("3. 选择语音识别引擎并体验胶囊 HUD")
                .font(.system(size: 14, weight: .bold))
            Text("推荐使用内置 Apple Metal GPU 本地离线 GGUF 模型（零联网零弹窗），也可随时切至云端 API 或零冲突 F19 热键桥接。")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            Picker("语音模式", selection: Binding(
                get: { controller.settings.voiceDeliveryMode },
                set: { controller.settings.voiceDeliveryMode = $0; controller.saveSettings() }
            )) {
                ForEach(VoiceDeliveryMode.allCases) { m in
                    Text(m.displayName).tag(m)
                }
            }
            .pickerStyle(.radioGroup)
            .font(.system(size: 12))

            if controller.settings.voiceDeliveryMode == .externalHotkey {
                HStack(spacing: 10) {
                    Picker("语音工具", selection: Binding(
                        get: { controller.settings.selectedVoiceTool },
                        set: { controller.settings.selectedVoiceTool = $0; controller.saveSettings() }
                    )) {
                        ForEach(VoiceToolID.allCases) { tool in
                            Text(tool.displayName).tag(tool)
                        }
                    }
                    .frame(width: 200)

                    Picker("语音快捷键", selection: Binding(
                        get: { controller.settings.primaryVoiceHotkey },
                        set: { controller.settings.primaryVoiceHotkey = $0; controller.saveSettings() }
                    )) {
                        ForEach(VoiceHotkey.presets, id: \.displayString) { hk in
                            Text(hk.displayString).tag(hk)
                        }
                    }
                    .frame(width: 240)
                }
            } else if controller.settings.voiceDeliveryMode == .localOffline {
                GroupedCard(padding: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("已探测后端：\(controller.localEngineBackend)")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("推荐下载 SenseVoiceSmall (Q8_0 · 253 MB)，国内镜像极速直连。")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("前往下载模型") {
                            controller.settings.completedOnboarding = true
                            controller.saveSettings()
                            controller.selectedTab = .voice
                            dismiss()
                        }
                        .controlSize(.small)
                    }
                }
            }

            HStack(spacing: 10) {
                Button(controller.isSimulatingVoiceHUD ? "停止毛玻璃 HUD 演示" : "预览毛玻璃语音胶囊 HUD") {
                    controller.toggleSimulatedVoiceHUD()
                }
                .controlSize(.small)
            }
            .padding(.top, 2)
        }
    }
}
