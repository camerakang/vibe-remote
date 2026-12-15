import { useEffect, useMemo, useRef, useState } from "react";
import {
  Cpu,
  Keyboard,
  Mic,
  Moon,
  Radio,
  Search,
  Sparkles,
  Sun,
  Terminal,
  Wand2,
} from "lucide-react";
import type { AppSnapshot, NavTab } from "@/lib/types";

interface CommandItem {
  id: string;
  group: string;
  title: string;
  subtitle?: string;
  shortcut?: string;
  icon: React.ReactNode;
  run: () => void;
}

interface CommandPaletteProps {
  open: boolean;
  onClose: () => void;
  snap: AppSnapshot;
  onNavigate: (tab: NavTab) => void;
  onSelectProfile: (id: string) => void;
  onPreviewHud: (handsFree: boolean) => void;
  onToggleDark: () => void;
  onToggleMirror: () => void;
  onTriggerMacro: (id: string) => void;
  onOpenOnboarding: () => void;
  onSyncHardware: () => void;
}

export function CommandPalette({
  open,
  onClose,
  snap,
  onNavigate,
  onSelectProfile,
  onPreviewHud,
  onToggleDark,
  onToggleMirror,
  onTriggerMacro,
  onOpenOnboarding,
  onSyncHardware,
}: CommandPaletteProps) {
  const [query, setQuery] = useState("");
  const [selectedIdx, setSelectedIdx] = useState(0);
  const inputRef = useRef<HTMLInputElement>(null);

  const items = useMemo<CommandItem[]>(() => {
    const list: CommandItem[] = [
      {
        id: "nav-overview",
        group: "页面导航",
        title: "概览控制台",
        subtitle: "连接状态、快捷开关与悬浮胶囊预览",
        shortcut: "1",
        icon: <Sparkles className="w-4 h-4" />,
        run: () => onNavigate("overview"),
      },
      {
        id: "nav-mapping",
        group: "页面导航",
        title: "按键映射画布",
        subtitle: "CAD 实体交互图、Layer 0/1 改键与快捷键录制",
        shortcut: "2",
        icon: <Keyboard className="w-4 h-4" />,
        run: () => onNavigate("mapping"),
      },
      {
        id: "nav-macros",
        group: "页面导航",
        title: "常用语 Prompt 宏工作台",
        subtitle: "中文无损上屏 + 48B 脱机 ASCII 槽位",
        shortcut: "3",
        icon: <Terminal className="w-4 h-4" />,
        run: () => onNavigate("macros"),
      },
      {
        id: "nav-voice",
        group: "页面导航",
        title: "语音输入集成",
        subtitle: "绑定 Windows 听写 / 豆包 / 微信输入法 / Wispr",
        shortcut: "4",
        icon: <Mic className="w-4 h-4" />,
        run: () => onNavigate("voice"),
      },
      {
        id: "nav-device",
        group: "页面导航",
        title: "我的设备与板端 DSP",
        subtitle: "左右手镜像、防吞字时序、线性微震与导光柱",
        shortcut: "5",
        icon: <Cpu className="w-4 h-4" />,
        run: () => onNavigate("device"),
      },
      {
        id: "act-hud",
        group: "快速操作",
        title: "预览语音悬浮胶囊 HUD",
        subtitle: "体验预热波纹 + 240Hz 弹簧声纹",
        icon: <Radio className="w-4 h-4" />,
        run: () => onPreviewHud(false),
      },
      {
        id: "act-sync",
        group: "快速操作",
        title: "将当前 Profile 键位写入硬件 NVS",
        subtitle: "脱离软件跨电脑依旧生效",
        icon: <Cpu className="w-4 h-4" />,
        run: onSyncHardware,
      },
      {
        id: "act-mirror",
        group: "快速操作",
        title: snap.settings.mirror_left_hand ? "切换回右手标准握持" : "切换为左手镜像握持",
        subtitle: "双侧键与正面 8 键左右镜像翻转",
        icon: <Keyboard className="w-4 h-4" />,
        run: onToggleMirror,
      },
      {
        id: "act-theme",
        group: "快速操作",
        title: snap.settings.dark_mode ? "切换至浅色陶瓷外观" : "切换至深色石墨外观",
        icon: snap.settings.dark_mode ? <Sun className="w-4 h-4" /> : <Moon className="w-4 h-4" />,
        run: onToggleDark,
      },
      {
        id: "act-onboarding",
        group: "快速操作",
        title: "重新打开 3 步上手引导与试说演练",
        subtitle: "不清空已有改键与常用语",
        icon: <Wand2 className="w-4 h-4" />,
        run: onOpenOnboarding,
      },
    ];

    for (const p of snap.profiles) {
      list.push({
        id: `prof-${p.id}`,
        group: "切换应用 Profile",
        title: `切换至 ${p.name}`,
        subtitle:
          p.id === snap.settings.active_profile_id ? "当前激活" : `硬件槽位 #${p.hardware_index}`,
        icon: <Sparkles className="w-4 h-4" />,
        run: () => onSelectProfile(p.id),
      });
    }

    for (const m of snap.settings.macros) {
      list.push({
        id: `macro-${m.id}`,
        group: "发送 Prompt 宏",
        title: `发送宏：${m.short_label}`,
        subtitle: m.full_prompt.slice(0, 42),
        icon: <Terminal className="w-4 h-4" />,
        run: () => onTriggerMacro(m.id),
      });
    }
    return list;
  }, [
    snap,
    onNavigate,
    onSelectProfile,
    onPreviewHud,
    onToggleDark,
    onToggleMirror,
    onTriggerMacro,
    onOpenOnboarding,
    onSyncHardware,
  ]);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    if (!q) return items;
    return items.filter(
      (it) =>
        it.title.toLowerCase().includes(q) ||
        (it.subtitle && it.subtitle.toLowerCase().includes(q)) ||
        it.group.toLowerCase().includes(q),
    );
  }, [items, query]);

  useEffect(() => {
    if (open) {
      setQuery("");
      setSelectedIdx(0);
      requestAnimationFrame(() => inputRef.current?.focus());
    }
  }, [open]);

  useEffect(() => {
    setSelectedIdx(0);
  }, [query]);

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") {
        e.preventDefault();
        onClose();
      } else if (e.key === "ArrowDown") {
        e.preventDefault();
        setSelectedIdx((i) => (filtered.length ? (i + 1) % filtered.length : 0));
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        setSelectedIdx((i) =>
          filtered.length ? (i - 1 + filtered.length) % filtered.length : 0,
        );
      } else if (e.key === "Enter" && filtered[selectedIdx]) {
        e.preventDefault();
        filtered[selectedIdx].run();
        onClose();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, filtered, selectedIdx, onClose]);

  if (!open) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-start justify-center pt-[13vh] px-4"
      style={{ background: "rgba(0, 0, 0, 0.54)" }}
      onMouseDown={onClose}
    >
      <div
        className="w-full max-w-[540px] rounded-2xl border overflow-hidden"
        style={{
          background: "var(--bg-surface)",
          borderColor: "var(--border-strong)",
          boxShadow: "var(--shadow-float)",
        }}
        onMouseDown={(e) => e.stopPropagation()}
      >
        <div
          className="flex items-center gap-3 px-4 h-12 border-b"
          style={{ borderColor: "var(--border-subtle)" }}
        >
          <Search className="w-4 h-4 shrink-0" style={{ color: "var(--ink-muted)" }} />
          <input
            ref={inputRef}
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="搜索页面、切换 Profile、发送 Prompt 宏或硬件指令…"
            className="flex-1 bg-transparent text-[13.5px] outline-none"
            style={{ color: "var(--ink-primary)" }}
          />
          <span className="kbd-cap">Esc</span>
        </div>

        <div className="max-h-[340px] overflow-y-auto p-2">
          {filtered.length === 0 ? (
            <div className="py-10 text-center text-[12.5px]" style={{ color: "var(--ink-muted)" }}>
              未找到匹配指令
            </div>
          ) : (
            filtered.map((item, idx) => {
              const active = idx === selectedIdx;
              return (
                <button
                  key={item.id}
                  type="button"
                  onMouseEnter={() => setSelectedIdx(idx)}
                  onClick={() => {
                    item.run();
                    onClose();
                  }}
                  className="w-full flex items-center justify-between gap-3 px-3 py-2.5 rounded-xl text-left cursor-pointer"
                  style={{
                    background: active ? "var(--bg-surface-hover)" : "transparent",
                  }}
                >
                  <div className="flex items-center gap-3 min-w-0">
                    <span
                      className="w-7 h-7 rounded-lg flex items-center justify-center shrink-0"
                      style={{
                        background: active ? "var(--accent-soft)" : "var(--bg-surface-2)",
                        color: active ? "var(--accent-bright)" : "var(--ink-secondary)",
                      }}
                    >
                      {item.icon}
                    </span>
                    <div className="min-w-0">
                      <div
                        className="text-[13px] font-medium truncate"
                        style={{ color: "var(--ink-primary)" }}
                      >
                        {item.title}
                      </div>
                      {item.subtitle && (
                        <div
                          className="text-[11.5px] truncate"
                          style={{ color: "var(--ink-muted)" }}
                        >
                          {item.subtitle}
                        </div>
                      )}
                    </div>
                  </div>
                  <div className="flex items-center gap-2 shrink-0">
                    <span className="text-[11px]" style={{ color: "var(--ink-muted)" }}>
                      {item.group}
                    </span>
                    {item.shortcut && <span className="kbd-cap">Ctrl+{item.shortcut}</span>}
                  </div>
                </button>
              );
            })
          )}
        </div>
      </div>
    </div>
  );
}
