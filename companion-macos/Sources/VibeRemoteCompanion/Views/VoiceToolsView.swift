import SwiftUI
import VibeRemoteCore

struct VoiceToolsView: View {
    @Bindable var controller: CompanionController
    @State private var showHotkeySheet = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "语音输入集成",
                subtitle: "按下 Vibe Remote 语音侧键时自动唤醒所选听写工具，声音直通原生免驱 Vibe Remote Mic"
            ) {
                Button("试说验证") {
                    controller.presentOnboarding(startStep: 2)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }

            // Top Dual Summary Cards (matched height)
            HStack(alignment: .top, spacing: 10) {
                GroupedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("语音触发快捷键")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(controller.settings.primaryVoiceHotkey.displayString)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                        Toggle("点按模式（开始/结束各点按一次快捷键）", isOn: Binding(
                            get: { controller.settings.tapToToggleVoiceHotkey },
                            set: { controller.settings.tapToToggleVoiceHotkey = $0; controller.saveSettings() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11.5))
                        Spacer(minLength: 4)
                        Button("修改快捷键…") { showHotkeySheet = true }
                            .controlSize(.small)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }

                GroupedCard {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("当前集成工具")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            StatusBadge(text: controller.settings.primaryVoiceHotkey.isModifierOnly ? "修饰键模式" : "组合键模式", tint: .accentColor)
                        }
                        Text(controller.settings.selectedVoiceTool.displayName)
                            .font(.system(size: 14, weight: .bold))
                        Text("请在工具的麦克风设置中选择「自动检测」或「Vibe Remote Mic」。")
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

            Text("支持的语音工具（点击切换）")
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
        .sheet(isPresented: $showHotkeySheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text("选择语音触发快捷键")
                    .font(.system(size: 15, weight: .bold))
                Text("推荐使用不冲突的全局组合键（如 Ctrl+Shift+R）以兼容按住说话与免提锁定。")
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
            .frame(width: 380)
        }
    }
}
