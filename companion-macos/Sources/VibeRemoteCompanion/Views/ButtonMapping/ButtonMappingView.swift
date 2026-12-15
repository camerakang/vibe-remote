import SwiftUI
import VibeRemoteCore

private struct EditingTriggerTarget: Identifiable {
    let physicalControl: VibeControlID
    let trigger: TriggerKind
    var id: String { "\(physicalControl.rawValue)-\(trigger.rawValue)" }
}

struct ButtonMappingView: View {
    @Bindable var controller: CompanionController

    @State private var editingProfileID: String = "t3code"
    @State private var activeLayer: MappingLayer = .layer0Primary
    @State private var selectedControl: VibeControlID = .ok
    @State private var editingTarget: EditingTriggerTarget?
    @State private var confirmRead = false

    private var handedness: Handedness { controller.settings.handedness }

    private var headerSubtitle: String {
        activeLayer == .layer1Fn
            ? "Layer 1 按住 Fn 激活 · 蓝色为默认 Fn 动作，橙色表示当前应用覆写"
            : "点击遥控器本体或两侧触发槽即可改键 · 橙色表示当前应用覆写"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPageHeader(
                title: "按键映射",
                subtitle: headerSubtitle
            ) {
                Button {
                    controller.selectedTab = .prompts
                } label: {
                    Label("常用语 Prompt 宏", systemImage: "text.bubble")
                }
                .controlSize(.small)
            }

            // Compact Top Controls Bar
            GroupedCard(padding: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Text("适用应用")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $editingProfileID) {
                            ForEach(AppProfileDescriptor.builtIn) { prof in
                                Text(prof.name).tag(prof.id)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 156)
                    }

                    Picker("", selection: $activeLayer) {
                        ForEach(MappingLayer.allCases) { layer in
                            Text(layer.displayTitle).tag(layer)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 214)

                    Spacer(minLength: 4)

                    Picker("", selection: Binding(
                        get: { controller.settings.handedness },
                        set: { controller.setHandedness($0) }
                    )) {
                        Text("右手").tag(Handedness.rightDefault)
                        Text("左手镜像").tag(Handedness.leftMirrored)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 118)
                }
            }

            // Signature Zero-Crossing Mapping Canvas (100% fluid width, zero clipping)
            HStack(alignment: .center, spacing: 0) {
                // Left 7 cards
                VStack(spacing: 6) {
                    ForEach(VibeControlID.leftColumn) { control in
                        controlCard(control, isLeftColumn: true)
                    }
                }
                .frame(minWidth: 225, maxWidth: .infinity)

                // Center CAD v6.5 Vector Silhouette + Leader Channels
                VibeRemoteHardwareView(
                    width: 114,
                    handedness: handedness,
                    connectionMode: controller.deviceStatus.connectionMode,
                    selectedControl: selectedControl,
                    livePressedControl: controller.livePressedControl,
                    voiceActive: controller.voiceState.isActive,
                    voiceState: controller.voiceState,
                    publishAnchors: true
                ) { tapped in
                    selectedControl = tapped
                    controller.simulateKeyPressOnCanvas(tapped)
                }
                .frame(width: 186)

                // Right 7 cards
                VStack(spacing: 6) {
                    ForEach(VibeControlID.rightColumn) { control in
                        controlCard(control, isLeftColumn: false)
                    }
                }
                .frame(minWidth: 225, maxWidth: .infinity)
            }
            .overlayPreferenceValue(MappingAnchorKey.self) { anchors in
                overlayLeaderLines(anchors: anchors)
            }

