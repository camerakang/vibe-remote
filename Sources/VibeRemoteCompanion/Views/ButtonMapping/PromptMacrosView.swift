import AppKit
import SwiftUI
import UniformTypeIdentifiers
import VibeRemoteCore

struct PromptMacrosView: View {
    @Bindable var controller: CompanionController

    @State private var selectedMacroID: String?
    @State private var searchQuery: String = ""
    @State private var editLabel: String = ""
    @State private var editPrompt: String = ""
    @State private var editASCII: String = ""
    @State private var editAutoEnter: Bool = true
    @State private var editSlot: PromptMacroSlot? = nil
    @State private var bannerText: String?
    @State private var bannerTint: Color = .green
    @State private var bannerClearWorkItem: DispatchWorkItem?

    private var filteredMacros: [PromptMacro] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return controller.promptStore.macros }
        return controller.promptStore.macros.filter {
            $0.shortLabel.localizedCaseInsensitiveContains(q) || $0.fullPrompt.localizedCaseInsensitiveContains(q)
        }
    }

    private var hasUnsavedChanges: Bool {
        guard let id = selectedMacroID,
              let orig = controller.promptStore.macros.first(where: { $0.id == id }) else {
            return false
        }
        return orig.shortLabel != editLabel.trimmingCharacters(in: .whitespaces)
            || orig.fullPrompt != editPrompt
            || orig.hardwareASCIIFallback != PromptMacro.sanitizeASCII(editASCII)
            || orig.autoSendEnter != editAutoEnter
            || orig.assignedSlot != editSlot
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SettingsPageHeader(
                title: "常用语与 AI Prompt 宏",
                subtitle: "伴侣在线无损剪贴板上屏中文长 Prompt · 脱机裸跑自动回退硬件 NVS 纯 ASCII 短指令"
            ) {
                HStack(spacing: 8) {
                    Button("← 返回映射") { controller.selectedTab = .mapping }
                        .controlSize(.small)
                    Button("导入备份") { importJSON() }
                        .controlSize(.small)
                    Button("导出 JSON") { exportJSON() }
                        .controlSize(.small)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                // Col 1: Hardware Macro Slots
                GroupedCard {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("硬件宏槽位")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        ForEach(PromptMacroSlot.allCases) { slot in
                            let bound = controller.promptStore.macro(forSlot: slot)
                            let isCurrent = bound != nil && bound?.id == selectedMacroID
                            Button {
                                if let bound {
                                    selectMacro(bound)
                                } else if selectedMacroID != nil {
                                    editSlot = slot
                                } else {
                                    createNewMacro(assignedSlot: slot)
                                }
                            } label: {
                                HStack {
                                    Text(slot.rawValue)
                                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                    Spacer()
                                    Text(bound?.shortLabel ?? "未分配")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(bound == nil ? .tertiary : .primary)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(isCurrent ? Color.accentColor.opacity(0.14) : Color(nsColor: .windowBackgroundColor))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(isCurrent ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
                                )
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }

                        Spacer(minLength: 8)
                        Text("伴侣上屏后会于 300ms 后自动还原您的原剪贴板内容。")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: 172)

                // Col 2: Prompt Library
                GroupedCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Prompt 库")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("+ 新增") { createNewMacro(assignedSlot: nil) }
                                .controlSize(.mini)
                        }

                        TextField("搜索常用语…", text: $searchQuery)
                            .textFieldStyle(.roundedBorder)
                            .controlSize(.small)

                        ScrollView {
                            VStack(spacing: 5) {
                                ForEach(filteredMacros) { macro in
                                    let selected = macro.id == selectedMacroID
                                    Button {
                                        selectMacro(macro)
                                    } label: {
                                        HStack {
                                            Text(macro.shortLabel)
                                                .font(.system(size: 11.5, weight: selected ? .bold : .medium))
                                                .lineLimit(1)
                                            Spacer()
                                            if let slot = macro.assignedSlot {
                                                Text(slot.rawValue)
                                                    .font(.system(size: 9.5, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                    .padding(.horizontal, 5)
                                                    .padding(.vertical, 1)
                                                    .background(Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 4))
                                            }
                                        }
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7)
                                                .fill(selected ? Color.accentColor.opacity(0.14) : Color(nsColor: .windowBackgroundColor))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 7)
                                                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: 1)
                                        )
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .frame(maxHeight: .infinity)
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
                .frame(width: 202)

                // Col 3: Dual-Layer Editor
                GroupedCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("双层内容编辑")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let bannerText {
                                StatusBadge(text: bannerText, tint: bannerTint)
                            } else if hasUnsavedChanges {
                                StatusBadge(text: "未保存更改", tint: .orange)
                            }
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("简短标签").font(.system(size: 11)).foregroundStyle(.secondary)
                                TextField("例如：继续执行", text: $editLabel)
                                    .textFieldStyle(.roundedBorder)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("绑定硬件槽位").font(.system(size: 11)).foregroundStyle(.secondary)
                                Picker("", selection: $editSlot) {
                                    Text("未分配").tag(Optional<PromptMacroSlot>.none)
                                    ForEach(PromptMacroSlot.allCases) { s in
                                        Text(s.rawValue).tag(Optional(s))
                                    }
                                }
                                .labelsHidden()
                                .frame(width: 114)
                            }
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("伴侣完整中文 Prompt（无损上屏）")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(editPrompt.count)/\(PromptMacro.maxFullPromptChars)")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            TextEditor(text: $editPrompt)
                                .font(.system(size: 12))
                                .frame(minHeight: 136, maxHeight: .infinity)
                                .padding(4)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                        }

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text("脱机裸跑 ASCII 回退（写入 NVS）")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(PromptMacro.sanitizeASCII(editASCII).utf8.count)/\(PromptMacro.maxHardwareASCIIBytes)B")
                                    .font(.system(size: 10, design: .monospaced))
                                    .foregroundStyle(PromptMacro.isValidHardwareASCII(editASCII) ? Color.secondary : Color.orange)
                            }
                            TextField("例如：continue / run tests", text: $editASCII)
                                .font(.system(size: 12, design: .monospaced))
                                .textFieldStyle(.roundedBorder)
                        }

                        Toggle("粘贴后自动按 Enter 发送", isOn: $editAutoEnter)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11.5))

                        HStack(spacing: 8) {
                            Button("删除此条", role: .destructive) {
                                deleteCurrentMacro()
                            }
                            .controlSize(.small)
                            .disabled(selectedMacroID == nil)

                            Spacer()

                            Button("保存并同步 NVS") {
                                saveCurrentMacro()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                            .disabled(editLabel.trimmingCharacters(in: .whitespaces).isEmpty)
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .topLeading)
                }
            }
            .frame(height: 416)
        }
        .onAppear {
            if selectedMacroID == nil, let first = controller.promptStore.macros.first {
                selectMacro(first)
            }
        }
    }

    private func showBanner(_ text: String, tint: Color = .green) {
        bannerClearWorkItem?.cancel()
        bannerText = text
        bannerTint = tint
        let item = DispatchWorkItem {
            bannerText = nil
        }
        bannerClearWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: item)
    }

    private func selectMacro(_ macro: PromptMacro) {
        selectedMacroID = macro.id
        editLabel = macro.shortLabel
        editPrompt = macro.fullPrompt
        editASCII = macro.hardwareASCIIFallback
        editAutoEnter = macro.autoSendEnter
        editSlot = macro.assignedSlot
    }

    private func createNewMacro(assignedSlot: PromptMacroSlot?) {
        let new = PromptMacro(shortLabel: "新 Prompt", fullPrompt: "", autoSendEnter: true, hardwareASCIIFallback: "continue", assignedSlot: assignedSlot)
        controller.promptStore.upsert(new)
        controller.savePrompts()
        selectMacro(new)
    }

    private func saveCurrentMacro() {
        let id = selectedMacroID ?? UUID().uuidString
        let updated = PromptMacro(
            id: id,
            shortLabel: editLabel.trimmingCharacters(in: .whitespaces),
            fullPrompt: editPrompt,
            autoSendEnter: editAutoEnter,
            hardwareASCIIFallback: editASCII,
            assignedSlot: editSlot
        )
        controller.promptStore.upsert(updated)
        controller.savePrompts()
        selectMacro(updated)
        showBanner("已保存并同步", tint: .green)
    }

    private func deleteCurrentMacro() {
        guard let id = selectedMacroID else { return }
        controller.promptStore.delete(id: id)
        controller.savePrompts()
        if let next = controller.promptStore.macros.first {
            selectMacro(next)
        } else {
            selectedMacroID = nil
            editLabel = ""
            editPrompt = ""
            editASCII = ""
            editSlot = nil
        }
        showBanner("已删除", tint: .secondary)
    }

    private func exportJSON() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "vibe-remote-prompts.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try controller.promptStore.exportJSON()
            try data.write(to: url, options: .atomic)
            showBanner("已导出备份", tint: .green)
        } catch {
            showBanner("导出失败：\(error.localizedDescription)", tint: .orange)
        }
    }

    private func importJSON() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let imported = try PromptMacroStore.importJSON(data)
            controller.promptStore = imported
            controller.savePrompts()
            if let first = imported.macros.first {
                selectMacro(first)
            } else {
                selectedMacroID = nil
                editLabel = ""
                editPrompt = ""
                editASCII = ""
                editSlot = nil
            }
            showBanner("已导入 \(imported.macros.count) 条", tint: .green)
        } catch {
            showBanner("JSON 格式无效，导入失败", tint: .orange)
        }
    }
}
