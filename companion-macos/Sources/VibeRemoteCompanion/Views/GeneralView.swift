import SwiftUI
import VibeRemoteCore

struct GeneralView: View {
    @Bindable var controller: CompanionController

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            SettingsPageHeader(
                title: "通用",
                subtitle: "Vibe Remote 专属极轻伴侣 · 免驱原生 UAC 麦克风，无需虚拟声卡"
            ) {
                Button("进入按键映射") {
                    controller.selectedTab = .mapping
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            // Top 3 Health Status Cards
            Text("当前状态检查")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                overviewCard(
                    icon: "checkmark.shield.fill",
                    title: "权限与免驱麦",
                    tint: (controller.permissions.coreReady && controller.permissions.microphoneGranted) ? .green : .orange,
                    statusSymbol: (controller.permissions.coreReady && controller.permissions.microphoneGranted) ? "checkmark.circle.fill" : "exclamationmark.circle.fill",
                    subtitle: (controller.permissions.coreReady && controller.permissions.microphoneGranted)
                        ? (controller.settings.protectDefaultMic ? "已就绪 · 已防抢麦" : "权限已就绪")
                        : "需授予辅助功能 / 麦克风权限"
                ) { controller.selectedTab = .permissions }

                overviewCard(
                    icon: "av.remote.fill",
                    title: "Vibe Remote",
                    tint: controller.isHardwareConnected ? .green : .accentColor,
                    statusSymbol: controller.isHardwareConnected ? "checkmark.circle.fill" : "sparkles.rectangle.stack.fill",
                    subtitle: "\(controller.deviceStatus.connectionMode.displayName) · \(controller.deviceStatus.batteryPercent)%"
                        + (controller.isSimulatedDevice ? " (模拟联调)" : "")
                ) { controller.selectedTab = .device }

                overviewCard(
                    icon: "waveform",
                    title: "语音识别引擎",
                    tint: (controller.settings.voiceDeliveryMode == .localOffline && controller.loadedLocalModelID == nil) ? .accentColor : .green,
                    statusSymbol: (controller.settings.voiceDeliveryMode == .localOffline && controller.loadedLocalModelID == nil) ? "arrow.down.circle.fill" : "checkmark.circle.fill",
                    subtitle: controller.voiceEngineSummaryText
                ) { controller.selectedTab = .voice }
            }

            // Quick 3-Step Onboarding Strip
            GroupedCard {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("重新运行 3 步快速向导")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("快速确认设备连接、防抢麦保护与语音热键验证，不会清除现有按键映射。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("开始向导") {
                        controller.presentOnboarding(startStep: 0)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }

            // Frosted-Glass Floating HUD Controls
            Text("毛玻璃悬浮 HUD 反馈")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                toggleRow(
                    icon: "mic.fill",
                    iconTint: .green,
                    title: "录音时显示毛玻璃灵动语音胶囊",
                    subtitle: "不抢编辑器焦点，实时渲染硬件回传的 11 柱声纹波形；隐藏后自动释放显存",
                    isOn: Binding(
                        get: { controller.settings.showFloatingVoiceHUD },
                        set: { controller.settings.showFloatingVoiceHUD = $0; controller.saveSettings() }
                    )
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "rectangle.topthird.inset.filled",
                    iconTint: .accentColor,
                    title: "按住 Fn 或切换 Profile 时右上角轻闪微标签",
                    subtitle: "1.2 秒自动淡出并回收面板内存，盲操无需低头看手柄",
                    isOn: Binding(
                        get: { controller.settings.showMicroToastHUD },
                        set: { controller.settings.showMicroToastHUD = $0; controller.saveSettings() }
                    )
                )
                Divider().padding(.leading, 44)
                HStack(spacing: 10) {
                    Text("实时预览系统级悬浮效果（不抢当前窗口焦点）")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(controller.isSimulatingVoiceHUD ? "停止语音胶囊" : "预览语音胶囊 HUD") {
                        controller.toggleSimulatedVoiceHUD()
                    }
                    .controlSize(.small)
                    Button("轻闪 Profile 标签") {
                        controller.microToast.show(title: "Profile · \(controller.activeProfileDescriptor.name)", detail: "已自动切层", tint: .blue, enabled: true)
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
            }

            // App Display & Startup
            Text("应用显示与启动")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                toggleRow(
                    icon: "menubar.rectangle",
                    iconTint: .accentColor,
                    title: "在菜单栏显示状态胶囊",
                    subtitle: "关闭主窗口后自动释放 SwiftUI 界面内存，仅以极轻菜单栏常驻后台",
                    isOn: Binding(
                        get: { controller.settings.showMenuBarItem },
                        set: { controller.toggleMenuBarIcon($0) }
                    )
                )
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "dock.rectangle",
                    iconTint: .secondary,
                    title: "在 Dock 中显示应用图标",
                    subtitle: "建议关闭，保持纯后台极轻伴侣体验（需与菜单栏至少保留其一）",
                    isOn: Binding(
                        get: { controller.settings.showDockIcon },
                        set: { controller.toggleDockIcon($0) }
                    )
                )
                Divider().padding(.leading, 44)
                pickerRow(
                    icon: "circle.lefthalf.filled",
                    iconTint: .secondary,
                    title: "菜单栏图标样式"
                ) {
                    Picker("", selection: Binding(
                        get: { controller.settings.menuBarStyle },
                        set: { controller.settings.menuBarStyle = $0; controller.saveSettings() }
                    )) {
                        ForEach(MenuBarIconStyle.allCases) { style in
                            Text(style.displayName).tag(style)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 196)
                }
                Divider().padding(.leading, 44)
                pickerRow(
                    icon: "paintbrush.pointed",
                    iconTint: .accentColor,
                    title: "界面外观"
                ) {
                    Picker("", selection: Binding(
                        get: { controller.settings.appearance },
                        set: { controller.setAppearance($0) }
                    )) {
                        ForEach(AppAppearance.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Divider().padding(.leading, 44)
                toggleRow(
                    icon: "power",
                    iconTint: .green,
                    title: "开机自动启动",
                    subtitle: "使用 macOS 原生 SMAppService，插着 2.4G 超窄接收器开机即用",
                    isOn: Binding(
                        get: { controller.settings.launchAtLogin },
                        set: { controller.setLaunchAtLogin($0) }
                    )
                )
            }
        }
        .task {
            // 1 Hz permission refresh ONLY while this tab is visible; cancelled immediately on exit.
            while !Task.isCancelled {
                controller.refreshPermissions()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func overviewCard(icon: String, title: String, tint: Color, statusSymbol: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.primary)
                Image(systemName: statusSymbol)
                    .font(.system(size: 13))
                    .foregroundStyle(tint)
                Text(subtitle)
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 11)
            .padding(.horizontal, 8)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(tint.opacity(0.35), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func pickerRow<Control: View>(icon: String, iconTint: Color, title: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 24, height: 24)
            Text(title)
                .font(.system(size: 12.5, weight: .semibold))
            Spacer(minLength: 8)
            control()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7.5)
    }

    private func toggleRow(icon: String, iconTint: Color, title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(iconTint)
                .frame(width: 24, height: 24)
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
        .padding(.vertical, 7.5)
    }
}