            // Bottom Quick Inspector
            GroupedCard(padding: 9) {
                HStack(spacing: 10) {
                    let logical = ButtonMappingStore.logicalControl(for: selectedControl, handedness: handedness)
                    StatusBadge(
                        text: "\(selectedControl.shortTag) · \(displayTitle(for: selectedControl))\(activeLayer == .layer1Fn ? " (Fn层)" : "")",
                        tint: .accentColor
                    )

                    if isVoicePhysicalControl(selectedControl) {
                        Text("硬件直驱语音键（\(selectedControl == .sideLeft ? "左侧" : "右侧") 16.5mm）· \(controller.settings.audioDSP.softMuteMs)ms 软静音 + \(controller.settings.audioDSP.tailHoldMs)ms 尾音保持")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(summaryLine(for: selectedControl, logical: logical))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button("从硬件读取") {
                        confirmRead = true
                    }
                    .controlSize(.small)
                    .disabled(!controller.isHardwareConnected)

                    Button("恢复当前应用默认") {
                        controller.mappingStore.resetProfile(editingProfileID)
                        controller.saveMappings(profileID: editingProfileID)
                    }
                    .controlSize(.small)

                    Button("写入硬件 NVS") {
                        controller.syncMappingsToDevice(profileID: editingProfileID)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(!controller.isHardwareConnected)
                }
            }
            Text(controller.lastSyncMessage)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
        }
        .confirmationDialog("读取会替换本机全局和当前配置的键位、音频参数、反馈及脱机宏。", isPresented: $confirmRead, titleVisibility: .visible) {
            Button("读取硬件配置") { controller.readHardwareSettings(profileID: editingProfileID) }
        }
        .onAppear {
            editingProfileID = controller.activeProfileID
        }
        .sheet(item: $editingTarget) { target in
            ActionEditorSheet(
                controller: controller,
                profileID: editingProfileID,
                layer: activeLayer,
                physicalControl: target.physicalControl,
                trigger: target.trigger
            )
        }
    }

    // MARK: - Leader Line Overlay (Zero Crossing Cubic Bezier)

