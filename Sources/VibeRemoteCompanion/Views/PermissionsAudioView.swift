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
                    text: controller.permissions.coreReady ? "全部就绪" : "待授权",
                    tint: controller.permissions.coreReady ? .green : .orange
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
                                text: controller.vibeMicDetected ? "硬件麦在线" : "未插入实机（模拟模式）",
                                tint: controller.vibeMicDetected ? .green : .secondary
                            )
                        }
                        Text("当前系统默认输入：\(controller.currentDefaultMic?.name ?? "系统默认")")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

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
                                Button("打开麦克风设置") { PermissionService.openMicrophoneSettings() }
                                    .controlSize(.mini)
                            }
                            .padding(.top, 2)
                        }
                    }
                    Spacer(minLength: 10)
                    Button(controller.isTestingMic ? "采集中…" : "测试拾音 3s") {
                        controller.runMicTest()
                    }
                    .controlSize(.small)
                    .disabled(controller.isTestingMic)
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
                        Text("临时会议常开麦模式（手持无线麦）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("开启时临时放行 Vibe Remote Mic 作为系统默认麦（导光柱琥珀常亮）；也可随时通过实体键 Fn + K8 双击切换。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.settings.feedback.meetingMicMode },
                        set: { controller.settings.feedback.meetingMicMode = $0; controller.syncFeedbackToDevice() }
                    ))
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
                        Text("Vibe Remote 伴侣不采集统计信息、不保存任何语音录音或听写文字、不持久化剪贴板历史，也不发起任何遥测网络请求。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .task {
            while !Task.isCancelled {
                controller.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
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
