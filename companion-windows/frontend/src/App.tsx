import { useEffect, useMemo, useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import {
  AppWindow,
  BatteryCharging,
  Cpu,
  Info,
  Keyboard,
  LayoutDashboard,
  Mic,
  Minus,
  Moon,
  Search,
  ShieldCheck,
  Square,
  Sun,
  Terminal,
  X,
} from "lucide-react";
import { CommandPalette } from "@/components/CommandPalette";
import { OnboardingWizard } from "@/components/OnboardingWizard";
import { OverviewPage } from "@/pages/OverviewPage";
import { MappingPage } from "@/pages/MappingPage";
import { MacrosPage } from "@/pages/MacrosPage";
import { VoicePage } from "@/pages/VoicePage";
import { DevicePage } from "@/pages/DevicePage";
import { AudioPage } from "@/pages/AudioPage";
import { AppsPage } from "@/pages/AppsPage";
import { AboutPage } from "@/pages/AboutPage";
import { api, listenState, winControls } from "@/lib/tauri";
import type { AppSnapshot, NavTab, VoiceHotkeyWin } from "@/lib/types";

interface NavItem {
  id: NavTab;
  group: 1 | 2 | 3;
  label: string;
  icon: React.ReactNode;
  discoveryKey?: string;
  discoveryMinLaunch?: number;
}

const NAV_ITEMS: NavItem[] = [
  { id: "overview", group: 1, label: "概览控制台", icon: <LayoutDashboard className="w-4 h-4" /> },
  {
    id: "mapping",
    group: 1,
    label: "按键映射",
    icon: <Keyboard className="w-4 h-4" />,
    discoveryKey: "mapping_canvas",
    discoveryMinLaunch: 2,
  },
  {
    id: "macros",
    group: 1,
    label: "Prompt 宏",
    icon: <Terminal className="w-4 h-4" />,
    discoveryKey: "prompt_macros",
    discoveryMinLaunch: 3,
  },
  { id: "voice", group: 2, label: "语音集成", icon: <Mic className="w-4 h-4" /> },
  { id: "device", group: 2, label: "我的设备", icon: <Cpu className="w-4 h-4" /> },
  { id: "audio", group: 2, label: "音频防抢麦", icon: <ShieldCheck className="w-4 h-4" /> },
  { id: "apps", group: 2, label: "应用集成", icon: <AppWindow className="w-4 h-4" /> },
  { id: "about", group: 3, label: "关于与固件", icon: <Info className="w-4 h-4" /> },
];

export function App() {
  const [snap, setSnap] = useState<AppSnapshot | null>(null);
  const [presets, setPresets] = useState<VoiceHotkeyWin[]>([]);
  const [tab, setTab] = useState<NavTab>("overview");
  const [cmdOpen, setCmdOpen] = useState(false);
  const [onboardingOpen, setOnboardingOpen] = useState(false);

  useEffect(() => {
    let unlisten: (() => void) | null = null;
    Promise.all([api.getState(), api.getVoicePresets()]).then(([s, p]) => {
      setSnap(s);
      setPresets(p);
      document.documentElement.classList.toggle("dark", s.settings.dark_mode);
      if (!s.settings.completed_onboarding) {
        setOnboardingOpen(true);
      }
    });

    listenState((next) => {
      setSnap(next);
      document.documentElement.classList.toggle("dark", next.settings.dark_mode);
    }).then((fn) => {
      unlisten = fn;
    });

    return () => unlisten?.();
  }, []);

  // Global keyboard shortcuts: Ctrl+K command palette, Ctrl+1..5 quick tab jump
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
        e.preventDefault();
        setCmdOpen((v) => !v);
      } else if ((e.ctrlKey || e.metaKey) && !e.shiftKey && !e.altKey) {
        const numMap: Record<string, NavTab> = {
          "1": "overview",
          "2": "mapping",
          "3": "macros",
          "4": "voice",
          "5": "device",
        };
        const target = numMap[e.key];
        if (target) {
          e.preventDefault();
          setTab(target);
        }
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, []);

  // Rerun re_ui progressive discovery budget: at most ONE subtle discovery dot at a time,
  // suppressed on launch 1 and while onboarding is open.
  const activeDiscoveryTab = useMemo<NavTab | null>(() => {
    if (!snap || onboardingOpen || snap.settings.launch_count < 2) return null;
    for (const item of NAV_ITEMS) {
      if (
        item.discoveryKey &&
        item.discoveryMinLaunch &&
        snap.settings.launch_count >= item.discoveryMinLaunch &&
        !snap.settings.dismissed_discoveries.includes(item.discoveryKey)
      ) {
        return item.id;
      }
    }
    return null;
  }, [snap, onboardingOpen]);

  const navigateTo = (next: NavTab) => {
    setTab(next);
    const item = NAV_ITEMS.find((i) => i.id === next);
    if (
      snap &&
      item?.discoveryKey &&
      !snap.settings.dismissed_discoveries.includes(item.discoveryKey)
    ) {
      api.dismissDiscovery(item.discoveryKey).then(setSnap).catch(() => {});
    }
  };

  if (!snap) {
    return (
      <div className="h-full w-full flex items-center justify-center" style={{ background: "var(--bg-canvas)" }}>
        <div className="text-[13px]" style={{ color: "var(--ink-muted)" }}>
          正在连接 Vibe Remote 本地核心…
        </div>
      </div>
    );
  }

  const activeProfile =
    snap.profiles.find((p) => p.id === snap.settings.active_profile_id) ?? snap.profiles[0];

  return (
    <div
      className="h-full w-full flex flex-col overflow-hidden"
      style={{ background: "var(--bg-canvas)", color: "var(--ink-primary)" }}
    >
      {/* Integrated Frameless Custom Title Bar (inspired by egui-desktop & gpui-kit) */}
      <header
        data-tauri-drag-region
        onDoubleClick={() => winControls.toggleMaximize()}
        className="h-9 shrink-0 flex items-center justify-between px-3 border-b"
        style={{
          background: "var(--bg-sidebar)",
          borderColor: "var(--border-subtle)",
        }}
      >
        <div className="flex items-center gap-2.5 pointer-events-none">
          <div
            className="w-5 h-5 rounded-md flex items-center justify-center font-bold text-[10px] tracking-tight"
            style={{
              background: "linear-gradient(135deg, #10b981 0%, #059669 100%)",
              color: "#ffffff",
            }}
          >
            VR
          </div>
          <span className="text-[12.5px] font-semibold tracking-tight">Vibe Remote</span>
          <span
            className="text-[11px] px-2 py-0.5 rounded-full flex items-center gap-1.5"
            style={{
              background: snap.connected ? "var(--accent-soft)" : "var(--bg-surface-2)",
              color: snap.connected ? "var(--accent-bright)" : "var(--ink-muted)",
            }}
          >
            <span
              className={`w-1.5 h-1.5 rounded-full ${snap.connected ? "vibe-live-dot" : ""}`}
              style={{ background: snap.connected ? "var(--accent-bright)" : "var(--ink-muted)" }}
            />
            {snap.connected ? `已连接 · ${snap.status.battery_percent}%` : "离线编辑态"}
          </span>
        </div>

        {/* Center Quick Command Palette Trigger */}
        <button
          type="button"
          onClick={() => setCmdOpen(true)}
          className="tactile h-6.5 px-2.5 rounded-lg border flex items-center gap-2 text-[11.5px] cursor-pointer"
          style={{
            background: "var(--bg-surface)",
            borderColor: "var(--border-subtle)",
            color: "var(--ink-muted)",
          }}
        >
          <Search className="w-3 h-3" />
          <span>快速搜索命令或切换 Profile…</span>
          <span className="kbd-cap text-[10px] h-[18px]">Ctrl+K</span>
        </button>

        {/* Right Theme Toggle + Native Window Controls */}
        <div className="flex items-center gap-1">
          <button
            type="button"
            onClick={async () =>
              setSnap(await api.updateGeneralSettings({ dark_mode: !snap.settings.dark_mode }))
            }
            className="tactile w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer"
            style={{ color: "var(--ink-secondary)" }}
            title={snap.settings.dark_mode ? "切换浅色外观" : "切换深色外观"}
          >
            {snap.settings.dark_mode ? <Sun className="w-3.5 h-3.5" /> : <Moon className="w-3.5 h-3.5" />}
          </button>
          <button
            type="button"
            onClick={() => winControls.minimize()}
            className="tactile w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer hover:bg-white/10"
            style={{ color: "var(--ink-secondary)" }}
            aria-label="最小化"
          >
            <Minus className="w-3.5 h-3.5" />
          </button>
          <button
            type="button"
            onClick={() => winControls.toggleMaximize()}
            className="tactile w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer hover:bg-white/10"
            style={{ color: "var(--ink-secondary)" }}
            aria-label="最大化"
          >
            <Square className="w-3 h-3" />
          </button>
          <button
            type="button"
            onClick={() => winControls.hideToTray()}
            className="tactile w-7 h-7 rounded-lg flex items-center justify-center cursor-pointer hover:bg-rose-500/20 hover:text-rose-400"
            style={{ color: "var(--ink-secondary)" }}
            title="最小化到系统托盘继续运行"
            aria-label="最小化到托盘"
          >
            <X className="w-3.5 h-3.5" />
          </button>
        </div>
      </header>

      {/* Main Split Body */}
      <div className="flex-1 min-h-0 flex">
        {/* Compact Grouped Sidebar with Spring Active Indicator */}
        <aside
          className="w-[188px] shrink-0 border-r flex flex-col justify-between p-2.5"
          style={{
            background: "var(--bg-sidebar)",
            borderColor: "var(--border-subtle)",
          }}
        >
          <nav className="space-y-4">
            {([1, 2, 3] as const).map((grp) => (
              <div key={grp} className="space-y-0.5">
                <div
                  className="px-2.5 pb-1 text-[10.5px] font-semibold uppercase tracking-wider"
                  style={{ color: "var(--ink-muted)" }}
                >
                  {grp === 1 ? "核心工作台" : grp === 2 ? "硬件与集成" : "系统维护"}
                </div>
                {NAV_ITEMS.filter((i) => i.group === grp).map((item) => {
                  const active = tab === item.id;
                  const showDot = activeDiscoveryTab === item.id;
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => navigateTo(item.id)}
                      className="tactile relative w-full flex items-center justify-between px-2.5 py-2 rounded-xl text-[13px] font-medium cursor-pointer"
                      style={{
                        color: active ? "var(--ink-primary)" : "var(--ink-secondary)",
                      }}
                    >
                      {active && (
                        <motion.span
                          layoutId="sidebar-active-pill"
                          transition={{ type: "spring", stiffness: 520, damping: 38 }}
                          className="absolute inset-0 rounded-xl border"
                          style={{
                            background: "var(--bg-surface)",
                            borderColor: "var(--border-strong)",
                            boxShadow: "0 1px 2px rgba(0,0,0,0.16)",
                          }}
                        />
                      )}
                      <span className="relative z-10 flex items-center gap-2.5">
                        <span style={{ color: active ? "var(--accent-bright)" : "var(--ink-muted)" }}>
                          {item.icon}
                        </span>
                        {item.label}
                      </span>
                      {showDot && (
                        <span
                          className="relative z-10 w-2 h-2 rounded-full"
                          style={{ background: "var(--accent-bright)" }}
                        />
                      )}
                    </button>
                  );
                })}
              </div>
            ))}
          </nav>

          {/* Bottom Live Telemetry Footer Pill */}
          <div
            className="rounded-xl p-2.5 border space-y-1.5"
            style={{
              background: "var(--bg-surface)",
              borderColor: "var(--border-subtle)",
            }}
          >
            <div className="flex items-center justify-between text-[11px]">
              <span style={{ color: "var(--ink-muted)" }}>当前 Profile</span>
              <span
                className="font-semibold truncate max-w-[92px]"
                style={{ color: "var(--accent-bright)" }}
              >
                {activeProfile?.name}
              </span>
            </div>
            <div className="flex items-center justify-between text-[11px]">
              <span className="flex items-center gap-1" style={{ color: "var(--ink-muted)" }}>
                <BatteryCharging className="w-3 h-3" style={{ color: "var(--accent-bright)" }} />
                电量
              </span>
              <span className="font-mono tabular-nums" style={{ color: "var(--ink-primary)" }}>
                {snap.status.battery_percent}% · {snap.status.rssi_dbm} dBm
              </span>
            </div>
          </div>
        </aside>

        {/* Scrollable Content Stage with Crisp Page Transition */}
        <main className="flex-1 min-w-0 overflow-y-auto px-7 py-6">
          <div className="max-w-[1040px] mx-auto">
            <AnimatePresence mode="wait" initial={false}>
              <motion.div
                key={tab}
                initial={{ opacity: 0, y: 6 }}
                animate={{ opacity: 1, y: 0 }}
                exit={{ opacity: 0, y: -4 }}
                transition={{ duration: 0.16, ease: [0.23, 1, 0.32, 1] }}
              >
                {tab === "overview" && (
                  <OverviewPage
                    snap={snap}
                    onSnapshot={setSnap}
                    onNavigate={navigateTo}
                    onOpenOnboarding={() => setOnboardingOpen(true)}
                  />
                )}
                {tab === "mapping" && <MappingPage snap={snap} onSnapshot={setSnap} />}
                {tab === "macros" && <MacrosPage snap={snap} onSnapshot={setSnap} />}
                {tab === "voice" && <VoicePage snap={snap} presets={presets} onSnapshot={setSnap} />}
                {tab === "device" && <DevicePage snap={snap} onSnapshot={setSnap} />}
                {tab === "audio" && <AudioPage snap={snap} onSnapshot={setSnap} />}
                {tab === "apps" && <AppsPage snap={snap} onSnapshot={setSnap} />}
                {tab === "about" && <AboutPage snap={snap} onSnapshot={setSnap} />}
              </motion.div>
            </AnimatePresence>
          </div>
        </main>
      </div>

      <CommandPalette
        open={cmdOpen}
        onClose={() => setCmdOpen(false)}
        snap={snap}
        onNavigate={navigateTo}
        onSelectProfile={async (id) => setSnap(await api.selectProfile(id, "命令面板"))}
        onPreviewHud={(hf) => api.previewVoiceHud(hf)}
        onToggleDark={async () =>
          setSnap(await api.updateGeneralSettings({ dark_mode: !snap.settings.dark_mode }))
        }
        onToggleMirror={async () =>
          setSnap(await api.setMirrorLeftHand(!snap.settings.mirror_left_hand))
        }
        onTriggerMacro={(id) => api.triggerMacroById(id)}
        onOpenOnboarding={() => setOnboardingOpen(true)}
        onSyncHardware={async () =>
          setSnap(await api.syncMappingsToHardware(snap.settings.active_profile_id))
        }
      />

      <AnimatePresence>
        {onboardingOpen && (
          <OnboardingWizard
            open={onboardingOpen}
            snap={snap}
            presets={presets}
            onClose={() => setOnboardingOpen(false)}
            onSnapshot={setSnap}
          />
        )}
      </AnimatePresence>
    </div>
  );
}