    private func overlayLeaderLines(anchors: MappingAnchors) -> some View {
        GeometryReader { proxy in
            Canvas { ctx, _ in
                for id in VibeControlID.allCases {
                    guard let hwAnchor = anchors.hardware[id],
                          let cardAnchor = anchors.cards[id] else { continue }

                    let isLeft = VibeControlID.leftColumn.contains(id)
                    let p1Raw = proxy[cardAnchor]
                    let p1 = CGPoint(x: isLeft ? p1Raw.x + 2 : p1Raw.x - 2, y: p1Raw.y)
                    var p2 = proxy[hwAnchor]
                    if id == .wheel {
                        p2 = CGPoint(x: p2.x, y: p2.y - 5)
                    } else if id == .sideLeft || id == .sideRight {
                        // Anchor slightly above mid-key so right PTT line stays cleanly above K2 (zero crossing).
                        p2 = CGPoint(x: p2.x, y: p2.y - 6)
                    }

                    let dx = abs(p2.x - p1.x)
                    let cp1 = CGPoint(x: isLeft ? p1.x + dx * 0.44 : p1.x - dx * 0.44, y: p1.y)
                    let cp2 = CGPoint(x: isLeft ? p2.x - dx * 0.34 : p2.x + dx * 0.34, y: id == .wheel ? p2.y + 12 : p2.y)

                    let isSel = (selectedControl == id)
                    let isLive = (controller.livePressedControl == id)
                    let isVoice = isVoicePhysicalControl(id)
                    let overridden = hasAnyOverride(for: id)

                    let strokeColor: Color
                    let lineWidth: CGFloat
                    if isLive {
                        strokeColor = Color(red: 0.19, green: 0.82, blue: 0.35)
                        lineWidth = 2.4
                    } else if isSel {
                        strokeColor = Color.accentColor
                        lineWidth = 2.0
                    } else if overridden {
                        strokeColor = Color.orange
                        lineWidth = 1.5
                    } else if isVoice {
                        strokeColor = Color.green.opacity(0.85)
                        lineWidth = 1.5
                    } else {
                        strokeColor = Color.secondary.opacity(0.45)
                        lineWidth = 1.2
                    }

                    var path = Path()
                    path.move(to: p1)
                    path.addCurve(to: p2, control1: cp1, control2: cp2)
                    ctx.stroke(path, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                    // Terminal dot on hardware control rim (never obscuring keycap glyph)
                    let r: CGFloat = isSel ? 3.0 : 2.2
                    let dotRect = CGRect(x: p2.x - r, y: p2.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: dotRect), with: .color(strokeColor))
                    ctx.stroke(Path(ellipseIn: dotRect), with: .color(.white.opacity(0.85)), lineWidth: 0.8)

                    // Crisp arrowhead at card edge
                    let dir: CGFloat = isLeft ? 1 : -1
                    var arrow = Path()
                    arrow.move(to: CGPoint(x: p1.x + dir * 5, y: p1.y - 3))
                    arrow.addLine(to: p1)
                    arrow.addLine(to: CGPoint(x: p1.x + dir * 5, y: p1.y + 3))
                    ctx.stroke(arrow, with: .color(strokeColor), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .allowsHitTesting(false)
    }

    // MARK: - Control Card

    private func controlCard(_ physical: VibeControlID, isLeftColumn: Bool) -> some View {
        let isVoice = isVoicePhysicalControl(physical)
        let isSel = (selectedControl == physical)
        let isLive = (controller.livePressedControl == physical)
        let overridden = hasAnyOverride(for: physical)

        let borderColor: Color = if isLive { .green }
            else if isSel { .accentColor }
            else if overridden { Color.orange.opacity(0.75) }
            else { Color.primary.opacity(0.09) }

        let bgColor: Color = if isSel { Color.accentColor.opacity(0.10) }
            else if overridden { Color.orange.opacity(0.06) }
            else { Color(nsColor: .controlBackgroundColor) }

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Text(physical.shortTag)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))

                Text(displayTitle(for: physical))
                    .font(.system(size: 11.5, weight: .bold))
                    .lineLimit(1)

                Spacer(minLength: 4)

                if overridden {
                    Circle().fill(Color.orange).frame(width: 6, height: 6)
                }
            }

            if isVoice {
                Button {
                    selectedControl = physical
                    if activeLayer == .layer0Primary {
                        editingTarget = EditingTriggerTarget(physicalControl: physical, trigger: .hold)
                    } else {
                        controller.selectedTab = .voice
                    }
                } label: {
                    HStack {
                        Text("\(controller.settings.audioDSP.pttMode.displayName) · 双击免提")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(.green)
                        Spacer()
                        Text(activeLayer == .layer0Primary ? "改键 →" : "语音集成 →")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.green)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.16), in: Capsule())
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.green.opacity(0.28), lineWidth: 1))
                }
                .buttonStyle(.plain)
            } else {
                let triggers = physical.supportedTriggers
                let editable = HardwareMappingPage(profile: 0, layer: activeLayer, control: physical).triggers
                HStack(spacing: 4) {
                    ForEach(triggers) { trig in
                        let act = controller.mappingStore.action(
                            profileID: editingProfileID,
                            layer: activeLayer,
                            physicalControl: physical,
                            trigger: trig,
                            handedness: handedness
                        )
                        let isOverriddenSlot = controller.mappingStore.isOverridden(
                            profileID: editingProfileID,
                            layer: activeLayer,
                            physicalControl: physical,
                            trigger: trig,
                            handedness: handedness
                        )
                        let isFnActiveSlot = !isOverriddenSlot && activeLayer == .layer1Fn && act.category != .disabled

                        let pillFill: Color = if isOverriddenSlot {
                            Color.orange
                        } else if isFnActiveSlot {
                            Color.accentColor.opacity(0.16)
                        } else {
                            Color.primary.opacity(0.06)
                        }

                        let labelColor: Color = if isOverriddenSlot {
                            Color.white
                        } else if isFnActiveSlot {
                            Color.accentColor
                        } else if act.category == .disabled {
                            Color.secondary
                        } else {
                            Color.primary
                        }

                        Button {
                            selectedControl = physical
                            editingTarget = EditingTriggerTarget(physicalControl: physical, trigger: trig)
                        } label: {
                            VStack(spacing: 1) {
                                Text(trig.shortLabel)
                                    .font(.system(size: 9))
                                    .foregroundStyle(isOverriddenSlot ? Color.white.opacity(0.88) : Color.secondary)
                                Text(act.label)
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(labelColor)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .padding(.horizontal, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(pillFill)
                            )
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(!editable.contains(trig))
                    }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(bgColor, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(borderColor, lineWidth: isSel || isLive ? 1.6 : 1)
        )
        .anchorPreference(key: MappingAnchorKey.self, value: isLeftColumn ? .trailing : .leading) { anchor in
            MappingAnchors(cards: [physical: anchor])
        }
        .onTapGesture {
            selectedControl = physical
            controller.simulateKeyPressOnCanvas(physical)
        }
    }

    private func isVoicePhysicalControl(_ physical: VibeControlID) -> Bool {
        guard physical == handedness.voiceControl else { return false }
        let action = controller.mappingStore.action(profileID: editingProfileID, layer: .layer0Primary, physicalControl: physical, trigger: .hold, handedness: handedness)
        return action.hardwareAction == nil && (action.label == "语音 PTT" || action == .disabled)
    }

    private func displayTitle(for physical: VibeControlID) -> String {
        if physical == handedness.voiceControl { return "语音侧键 PTT" }
        if physical == handedness.fnControl { return "Fn 切层键" }
        let logical = ButtonMappingStore.logicalControl(for: physical, handedness: handedness)
        return logical.displayName
    }

    private func hasAnyOverride(for physical: VibeControlID) -> Bool {
        guard !isVoicePhysicalControl(physical) else { return false }
        return physical.supportedTriggers.contains { trig in
            controller.mappingStore.isOverridden(
                profileID: editingProfileID,
                layer: activeLayer,
                physicalControl: physical,
                trigger: trig,
                handedness: handedness
            )
        }
    }

    private func summaryLine(for physical: VibeControlID, logical: VibeControlID) -> String {
        physical.supportedTriggers.map { trig in
            let act = controller.mappingStore.action(
                profileID: editingProfileID,
                layer: activeLayer,
                physicalControl: physical,
                trigger: trig,
                handedness: handedness
            )
            return "\(trig.shortLabel)：\(act.label)"
        }.joined(separator: "  ·  ")
    }
}

// MARK: - Compact Action Editor Sheet

private struct ActionEditorSheet: View {
    @Bindable var controller: CompanionController
    let profileID: String
    let layer: MappingLayer
    let physicalControl: VibeControlID
    let trigger: TriggerKind

    @Environment(\.dismiss) private var dismiss
    @State private var selectedCategory: ActionCategory = .shortcut
    @State private var customLabel: String = ""
    @State private var customShortcut: String = ""

    private var handedness: Handedness { controller.settings.handedness }

    private var logicalKey: MappingKey {
        MappingKey(layer: layer, control: ButtonMappingStore.logicalControl(for: physicalControl, handedness: handedness), trigger: trigger)
    }

    private var currentAction: KeyAction {
        controller.mappingStore.action(
            profileID: profileID,
            layer: layer,
            physicalControl: physicalControl,
            trigger: trigger,
            handedness: handedness
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("编辑动作 · \(physicalControl.shortTag) \(trigger.shortLabel)")
                        .font(.system(size: 15, weight: .bold))
                    Text("\(layer.displayTitle) · 当前：\(currentAction.label)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if profileID == "global" {
                    Button("恢复硬件默认") {
                        controller.mappingStore.globalBindings[logicalKey] = ButtonMappingStore.defaultGlobalBindings()[logicalKey]
                        controller.saveMappings(profileID: profileID, only: logicalKey)
                        dismiss()
                    }
                    .controlSize(.small)
                } else if controller.mappingStore.isOverridden(profileID: profileID, layer: layer, physicalControl: physicalControl, trigger: trigger, handedness: handedness) {
                    Button("恢复继承默认") {
                        controller.mappingStore.clearOverride(profileID: profileID, layer: layer, physicalControl: physicalControl, trigger: trigger, handedness: handedness)
                        controller.saveMappings(profileID: profileID, only: logicalKey)
                        dismiss()
                    }
                    .controlSize(.small)
                }
            }

            if physicalControl == .sideLeft || physicalControl == .sideRight {
                Text("设置自定义动作会替代该侧键的 PTT 或 Fn 功能。")
                    .foregroundStyle(.orange)
            }

            Picker("", selection: $selectedCategory) {
                ForEach(ActionCategory.allCases) { cat in
                    Text(cat.displayName).tag(cat)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            if selectedCategory == .promptMacro {
                ScrollView {
                    VStack(spacing: 6) {
                        Text("伴侣宏使用已分配的槽位。脱机宏直接输入该槽位的 ASCII 文本。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(controller.promptStore.macros.filter { $0.assignedSlot != nil }) { macro in
                            Button {
                                applyAction(KeyAction(label: "宏:\(macro.shortLabel)", category: .promptMacro, promptMacroID: macro.id))
                            } label: {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(macro.shortLabel).font(.system(size: 12, weight: .semibold))
                                        Text(macro.fullPrompt).font(.system(size: 10.5)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(macro.hardwareASCIIFallback)
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(8)
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if let slot = macro.assignedSlot {
                                Button("使用脱机宏 · " + macro.hardwareASCIIFallback) {
                                    applyAction(KeyAction(label: "脱机宏 " + macro.shortLabel, category: .promptMacro, hardwareAction: HardwareAction(6, slot.wireMacroID, 0)))
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
                .frame(height: 190)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                        ForEach(KeyAction.commonPresets.filter { $0.category == selectedCategory && HardwareAction.encode($0, prompts: controller.promptStore) != nil }, id: \.self) { preset in
                            Button {
                                applyAction(preset)
                            } label: {
                                VStack(spacing: 2) {
                                    Text(preset.label)
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .lineLimit(1)
                                    if let disp = preset.shortcutDisplay {
                                        Text(disp)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(currentAction == preset ? Color.accentColor.opacity(0.16) : Color(nsColor: .controlBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(currentAction == preset ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(height: 170)

                Divider()

                HStack(spacing: 8) {
                    TextField("自定义动作名称", text: $customLabel)
                        .textFieldStyle(.roundedBorder)
                    TextField("快捷键如 ⌘⇧P", text: $customShortcut)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 120)
                    Button("应用自定义") {
                        let name = customLabel.trimmingCharacters(in: .whitespaces)
                        guard !name.isEmpty else { return }
                        applyAction(KeyAction(label: name, category: .shortcut, shortcutDisplay: customShortcut))
                    }
                    .disabled(customLabel.trimmingCharacters(in: .whitespaces).isEmpty || HardwareAction.shortcut(customShortcut) == nil)
                    .help("例如 ⌘⇧P、Ctrl+Shift+R、F5")
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 480)
        .onAppear {
            if currentAction.category == .disabled {
                selectedCategory = .shortcut
                customLabel = ""
                customShortcut = ""
            } else {
                selectedCategory = currentAction.category
                customLabel = currentAction.label
                customShortcut = currentAction.shortcutDisplay ?? ""
            }
        }
    }

    private func applyAction(_ action: KeyAction) {
        controller.mappingStore.setAction(
            action,
            profileID: profileID,
            layer: layer,
            physicalControl: physicalControl,
            trigger: trigger,
            handedness: handedness
        )
        controller.saveMappings(profileID: profileID, only: logicalKey)
        dismiss()
    }
}
