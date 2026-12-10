import Foundation

public enum PromptMacroSlot: String, CaseIterable, Identifiable, Codable, Sendable {
    case k8Long = "K8 长按"
    case fnK3   = "Fn + K3"
    case fnK4   = "Fn + K4"
    case fnK6   = "Fn + K6"
    case fnK7   = "Fn + K7"

    public var id: String { rawValue }
    public var wireMacroID: UInt8 {
        switch self {
        case .k8Long: return 0
        case .fnK3: return 1
        case .fnK4: return 2
        case .fnK6: return 3
        case .fnK7: return 4
        }
    }
}

public struct PromptMacro: Identifiable, Equatable, Codable, Sendable {
    public static let maxFullPromptChars = 4000
    public static let maxHardwareASCIIBytes = 48

    public var id: String
    public var shortLabel: String
    public var fullPrompt: String
    public var autoSendEnter: Bool
    public var hardwareASCIIFallback: String
    public var assignedSlot: PromptMacroSlot?

    public init(
        id: String = UUID().uuidString,
        shortLabel: String,
        fullPrompt: String,
        autoSendEnter: Bool = true,
        hardwareASCIIFallback: String,
        assignedSlot: PromptMacroSlot? = nil
    ) {
        self.id = id
        self.shortLabel = shortLabel
        self.fullPrompt = String(fullPrompt.prefix(Self.maxFullPromptChars))
        self.autoSendEnter = autoSendEnter
        self.hardwareASCIIFallback = Self.sanitizeASCII(hardwareASCIIFallback)
        self.assignedSlot = assignedSlot
    }

    /// Hardware NVS fallback must be printable 7-bit ASCII <= 48 bytes so bare-hardware typing never garbles under Chinese IME.
    public static func sanitizeASCII(_ raw: String) -> String {
        let filtered = raw.unicodeScalars.filter { $0.value >= 0x20 && $0.value <= 0x7E }
        let ascii = String(String.UnicodeScalarView(filtered))
        return String(ascii.prefix(maxHardwareASCIIBytes))
    }

    public static func isValidHardwareASCII(_ raw: String) -> Bool {
        let utf8Count = raw.utf8.count
        guard utf8Count <= maxHardwareASCIIBytes else { return false }
        return raw.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value <= 0x7E }
    }
}

public struct PromptMacroStore: Equatable, Codable, Sendable {
    public var macros: [PromptMacro]

    public init(macros: [PromptMacro] = PromptMacroStore.defaultMacros()) {
        self.macros = macros
    }

    public func macro(forSlot slot: PromptMacroSlot) -> PromptMacro? {
        macros.first { $0.assignedSlot == slot }
    }

    public func macro(forWireID id: UInt8) -> PromptMacro? {
        guard let slot = PromptMacroSlot.allCases.first(where: { $0.wireMacroID == id }) else {
            return nil
        }
        return macro(forSlot: slot)
    }

    public mutating func assign(macroID: String, to slot: PromptMacroSlot?) {
        if let slot {
            for idx in macros.indices where macros[idx].assignedSlot == slot {
                macros[idx].assignedSlot = nil
            }
        }
        if let idx = macros.firstIndex(where: { $0.id == macroID }) {
            macros[idx].assignedSlot = slot
        }
    }

    public mutating func upsert(_ macro: PromptMacro) {
        var sanitized = macro
        sanitized.fullPrompt = String(macro.fullPrompt.prefix(PromptMacro.maxFullPromptChars))
        sanitized.hardwareASCIIFallback = PromptMacro.sanitizeASCII(macro.hardwareASCIIFallback)

        if let slot = sanitized.assignedSlot {
            for idx in macros.indices where macros[idx].assignedSlot == slot && macros[idx].id != sanitized.id {
                macros[idx].assignedSlot = nil
            }
        }
        if let idx = macros.firstIndex(where: { $0.id == sanitized.id }) {
            macros[idx] = sanitized
        } else {
            macros.append(sanitized)
        }
    }

    public mutating func delete(id: String) {
        macros.removeAll { $0.id == id }
    }

    public func exportJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    public static func importJSON(_ data: Data) throws -> PromptMacroStore {
        let decoded = try JSONDecoder().decode(PromptMacroStore.self, from: data)
        var cleaned = PromptMacroStore(macros: [])
        for m in decoded.macros {
            cleaned.upsert(m)
        }
        return cleaned
    }

    public static func defaultMacros() -> [PromptMacro] {
        [
            PromptMacro(
                id: "continue",
                shortLabel: "继续执行",
                fullPrompt: "按当前方案继续实现，完成后运行对应测试并汇报结果。",
                autoSendEnter: true,
                hardwareASCIIFallback: "continue",
                assignedSlot: .k8Long
            ),
            PromptMacro(
                id: "plan",
                shortLabel: "先给计划",
                fullPrompt: "先给出清晰的实现方案与改动文件列表，等我确认后再动手改代码。",
                autoSendEnter: true,
                hardwareASCIIFallback: "plan first",
                assignedSlot: .fnK3
            ),
            PromptMacro(
                id: "tests",
                shortLabel: "跑测试修错",
                fullPrompt: "运行当前模块的完整测试集，定位失败原因并直接修复。",
                autoSendEnter: true,
                hardwareASCIIFallback: "run tests",
                assignedSlot: .fnK4
            ),
            PromptMacro(
                id: "edge",
                shortLabel: "查边界条件",
                fullPrompt: "逐行检查这次改动的空值、并发与异常边界情况，列出潜在风险。",
                autoSendEnter: true,
                hardwareASCIIFallback: "check edge cases",
                assignedSlot: .fnK6
            ),
            PromptMacro(
                id: "summary",
                shortLabel: "总结改动",
                fullPrompt: "用精简清单总结本次改动的架构影响与验证结果。",
                autoSendEnter: true,
                hardwareASCIIFallback: "summarize diff",
                assignedSlot: .fnK7
            ),
            PromptMacro(
                id: "explain",
                shortLabel: "解释 Diff",
                fullPrompt: "逐段解释当前 Diff 的改动动机，重点指出可能破坏兼容性的部分。",
                autoSendEnter: false,
                hardwareASCIIFallback: "explain diff",
                assignedSlot: nil
            ),
        ]
    }
}
