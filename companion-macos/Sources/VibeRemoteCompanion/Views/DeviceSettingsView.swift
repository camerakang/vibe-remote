import SwiftUI
import VibeRemoteCore

struct DeviceSettingsView: View {
    @Bindable var controller: CompanionController

    private static let autoStopOptions: [(UInt16, String)] = [
        (60, "1 分钟"),
        (180, "3 分钟"),
        (300, "5 分钟（推荐）"),
        (900, "15 分钟"),
        (1800, "30 分钟"),
    ]

    private var batteryIconName: String {
        if controller.deviceStatus.isCharging { return "battery.100.bolt" }
        switch controller.deviceStatus.batteryPercent {
        case 85...100: return "battery.100"
        case 60..<85: return "battery.75"
        case 35..<60: return "battery.50"
        case 15..<35: return "battery.25"
        default: return "battery.0"
        }
    }

    private var batteryTint: Color {
        if controller.deviceStatus.isCharging { return .green }
        return controller.deviceStatus.batteryPercent < 20 ? .red : .primary
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPageHeader(
                title: "我的设备",
                subtitle: controller.lastSyncMessage
            ) {
                if controller.isSimulatedDevice {
                    Picker("模拟模式", selection: Binding(
                        get: { controller.deviceStatus.connectionMode },
                        set: { controller.setSimulatedConnectionMode($0) }
                    )) {
                        Text("2.4G").tag(ConnectionMode.wireless24G)
                        Text("Type-C").tag(ConnectionMode.wiredUSBC)
                        Text("BLE").tag(ConnectionMode.bluetoothLE)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                } else {
                    StatusBadge(text: controller.deviceStatus.connectionMode.displayName, tint: .green)
                }
            }

            HStack(alignment: .top, spacing: 14) {
                // Left Dedicated Single-Device Card
                GroupedCard {
                    VStack(spacing: 10) {
                        VStack(spacing: 4) {
                            Text("Vibe Remote")
                                .font(.system(size: 13.5, weight: .bold))
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(controller.isHardwareConnected ? Color.green : Color.accentColor)
                                    .frame(width: 7, height: 7)
                                Text(controller.isSimulatedDevice ? "模拟联调" : (controller.isHardwareConnected ? "已连接" : "手柄离线"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(controller.isHardwareConnected ? .green : Color.accentColor)
                                Text("·")
                                    .foregroundStyle(.secondary)
                                Label(
                                    controller.deviceStatus.isCharging ? "充电 \(controller.deviceStatus.batteryPercent)%" : "\(controller.deviceStatus.batteryPercent)%",
                                    systemImage: batteryIconName
                                )
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(batteryTint)
                                .monospacedDigit()
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.accentColor.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.28), lineWidth: 1))

                        VibeRemoteHardwareView(
                            width: 88,
                            handedness: controller.settings.handedness,
                            connectionMode: controller.deviceStatus.connectionMode,
                            voiceActive: controller.voiceState.isActive,
                            voiceState: controller.voiceState
                        )
                        .padding(.vertical, 2)

                        Text(dongleHintText)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        Button {
                            controller.trigger24GRepairing()
                        } label: {
                            Label("2.4G 重新配对", systemImage: "arrow.triangle.2.circlepath")
                                .frame(maxWidth: .infinity)
                        }
                        .controlSize(.small)

                        .disabled(controller.isSimulatedDevice)

                        Text("手柄长按 Fn+OK+K2 3 秒重配对")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .multilineTextAlignment(.center)
                            .lineLimit(1)
                    }
                }
                .frame(width: 215)

                // Right Hardware Config Panels
                VStack(alignment: .leading, spacing: 11) {
                    // Handedness + PTT Mode + Auto-Stop
                    GroupedCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("握持与左右手镜像").font(.system(size: 12.5, weight: .semibold))
                                    Text("同步镜像双侧键（PTT ↔ Fn）与正面 8 键（K1↔K2…）")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { controller.settings.handedness },
                                    set: { controller.setHandedness($0) }
                                )) {
                                    Text("右手默认").tag(Handedness.rightDefault)
                                    Text("左手镜像").tag(Handedness.leftMirrored)
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                            }

                            Divider()

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("语音侧键触发方式").font(.system(size: 12.5, weight: .semibold))
                                    Text("均保留双击免提锁定与自动停麦保护防耗电")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { controller.settings.audioDSP.pttMode },
                                    set: { controller.settings.audioDSP.pttMode = $0; controller.syncDSPToDevice() }
                                )) {
                                    ForEach(PTTTriggerMode.allCases) { m in
                                        Text(m.displayName).tag(m)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                            }

                            Divider()

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("免提录音自动停麦保护").font(.system(size: 12.5, weight: .semibold))
                                    Text("忘记关闭免提锁定时自动停麦省电，避免误录")
                                        .font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { nearestAutoStopOption(controller.settings.audioDSP.autoStopSec) },
                                    set: { controller.settings.audioDSP.autoStopSec = $0; controller.syncDSPToDevice() }
                                )) {
                                    ForEach(Self.autoStopOptions, id: \.0) { sec, label in
                                        Text(label).tag(sec)
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 145)
                            }
                        }
                    }

                    // On-Board 5-Stage DSP & Anti-Clipping Timing (syncs on drag end to protect NVS flash)
                    GroupedCard {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text("板端 5 级 DSP 与防吞字时序（NVS 持久化）")
                                    .font(.system(size: 12, weight: .semibold))
                                Spacer()
                                StatusBadge(text: "起手延迟 ≤ 35ms", tint: .accentColor)
                            }

                            sliderRow(
                                title: "板端硅麦增益（配合 AGC，推荐 +6 dB）",
                                valueText: "+\(controller.settings.audioDSP.micGainDB) dB",
                                value: Binding(
                                    get: { Double(controller.settings.audioDSP.micGainDB) },
                                    set: { controller.settings.audioDSP.micGainDB = UInt8($0.rounded()) }
                                ),
                                range: 0...18,
                                step: 1,
                                onCommit: { controller.syncDSPToDevice() }
                            )

                            HStack(spacing: 14) {
                                sliderRow(
                                    title: "按下软静音（消咔哒）",
                                    valueText: "\(controller.settings.audioDSP.softMuteMs) ms",
                                    value: Binding(
                                        get: { Double(controller.settings.audioDSP.softMuteMs) },
                                        set: { controller.settings.audioDSP.softMuteMs = UInt8($0.rounded()) }
                                    ),
                                    range: 0...60,
                                    step: 5,
                                    onCommit: { controller.syncDSPToDevice() }
                                )
                                sliderRow(
                                    title: "松手尾音保持（防切尾字）",
                                    valueText: "\(controller.settings.audioDSP.tailHoldMs) ms",
                                    value: Binding(
                                        get: { Double(controller.settings.audioDSP.tailHoldMs) },
                                        set: { controller.settings.audioDSP.tailHoldMs = UInt16($0.rounded()) }
                                    ),
                                    range: 0...300,
                                    step: 10,
                                    onCommit: { controller.syncDSPToDevice() }
                                )
                            }

                            sliderRow(
                                title: "松手瞬态消咔哒窗口（滤除 160gf 微动回弹声）",
                                valueText: "\(controller.settings.audioDSP.releaseDeclickMs) ms",
                                value: Binding(
                                    get: { Double(controller.settings.audioDSP.releaseDeclickMs) },
                                    set: { controller.settings.audioDSP.releaseDeclickMs = UInt8($0.rounded()) }
                                ),
                                range: 0...40,
                                step: 2,
                                onCommit: { controller.syncDSPToDevice() }
                            )
                        }
                    }

                    // Haptic & Opal Light Pipe
                    GroupedCard {
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("0827 线性微震强度").font(.system(size: 12.5, weight: .semibold))
                                    Text("Type-C 供电自动硬件限幅 ≤ 60% 护马达").font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { controller.settings.feedback.hapticLevel },
                                    set: { controller.settings.feedback.hapticLevel = $0; controller.syncFeedbackToDevice() }
                                )) {
                                    ForEach(HapticLevel.allCases) { lv in
                                        Text(lv.displayName).tag(lv)
                                    }
                                }
                                .pickerStyle(.segmented)
                                .labelsHidden()
                                .fixedSize()
                            }

                            Divider()

                            sliderRow(
                                title: "隐形乳白导光柱亮度（待机完全熄灭）",
                                valueText: "\(controller.settings.feedback.ledBrightness)%",
                                value: Binding(
                                    get: { Double(controller.settings.feedback.ledBrightness) },
                                    set: { controller.settings.feedback.ledBrightness = UInt8($0.rounded()) }
                                ),
                                range: 0...100,
                                step: 5,
                                onCommit: { controller.syncFeedbackToDevice() }
                            )

                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("录音随人声 RMS 呼吸").font(.system(size: 12.5, weight: .semibold))
                                    Text("说话时柔和脉动反馈收音状态，免提锁定转为琥珀色").font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Toggle("", isOn: Binding(
                                    get: { controller.settings.feedback.ledRMSBreath },
                                    set: { controller.settings.feedback.ledRMSBreath = $0; controller.syncFeedbackToDevice() }
                                ))
                                .toggleStyle(.switch)
                                .labelsHidden()
                                .controlSize(.small)
                            }
                        }
                    }

                    // Hardware Telemetry KV Grid
                    GroupedCard(padding: 10) {
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                            kvCell("硬件基线", "PCB v5.3 / CAD v6.5")
                            kvCell("无线链路", controller.deviceStatus.connectionMode == .wireless24G ? "CH\(controller.deviceStatus.wirelessChannel) · \(controller.deviceStatus.rssiDBm) dBm" : controller.deviceStatus.connectionMode.displayName)
                            kvCell("音频编码", "16 kHz IMA-ADPCM")
                            kvCell("主机固件", controller.deviceStatus.remoteFirmware.displayString)
                            kvCell("接收器固件", controller.deviceStatus.dongleFirmware.displayString)
                            kvCell("射频热控", "+10 dBm（低温控）")
                        }
                    }
                }
            }
        }
    }

    private func nearestAutoStopOption(_ sec: UInt16) -> UInt16 {
        Self.autoStopOptions.min(by: { abs(Int($0.0) - Int(sec)) < abs(Int($1.0) - Int(sec)) })?.0 ?? 300
    }

    private var dongleHintText: String {
        switch controller.deviceStatus.connectionMode {
        case .wireless24G: return "超窄 13.2mm 接收器在线 · 无线零遮 MacBook 邻口"
        case .wiredUSBC: return "Type-C 直连边充边用 · 176mA 温和护电芯"
        case .bluetoothLE: return "BLE 5.0 键鼠备用模式 · 语音触发主机麦"
        case .disconnected: return "请插入 2.4G 接收器或连接 Type-C 数据线"
        }
    }

    private func sliderRow(title: String, valueText: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, onCommit: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title).font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Text(valueText)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .monospacedDigit()
            }
            Slider(value: value, in: range, step: step, onEditingChanged: { editing in
                if !editing { onCommit() }
            })
            .controlSize(.small)
        }
    }

    private func kvCell(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 10)).foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                .monospacedDigit()
                .lineLimit(1)
        }
    }
}
