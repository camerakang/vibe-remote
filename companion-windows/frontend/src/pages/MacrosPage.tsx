import { useEffect, useState } from "react";
import { Play, Plus, Save, Trash2, Upload } from "lucide-react";
import {
  ActionButton,
  PageHeader,
  SectionCard,
  StatusPill,
  Switch,
} from "@/components/Primitives";
import { PROMPT_SLOT_NAMES } from "@/lib/hardwareMeta";
import { api } from "@/lib/tauri";
import type { AppSnapshot, PromptMacroWin } from "@/lib/types";

function isAsciiValid(s: string): boolean {
  if (s.length > 48) return false;
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 32 || c > 126) return false;
  }
  return true;
}

export function MacrosPage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const [drafts, setDrafts] = useState<PromptMacroWin[]>(snap.settings.macros);
  const [selectedId, setSelectedId] = useState<string>(snap.settings.macros[0]?.id ?? "");
  const [dirty, setDirty] = useState(false);

  useEffect(() => {
    if (!dirty) {
      setDrafts(snap.settings.macros);
      if (!snap.settings.macros.some((m) => m.id === selectedId)) {
        setSelectedId(snap.settings.macros[0]?.id ?? "");
      }
    }
  }, [snap.settings.macros, dirty, selectedId]);

  const current = drafts.find((m) => m.id === selectedId) ?? drafts[0];

  const patchCurrent = (patch: Partial<PromptMacroWin>) => {
    if (!current) return;
    setDirty(true);
    setDrafts((prev) =>
      prev.map((m) => {
        if (m.id === current.id) return { ...m, ...patch };
        // Keep hardware slot unique among macros
        if (
          patch.slot_wire_id !== undefined &&
          patch.slot_wire_id !== null &&
          m.slot_wire_id === patch.slot_wire_id
        ) {
          return { ...m, slot_wire_id: null };
        }
        return m;
      }),
    );
  };

  const addMacro = () => {
    const id = `macro-${Date.now()}`;
    const next: PromptMacroWin = {
      id,
      slot_wire_id: null,
      short_label: "新 Prompt 宏",
      full_prompt: "请帮我审查这段改动并给出优化建议。",
      hardware_ascii_fallback: "Review this change.",
      auto_send_enter: true,
    };
    setDrafts((prev) => [...prev, next]);
    setSelectedId(id);
    setDirty(true);
  };

  const deleteCurrent = () => {
    if (!current || drafts.length <= 1) return;
    const rest = drafts.filter((m) => m.id !== current.id);
    setDrafts(rest);
    setSelectedId(rest[0]?.id ?? "");
    setDirty(true);
  };

  const commit = async (syncHw: boolean) => {
    const next = await api.saveMacros(drafts, syncHw);
    onSnapshot(next);
    setDirty(false);
  };

  const asciiOk = current ? isAsciiValid(current.hardware_ascii_fallback) : true;

  return (
    <div className="space-y-4">
      <PageHeader
        title="常用语 Prompt 宏工作台"
        subtitle="双层协同：伴侣在线时通过剪贴板快照无损秒贴中文长 Prompt；脱机跨电脑时自动回退硬件 NVS 预存的 ASCII 指令"
        actions={
          <>
            <ActionButton size="sm" variant="secondary" onClick={addMacro}>
              <Plus className="w-3.5 h-3.5" />
              新增常用语
            </ActionButton>
            <ActionButton
              size="sm"
              variant="secondary"
              disabled={!dirty}
              onClick={() => commit(false)}
            >
              <Save className="w-3.5 h-3.5" />
              保存本地
            </ActionButton>
            <ActionButton size="sm" variant="primary" onClick={() => commit(true)}>
              <Upload className="w-3.5 h-3.5" />
              保存并写入硬件 5 槽位
            </ActionButton>
          </>
        }
      />

      <div className="grid grid-cols-[260px_1fr] gap-4 items-start">
        {/* Macro list */}
        <SectionCard title={`Prompt 库 (${drafts.length})`} padded={false}>
          <div className="p-2 space-y-1">
            {drafts.map((m) => {
              const active = m.id === current?.id;
              return (
                <button
                  key={m.id}
                  type="button"
                  onClick={() => setSelectedId(m.id)}
                  className="tactile w-full text-left px-3 py-2.5 rounded-xl border cursor-pointer"
                  style={{
                    background: active ? "var(--accent-soft)" : "transparent",
                    borderColor: active ? "var(--accent)" : "transparent",
                  }}
                >
                  <div className="flex items-center justify-between gap-2">
                    <span
                      className="text-[13px] font-semibold truncate"
                      style={{ color: active ? "var(--accent-bright)" : "var(--ink-primary)" }}
                    >
                      {m.short_label}
                    </span>
                    {m.slot_wire_id !== null && (
                      <span className="kbd-cap text-[10px]">
                        {PROMPT_SLOT_NAMES[m.slot_wire_id] ?? `槽#${m.slot_wire_id + 1}`}
                      </span>
                    )}
                  </div>
                  <p
                    className="mt-1 text-[11.5px] truncate"
                    style={{ color: "var(--ink-muted)" }}
                  >
                    {m.full_prompt || "（空内容）"}
                  </p>
                </button>
              );
            })}
          </div>
        </SectionCard>

        {/* Dual-layer editor */}
        {current && (
          <SectionCard
            title="双层内容编辑器"
            subtitle="伴侣在线完整中文 + 脱机固件 ASCII 兜底"
            right={
              <div className="flex items-center gap-2">
                <ActionButton
                  size="sm"
                  variant="secondary"
                  onClick={() => api.triggerMacroById(current.id)}
                >
                  <Play className="w-3.5 h-3.5" />
                  测试发送
                </ActionButton>
                <ActionButton
                  size="sm"
                  variant="danger"
                  disabled={drafts.length <= 1}
                  onClick={deleteCurrent}
                >
                  <Trash2 className="w-3.5 h-3.5" />
                  删除
                </ActionButton>
              </div>
            }
          >
            <div className="space-y-4">
              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-[12px] font-medium mb-1.5" style={{ color: "var(--ink-secondary)" }}>
                    简短标签（用于画布与悬浮提示）
                  </label>
                  <input
                    value={current.short_label}
                    onChange={(e) => patchCurrent({ short_label: e.target.value })}
                    className="w-full h-9 px-3 rounded-xl border text-[13px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  />
                </div>

                <div>
                  <label className="block text-[12px] font-medium mb-1.5" style={{ color: "var(--ink-secondary)" }}>
                    绑定硬件快捷键槽位（NVS 0..4）
                  </label>
                  <select
                    value={current.slot_wire_id === null ? "" : String(current.slot_wire_id)}
                    onChange={(e) =>
                      patchCurrent({
                        slot_wire_id: e.target.value === "" ? null : Number(e.target.value),
                      })
                    }
                    className="w-full h-9 px-3 rounded-xl border text-[13px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  >
                    <option value="">不占用硬件脱机槽（仅伴侣侧调用）</option>
                    {PROMPT_SLOT_NAMES.map((lbl, idx) => (
                      <option key={idx} value={idx}>
                        槽位 #{idx + 1} · {lbl}
                      </option>
                    ))}
                  </select>
                </div>
              </div>

              <div>
                <div className="flex items-center justify-between mb-1.5">
                  <label className="text-[12px] font-medium" style={{ color: "var(--ink-secondary)" }}>
                    完整中文 Prompt（伴侣剪贴板快照秒贴，贴完自动还原剪贴板）
                  </label>
                  <span className="text-[11px] font-mono tabular-nums" style={{ color: "var(--ink-muted)" }}>
                    {current.full_prompt.length} 字
                  </span>
                </div>
                <textarea
                  rows={4}
                  value={current.full_prompt}
                  onChange={(e) => patchCurrent({ full_prompt: e.target.value })}
                  className="w-full p-3 rounded-xl border text-[13px] leading-relaxed outline-none resize-none"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: "var(--border-strong)",
                    color: "var(--ink-primary)",
                  }}
                />
              </div>

              <div
                className="rounded-xl p-3.5 border space-y-2"
                style={{
                  background: "var(--bg-surface-2)",
                  borderColor: asciiOk ? "var(--border-subtle)" : "var(--danger)",
                }}
              >
                <div className="flex items-center justify-between">
                  <label className="text-[12px] font-medium" style={{ color: "var(--ink-primary)" }}>
                    脱机硬件回退文本（纯可见 ASCII，≤ 48 字节，写入遥控器 NVS）
                  </label>
                  <StatusPill tone={asciiOk ? "accent" : "danger"}>
                    {asciiOk ? `${current.hardware_ascii_fallback.length}/48 B 合规` : "需纯英文 ASCII ≤ 48B"}
                  </StatusPill>
                </div>
                <input
                  value={current.hardware_ascii_fallback}
                  onChange={(e) => patchCurrent({ hardware_ascii_fallback: e.target.value })}
                  placeholder="例如：Continue with the plan."
                  className="w-full h-9 px-3 rounded-xl border font-mono text-[12.5px] outline-none"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: "var(--border-strong)",
                    color: "var(--ink-primary)",
                  }}
                />
              </div>

              <div className="flex items-center justify-between pt-1">
                <div>
                  <div className="text-[13px] font-medium" style={{ color: "var(--ink-primary)" }}>
                    粘贴完成后自动按回车发送
                  </div>
                  <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                    关闭后仅填入对话框方便继续补充细节
                  </div>
                </div>
                <Switch
                  checked={current.auto_send_enter}
                  onChange={(v) => patchCurrent({ auto_send_enter: v })}
                />
              </div>
            </div>
          </SectionCard>
        )}
      </div>
    </div>
  );
}
