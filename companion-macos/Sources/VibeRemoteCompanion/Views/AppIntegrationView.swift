import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VibeRemoteCore

struct AppIntegrationView: View {
    @Bindable var controller: CompanionController

    private func profileShortName(for profileID: String) -> String {
        switch profileID {
        case "global": return "全局层"
        case "t3code": return "T3 Code 层"
        case "cursor": return "Cursor 层"
        case "claude": return "Claude 层"
        case "terminal": return "终端层"
        case "chrome": return "浏览器层"
        default: return profileID
        }
    }

    private func isFrontmostMatch(_ entry: AppIntegrationEntry) -> Bool {
        !controller.activeAppBundleID.isEmpty && entry.bundleIDs.contains(controller.activeAppBundleID)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "应用集成",
                subtitle: "前台切换软件自动 <5ms 下发硬件 Profile · 按下语音键前可选自动聚焦对话框"
            ) {
                HStack(spacing: 6) {
                    Button("+ 添加应用") { addCustomApp() }
                        .controlSize(.small)
                    Button("全部开启") { setAll(true) }
                        .controlSize(.small)
                    Button("全部关闭") { setAll(false) }
                        .controlSize(.small)
                }
            }

            GroupedCard {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("实验性：开口前自动聚焦 AI 对话输入框（默认关闭）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("仅当你希望未点击输入框也能直接按 PTT 语音输入时开启；绝不读取消息正文或自动发送。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.settings.experimentalAutoFocus },
                        set: { controller.settings.experimentalAutoFocus = $0; controller.saveSettings() }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
            }

            GroupedCard(padding: 0) {
                ForEach(Array(controller.settings.appIntegrations.enumerated()), id: \.element.id) { idx, entry in
                    if idx > 0 { Divider().padding(.leading, 14) }
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.name)
                                    .font(.system(size: 12.5, weight: .bold))
                                StatusBadge(
                                    text: profileShortName(for: entry.profileID),
                                    tint: (entry.autoSwitchProfile && entry.profileID == controller.activeProfileID) ? .accentColor : .secondary
                                )
                                if isFrontmostMatch(entry) {
                                    StatusBadge(text: "当前前台", tint: .green)
                                }
                            }
                            Text(entry.description)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()

                        Toggle("自动切层", isOn: Binding(
                            get: { controller.settings.appIntegrations[idx].autoSwitchProfile },
                            set: { controller.settings.appIntegrations[idx].autoSwitchProfile = $0; controller.saveSettings() }
                        ))
                        .toggleStyle(.checkbox)
                        .font(.system(size: 11))

                        Toggle("自动聚焦", isOn: Binding(
                            get: { controller.settings.appIntegrations[idx].autoFocusComposer },
                            set: { controller.settings.appIntegrations[idx].autoFocusComposer = $0; controller.saveSettings() }
                        ))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .font(.system(size: 11))

                        if entry.isCustom {
                            Button {
                                controller.removeAppIntegration(id: entry.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help("移除此自定义应用")
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                }
            }
        }
    }

    private func setAll(_ enabled: Bool) {
        for i in controller.settings.appIntegrations.indices {
            controller.settings.appIntegrations[i].autoSwitchProfile = enabled
            controller.settings.appIntegrations[i].autoFocusComposer = enabled
        }
        controller.saveSettings()
    }

    private func addCustomApp() {
        let panel = NSOpenPanel()
        panel.title = "选择要集成的 macOS 应用"
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url,
              let bundle = Bundle(url: url),
              let bundleID = bundle.bundleIdentifier else {
            return
        }
        let appName = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        controller.addCustomAppIntegration(name: appName, bundleID: bundleID, profileID: "global")
    }
}
