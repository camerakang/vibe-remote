import AppKit
import SwiftUI
import VibeRemoteCore

struct AboutFirmwareView: View {
    @Bindable var controller: CompanionController
    @State private var copiedNotice = false

    private var appVersionDisplay: String {
        let ver = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "2.0.0"
        let build = (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "2"
        #if arch(arm64)
        let arch = "arm64"
        #elseif arch(x86_64)
        let arch = "x86_64"
        #else
        let arch = "unknown"
        #endif
        return "v\(ver) (\(build)) · Native SwiftUI / \(arch)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "关于与固件",
                subtitle: "Vibe Coding 开源单手语音 AI 编程控制器伴侣 · MIT License"
            )

            // Hero
            GroupedCard {
                HStack(spacing: 14) {
                    BrandGlyphView(size: 52)
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Vibe Remote 极轻伴侣")
                            .font(.system(size: 15, weight: .bold))
                        Text("零虚拟声卡驱动 · 原生 SwiftUI 架构 · 关闭设置窗口自动回收界面内存")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
            }

            // Versions
            Text("版本信息")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                infoRow("伴侣应用版本", appVersionDisplay)
                Divider().padding(.leading, 14)
                infoRow("内嵌本地 ASR 引擎", "transcribe.cpp v\(controller.localEngineVersion) · \(controller.localEngineBackend)")
                Divider().padding(.leading, 14)
                infoRow("Vibe Remote 主机固件", "\(controller.deviceStatus.remoteFirmware.displayString) · ESP32-S3-MINI-1-N8")
                Divider().padding(.leading, 14)
                infoRow("2.4G 超窄接收器固件", "\(controller.deviceStatus.dongleFirmware.displayString) · ESP32-S3FN8 (13.2mm)")
                Divider().padding(.leading, 14)
                infoRow("协议基线", "64B Vendor HID v1.0 · CRC16-CCITT")
            }

            // Zero-Pry ROM Unbrick Guide
            Text("固件刷写与免撬壳救砖")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("零外露螺丝机身 · OK + K2 免撬壳软跳 ROM 救砖")
                        .font(.system(size: 12.5, weight: .bold))
                    Text("若刷写固件异常导致 USB 描述符无响应，将右上侧模式拨钮从 OFF 拨至 2.4G 的同时按住正面「OK + K2」满 1.0 秒；顶部导光柱白闪 3 次并双短震后，主控将直接软跳进 ESP32-S3 原生硬件 ROM USB 烧录口，完全无需撬开背壳。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            // Diagnostics
            Text("诊断与日志")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            GroupedCard(padding: 0) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启用本地排错环形日志（最多保留 120 条，零磁盘写入）")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("仅在排查 HID 通信或防抢麦时开启，平时关闭零开销。")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { controller.settings.enableDiagnosticsLogging },
                        set: { controller.settings.enableDiagnosticsLogging = $0; controller.saveSettings() }
                    ))
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().padding(.leading, 14)

                HStack {
                    Text(copiedNotice ? "已复制最近诊断摘要到剪贴板（不含任何录音或文字）" : "复制本地诊断信息用于提交 Issue")
                        .font(.system(size: 11.5))
                        .foregroundStyle(copiedNotice ? .green : .secondary)
                    Spacer()
                    Button("复制诊断信息") {
                        let summary = """
                        Vibe Remote Companion \(appVersionDisplay)
                        Mode: \(controller.deviceStatus.connectionMode.displayName) (Simulated: \(controller.isSimulatedDevice))
                        VoiceEngine: \(controller.settings.voiceDeliveryMode.rawValue) | Backend: \(controller.localEngineBackend) | LoadedModel: \(controller.loadedLocalModelID ?? "None")
                        Battery: \(controller.deviceStatus.batteryPercent)% | Handedness: \(controller.settings.handedness.rawValue)
                        DefaultMic: \(controller.currentDefaultMic?.name ?? "None") | Guard: \(controller.settings.protectDefaultMic) | MeetingMic: \(controller.settings.feedback.meetingMicMode)
                        Permissions: AX=\(controller.permissions.accessibilityGranted), InputMon=\(controller.permissions.inputMonitoringGranted), Mic=\(controller.permissions.microphoneGranted)
                        --- Log ---
                        \(controller.log.dumpText())
                        """
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(summary, forType: .string)
                        copiedNotice = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { copiedNotice = false }
                    }
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
            }
        }
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack {
            Text(key).font(.system(size: 12, weight: .medium))
            Spacer()
            Text(value)
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
    }
}
