import { useState } from "react";
import { AppWindow, Plus, Trash2 } from "lucide-react";
import {
  ActionButton,
  PageHeader,
  SectionCard,
  StatusPill,
  Switch,
} from "@/components/Primitives";
import { api } from "@/lib/tauri";
import type { AppIntegrationWin, AppSnapshot } from "@/lib/types";

export function AppsPage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const [newName, setNewName] = useState("");
  const [newExe, setNewExe] = useState("");
  const [newProfile, setNewProfile] = useState("t3code");

  const saveList = async (list: AppIntegrationWin[]) => {
    onSnapshot(await api.saveAppIntegrations(list));
  };

  const toggleAll = (enabled: boolean) => {
    saveList(
      snap.settings.app_integrations.map((a) => ({
        ...a,
        auto_switch_profile: enabled,
      })),
    );
  };

  const addRule = () => {
    const exe = newExe.trim();
    if (!exe) return;
    const next: AppIntegrationWin = {
      id: `custom-${Date.now()}`,
      name: newName.trim() || exe.replace(/\.exe$/i, ""),
      profile_id: newProfile,
      description: "用户自定义前台进程规则",
      process_names: [exe.toLowerCase()],
      auto_switch_profile: true,
      auto_focus_composer: false,
      is_custom: true,
    };
    saveList([...snap.settings.app_integrations, next]);
    setNewName("");
    setNewExe("");
  };

  return (
    <div className="space-y-5">
      <PageHeader
        title="应用集成与自动切层"
        subtitle="监听前台窗口切换，在 <5ms 内自动下发硬件 Profile，并在开口前自动聚焦 AI 对话输入框"
        actions={
          <>
            <ActionButton size="sm" variant="secondary" onClick={() => toggleAll(true)}>
              全部开启切层
            </ActionButton>
            <ActionButton size="sm" variant="ghost" onClick={() => toggleAll(false)}>
              全部暂停
            </ActionButton>
          </>
        }
      />

      <div className="surface-card rounded-2xl px-4 py-3 flex flex-wrap items-center justify-between gap-3">
        <div className="flex items-center gap-2.5">
          <AppWindow className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />
          <span className="text-[12.5px]" style={{ color: "var(--ink-secondary)" }}>
            当前前台进程：
          </span>
          <span className="kbd-cap">{snap.active_exe}</span>
        </div>
        {snap.recent_exes.length > 0 && (
          <div className="flex items-center gap-1.5 flex-wrap">
            <span className="text-[11px]" style={{ color: "var(--ink-muted)" }}>
              最近活跃（点选快填）：
            </span>
            {snap.recent_exes.slice(0, 5).map((exe) => (
              <button
                key={exe}
                type="button"
                onClick={() => {
                  setNewExe(exe);
                  if (!newName) setNewName(exe.replace(/\.exe$/i, ""));
                }}
                className="tactile px-2 py-0.5 rounded-md text-[11px] font-mono border cursor-pointer"
                style={{
                  background: "var(--bg-surface-2)",
                  borderColor: "var(--border-subtle)",
                  color: "var(--ink-secondary)",
                }}
              >
                {exe}
              </button>
            ))}
          </div>
        )}
      </div>

      <div className="grid grid-cols-2 gap-3">
        {snap.settings.app_integrations.map((app) => (
          <div key={app.id} className="surface-card rounded-2xl p-4 space-y-3">
            <div className="flex items-start justify-between gap-2">
              <div className="min-w-0">
                <div className="flex items-center gap-2">
                  <span className="text-[14px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                    {app.name}
                  </span>
                  <StatusPill tone="neutral">
                    {snap.profiles.find((p) => p.id === app.profile_id)?.name ?? app.profile_id}
                  </StatusPill>
                </div>
                <p className="mt-1 text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                  {app.description}
                </p>
              </div>
              {app.is_custom && (
                <button
                  type="button"
                  onClick={() =>
                    saveList(snap.settings.app_integrations.filter((x) => x.id !== app.id))
                  }
                  className="tactile p-1.5 rounded-lg cursor-pointer"
                  style={{ color: "var(--danger)", background: "var(--danger-soft)" }}
                >
                  <Trash2 className="w-3.5 h-3.5" />
                </button>
              )}
            </div>

            <div className="flex flex-wrap gap-1">
              {app.process_names.map((proc) => (
                <span key={proc} className="kbd-cap text-[10.5px]">
                  {proc}
                </span>
              ))}
            </div>

            <div
              className="pt-2.5 border-t flex items-center justify-between gap-4 text-[12px]"
              style={{ borderColor: "var(--border-subtle)" }}
            >
              <label className="flex items-center gap-2">
                <span style={{ color: "var(--ink-secondary)" }}>自动切 Profile</span>
                <Switch
                  checked={app.auto_switch_profile}
                  onChange={(v) =>
                    saveList(
                      snap.settings.app_integrations.map((x) =>
                        x.id === app.id ? { ...x, auto_switch_profile: v } : x,
                      ),
                    )
                  }
                />
              </label>
              <label className="flex items-center gap-2">
                <span style={{ color: "var(--ink-secondary)" }}>开口前聚焦</span>
                <Switch
                  checked={app.auto_focus_composer}
                  onChange={(v) =>
                    saveList(
                      snap.settings.app_integrations.map((x) =>
                        x.id === app.id ? { ...x, auto_focus_composer: v } : x,
                      ),
                    )
                  }
                />
              </label>
            </div>
          </div>
        ))}
      </div>

      <SectionCard title="添加自定义应用规则" subtitle="为任意桌面软件绑定专属键位 Profile">
        <div className="grid grid-cols-[1fr_1fr_180px_auto] gap-2.5 items-center">
          <input
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            placeholder="应用显示名（如 Figma）"
            className="h-9 px-3 rounded-xl border text-[12.5px] outline-none"
            style={{
              background: "var(--bg-canvas)",
              borderColor: "var(--border-strong)",
              color: "var(--ink-primary)",
            }}
          />
          <input
            value={newExe}
            onChange={(e) => setNewExe(e.target.value)}
            placeholder="进程文件名（如 Figma.exe）"
            className="h-9 px-3 rounded-xl border font-mono text-[12.5px] outline-none"
            style={{
              background: "var(--bg-canvas)",
              borderColor: "var(--border-strong)",
              color: "var(--ink-primary)",
            }}
          />
          <select
            value={newProfile}
            onChange={(e) => setNewProfile(e.target.value)}
            className="h-9 px-3 rounded-xl border text-[12.5px] outline-none"
            style={{
              background: "var(--bg-canvas)",
              borderColor: "var(--border-strong)",
              color: "var(--ink-primary)",
            }}
          >
            {snap.profiles.map((p) => (
              <option key={p.id} value={p.id}>
                → {p.name}
              </option>
            ))}
          </select>
          <ActionButton variant="primary" size="sm" onClick={addRule} disabled={!newExe.trim()}>
            <Plus className="w-3.5 h-3.5" />
            添加规则
          </ActionButton>
        </div>
      </SectionCard>
    </div>
  );
}
