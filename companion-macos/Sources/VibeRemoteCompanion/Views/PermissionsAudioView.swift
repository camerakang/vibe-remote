import SwiftUI
import VibeRemoteCore

struct PermissionsAudioView: View {
    @Bindable var controller: CompanionController

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "权限与音频",
                subtitle: "Vibe Remote 为免驱原生 UAC 1.0 USB 麦克风，无需安装 BlackHole 等任何虚拟声卡驱动"
            ) {
                StatusBadge(
                    text: (controller.permissions.coreReady && controller.permissions.microphoneGranted) ? "全部就绪" : "待授权",
                    tint: (controller.permissions.coreReady && controller.permissions.microphoneGranted) ? .green : .orange
                )
            }

            // System Permissions
            Text("系统权限")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                permissionRow(
                    icon: "figure.walk.circle",
                    title: "辅助功能（Accessibility）",
                    desc: "用于开口前自动聚焦 AI 对话输入框、发送全局快捷键与剪贴板无损上屏中文宏。",
                    granted: controller.permissions.accessibilityGranted,
                    buttonTitle: "打开系统设置"
                ) { PermissionService.promptAccessibility() }

                Divider().padding(.leading, 44)

                permissionRow(
                    icon: "keyboard",
                    title: "输入监控（Input Monitoring）",
                    desc: "用于读取 Vibe Remote 复合 HID 事件，以及在「按键映射」画布实时高亮按下的实体键。",
                    granted: controller.permissions.inputMonitoringGranted,
                    buttonTitle: "打开系统设置"
                ) { PermissionService.promptInputMonitoring() }

                Divider().padding(.leading, 44)

                permissionRow(
                    icon: "mic.fill",
                    title: "麦克风访问（本地 Metal GPU 语音识别）",
                    desc: "用于内嵌 transcribe.cpp 本地离线推理与硬件麦拾音检测；本地模式完全在内存中处理，零云端上传。",
                    granted: controller.permissions.microphoneGranted,
                    buttonTitle: controller.permissions.microphoneGranted ? "系统设置" : "授权麦克风"
                ) { PermissionService.promptMicrophone() }

                Divider().padding(.leading, 44)

                HStack(spacing: 10) {
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("蓝牙权限（仅 BLE 备用模式可选）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("日常 2.4G 超窄接收器与 Type-C 有线模式完全无需蓝牙；开启后仅在 BLE 备用时读取电量。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    StatusBadge(text: "按需启用", tint: .accentColor)
                    Button("蓝牙设置") { PermissionService.openBluetoothSettings() }
                        .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            // Zero-Driver USB Microphone & Anti-Hijack Protection
            HStack {
                Text("原生免驱 USB 麦克风与防抢麦保护")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("刷新音频设备") { controller.refreshAudioDevices() }
                    .controlSize(.small)
            }

            GroupedCard(padding: 0) {
                HStack(spacing: 10) {
                    Image(systemName: "mic.badge.plus")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(controller.vibeMicDetected ? .green : .secondary)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 6) {
                            Text("Vibe Remote Mic（16 kHz / 16-bit · UAC 1.0）")
                                .font(.system(size: 12.5, weight: .semibold))
                            StatusBadge(
                                text: controller.vibeMicDetected ? "硬件麦在线" : "未检测到 Vibe Remote Mic",
                                tint: controller.vibeMicDetected ? .green : .secondary
                            )
                        }
                        Text("当前系统默认输入：\(controller.currentDefaultMic?.name ?? "系统默认")")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        if controller.vibeMicDetected {
                            microphonePicker
                            Text("测试时按住 PTT 并说话。测试期间不会触发听写快捷键。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("请接入遥控器或已配对的接收器。仅测试 Vibe Remote Mic。")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                        if controller.isTestingMic {
                            Text(String(format: "实时 RMS %.6f", controller.micRMS))
                                .font(.caption.monospacedDigit())
                        } else if controller.micTestError == nil, let level = controller.micPeakRMS {
                            Text(String(format: "本次最高 RMS %.6f", level))
                                .font(.caption.monospacedDigit())
                        }
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.primary.opacity(0.08))
                                Capsule()
                                    .fill(Color.green)
                                    .frame(width: max(0, geo.size.width * CGFloat(controller.micMeterLevel)))
                                    .animation(.easeOut(duration: 0.08), value: controller.micMeterLevel)
                            }
                        }
                        .frame(height: 6)
                        .padding(.top, 2)

                        if let err = controller.micTestError {
                            HStack(spacing: 6) {
                                Text(err)
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.orange)
                                if err.contains("权限") || err.contains("允许麦克风") {
                                    Button("打开麦克风设置") { PermissionService.openMicrophoneSettings() }
                                        .controlSize(.mini)
                                }
                            }
                            .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 10)
                    Button(controller.isTestingMic ? "停止测试" : "测试拾音 3s") {
                        if controller.isTestingMic { controller.stopMicTest() }
                        else { controller.runMicTest() }
                    }
                    .controlSize(.small)
                    .disabled(!controller.isTestingMic && (controller.testMic == nil || controller.voiceState.isActive))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 11)

                Divider().padding(.leading, 44)

                HStack(spacing: 10) {
                    Image(systemName: "shield.lefthalf.filled")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.orange)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("防劫持系统默认麦克风（强烈推荐）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("插上 2.4G 接收器时 macOS 会自动将全局麦切到 USB 麦。开启后伴侣在 200ms 内还原原默认麦，避免飞书 / Zoom 静音。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        if let notice = controller.micGuardLastNotice {
                            Text("最近动作：\(notice)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.green)
                        }
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.settings.protectDefaultMic },
                        set: { controller.settings.protectDefaultMic = $0; controller.saveSettings() }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().padding(.leading, 44)

                HStack(spacing: 10) {
                    Image(systemName: "video.bubble")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("临时会议常开麦模式（USB 直连）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("开启后允许使用 Vibe Remote Mic 作为默认麦，指示灯琥珀常亮。按住 Fn 双击语音键或 K8 可切换，重启后关闭。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.settings.feedback.meetingMicMode },
                        set: { controller.setMeetingMic($0) }
                    ))
                    .disabled(!controller.canUseMeetingMic)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }

            // Privacy Statement
            GroupedCard {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "lock.shield")
                        .font(.system(size: 15))
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("100% 本地隐私闭环")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("本地离线模式采用内嵌 transcribe.cpp (Apple Metal GPU) 在本机内存直跑 GGUF 模型，绝不上传音频；伴侣不采集统计信息、不保存录音、不持久化剪贴板历史（仅当你手动切换到云端 API 模式时才向你配置的接口发请求）。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .onDisappear { controller.stopMicTest() }
        .task {
            while !Task.isCancelled {
                controller.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var microphonePicker: some View {
        Picker("拾音设备", selection: Binding<String>(
            get: { controller.selectedMicUID ?? "" },
            set: { uid in
                controller.selectedMicUID = uid.isEmpty ? nil : uid
                controller.micPeakRMS = nil
                controller.micTestError = nil
            }
        )) {
            let autoName = controller.testMic.map { "\($0.sourceLabel) · \($0.uid.suffix(20))" } ?? "请选择设备"
            Text(controller.selectedMicUID == nil ? "自动 · \(autoName)" : "自动匹配当前设备").tag("")
            ForEach(controller.vibeInputs) { input in
                Text("\(input.sourceLabel) · \(input.uid)").tag(input.uid)
            }
        }
        .disabled(controller.isTestingMic)
        .controlSize(.small)
        .help(controller.testMic?.uid ?? "存在多个同名设备，请选择具体 UID。")
    }

    private func permissionRow(icon: String, title: String, desc: String, granted: Bool, buttonTitle: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.accentColor)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(desc).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            HStack(spacing: 5) {
                Circle().fill(granted ? Color.green : Color.orange).frame(width: 7, height: 7)
                Text(granted ? "已开启" : "未开启")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(granted ? .green : .orange)
            }
            Button(buttonTitle, action: action)
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }
}
