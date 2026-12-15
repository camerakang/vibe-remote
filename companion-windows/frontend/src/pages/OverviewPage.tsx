import {
  ArrowUpRight,
  BatteryCharging,
  Cpu,
  Hand,
  Keyboard,
  Mic,
  Radio,
  ShieldCheck,
  Sparkles,
  Wand2,
} from "lucide-react";
import {
  ActionButton,
  PageHeader,
  SectionCard,
  SegmentedControl,
  SettingRow,
  StatusPill,
  Switch,
} from "@/components/Primitives";
import { RemoteHardwareSvg } from "@/components/RemoteHardwareSvg";
import { RippleWaveform } from "@/components/RippleWaveform";
import { formatVoiceHotkey } from "@/lib/hardwareMeta";
import { api } from "@/lib/tauri";
import type { AppSnapshot, NavTab } from "@/lib/types";

export function OverviewPage({
  snap,
  onSnapshot,
  onNavigate,
  onOpenOnboarding,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
  onNavigate: (tab: NavTab) => void;
  onOpenOnboarding: () => void;
}) {
  const activeProfile =
    snap.profiles.find((p) => p.id === snap.settings.active_profile_id) ?? snap.profiles[0];
  const modeLabel =
    snap.status.connection_mode === 0
      ? "USB-C 有线"
      : snap.status.connection_mode === 1
        ? "2.4G 超窄接收器"
        : "BLE 备用";

  return (
    <div className="space-y-5">
      <PageHeader
        title="控制台概览"
        subtitle="单手语音 AI 编程控制器伴侣 · 一眼掌握连接状态、语音胶囊与快捷切换"
        actions={
          <>
            <ActionButton variant="secondary" onClick={onOpenOnboarding}>
              <Wand2 className="w-3.5 h-3.5" />
              重新运行 3 步引导
            </ActionButton>
            <ActionButton variant="primary" onClick={() => api.previewVoiceHud(false)}>
              <Sparkles className="w-3.5 h-3.5" />
              预览语音胶囊 HUD
            </ActionButton>
          </>
        }
      />

      <div className="grid grid-cols-[240px_1fr] gap-4 items-stretch">
        <div className="surface-card rounded-2xl p-4 flex flex-col items-center justify-between">
          <div className="w-full flex items-center justify-between">
            <StatusPill tone={snap.connected ? "accent" : "amber"} pulse={snap.connected}>
              {snap.connected ? `${modeLabel}` : "待机 / 离线编辑"}
            </StatusPill>
            <span
              className="text-[11.5px] font-mono tabular-nums flex items-center gap-1"
              style={{ color: "var(--ink-secondary)" }}
            >
              <BatteryCharging className="w-3.5 h-3.5" style={{ color: "var(--accent-bright)" }} />
              {snap.status.battery_percent}%
            </span>
          </div>

          <div className="my-2">
            <RemoteHardwareSvg
              selectedControl={null}
              hoveredControl={null}
              livePressedControl={snap.live_pressed_control}
              mirrorLeftHand={snap.settings.mirror_left_hand}
              ledActive={snap.connected || snap.voice_active}
              ledHandsFree={snap.voice_hands_free}
              compact
              onSelect={() => onNavigate("mapping")}
            />
          </div>

          <button
            type="button"
            onClick={() => onNavigate("mapping")}
            className="tactile w-full py-2 px-3 rounded-xl text-[12px] font-medium flex items-center justify-center gap-1.5 border cursor-pointer"
            style={{
              background: "var(--bg-surface-2)",
              borderColor: "var(--border-subtle)",
              color: "var(--ink-primary)",
            }}
          >
            <Keyboard className="w-3.5 h-3.5" style={{ color: "var(--accent-bright)" }} />
            进入交互改键画布
            <ArrowUpRight className="w-3.5 h-3.5" style={{ color: "var(--ink-muted)" }} />
          </button>
        </div>

        <div className="flex flex-col gap-4">
          <div className="grid grid-cols-3 gap-3">
            <button
              type="button"
              onClick={() => onNavigate("device")}
              className="tactile surface-card rounded-2xl p-4 text-left cursor-pointer group"
            >
              <div className="flex items-center justify-between">
                <span
                  className="w-8 h-8 rounded-xl flex items-center justify-center"
                  style={{ background: "var(--accent-soft)", color: "var(--accent-bright)" }}
                >
                  <Cpu className="w-4 h-4" />
                </span>
                <ArrowUpRight
                  className="w-4 h-4 opacity-50 group-hover:opacity-100 transition-opacity"
                  style={{ color: "var(--ink-muted)" }}
                />
              </div>
              <div className="mt-3 text-[12px]" style={{ color: "var(--ink-muted)" }}>
                硬件链路与握持
              </div>
              <div className="mt-0.5 text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                {snap.connected ? `${modeLabel} · CH${snap.status.wireless_channel}` : "等待接入实机"}
              </div>
              <div className="mt-1.5 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
                {snap.settings.mirror_left_hand ? "左手镜像握持" : "右手标准握持"} · {snap.status.rssi_dbm} dBm
              </div>
            </button>

            <button
              type="button"
              onClick={() => onNavigate("voice")}
              className="tactile surface-card rounded-2xl p-4 text-left cursor-pointer group"
            >
              <div className="flex items-center justify-between">
                <span
                  className="w-8 h-8 rounded-xl flex items-center justify-center"
                  style={{ background: "var(--sky-soft)", color: "var(--sky)" }}
                >
                  <Mic className="w-4 h-4" />
                </span>
                <ArrowUpRight
                  className="w-4 h-4 opacity-50 group-hover:opacity-100 transition-opacity"
                  style={{ color: "var(--ink-muted)" }}
                />
              </div>
              <div className="mt-3 text-[12px]" style={{ color: "var(--ink-muted)" }}>
                语音听写引擎
              </div>
              <div
                className="mt-0.5 text-[15px] font-semibold truncate"
                style={{ color: "var(--ink-primary)" }}
              >
                {snap.settings.voice_delivery_mode === "LocalOffline"
                  ? "本地离线极速（GGUF）"
                  : snap.settings.voice_delivery_mode === "BuiltInDirect"
                    ? "云端静默直出（零弹窗）"
                    : snap.settings.voice_hotkey.display}
              </div>
              <div className="mt-1.5 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
                {snap.settings.voice_delivery_mode === "LocalOffline" ? (
                  <span>
                    {snap.local_loaded_model_id
                      ? `已热加载 · ${snap.local_models.find((m) => m.id === snap.local_loaded_model_id)?.family ?? "SenseVoice"}`
                      : "待下载 / 预热模型"}
                  </span>
                ) : snap.settings.voice_delivery_mode === "BuiltInDirect" ? (
                  <span>模型：{snap.settings.built_in_asr.model}</span>
                ) : (
                  <>
                    热键 <span className="kbd-cap ml-1">{formatVoiceHotkey(snap.settings.voice_hotkey)}</span>
                  </>
                )}
              </div>
            </button>

            <button
              type="button"
              onClick={() => onNavigate("audio")}
              className="tactile surface-card rounded-2xl p-4 text-left cursor-pointer group"
            >
              <div className="flex items-center justify-between">
                <span
                  className="w-8 h-8 rounded-xl flex items-center justify-center"
                  style={{ background: "var(--amber-soft)", color: "var(--amber)" }}
                >
                  <ShieldCheck className="w-4 h-4" />
                </span>
                <ArrowUpRight
                  className="w-4 h-4 opacity-50 group-hover:opacity-100 transition-opacity"
                  style={{ color: "var(--ink-muted)" }}
                />
              </div>
              <div className="mt-3 text-[12px]" style={{ color: "var(--ink-muted)" }}>
                默认麦守护与拾音
              </div>
              <div className="mt-0.5 text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                {snap.settings.protect_default_mic ? "防抢麦已开启" : "守护已暂停"}
              </div>
              <div className="mt-1.5 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
                已检测 {snap.available_mics.length} 个输入设备 · 零虚拟驱动
              </div>
            </button>
          </div>

          <SectionCard
            title="高频快控面板"
            subtitle={`当前前台进程：${snap.active_exe} · 激活 Profile：${activeProfile?.name ?? "全局默认"}`}
            right={
              <ActionButton size="sm" onClick={() => api.previewVoiceHud(true)}>
                <Radio className="w-3.5 h-3.5" />
                预览免提锁定 HUD
              </ActionButton>
            }
          >
            <div className="space-y-4">
              <div>
                <div className="text-[11.5px] font-medium mb-2" style={{ color: "var(--ink-muted)" }}>
                  一键切换激活 Profile（实时下发硬件层 0x02）
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {snap.profiles.map((p) => {
                    const active = p.id === snap.settings.active_profile_id;
                    return (
                      <button
                        key={p.id}
                        type="button"
                        onClick={async () => onSnapshot(await api.selectProfile(p.id, "概览快控"))}
                        className="tactile px-3 py-1.5 rounded-xl border text-[12px] font-medium cursor-pointer"
                        style={{
                          background: active ? "var(--accent-soft)" : "var(--bg-surface-2)",
                          borderColor: active ? "var(--accent)" : "var(--border-subtle)",
                          color: active ? "var(--accent-bright)" : "var(--ink-secondary)",
                        }}
                      >
                        {p.name}
                      </button>
                    );
                  })}
                </div>
              </div>

              <div
                className="rounded-xl p-3 border flex items-center justify-between gap-4"
                style={{
                  background: "var(--bg-canvas)",
                  borderColor: "var(--border-subtle)",
                }}
              >
                <div className="flex items-center gap-3">
                  <div
                    className="w-9 h-9 rounded-xl flex items-center justify-center"
                    style={{ background: "var(--accent-soft)", color: "var(--accent-bright)" }}
                  >
                    <Hand className="w-4 h-4" />
                  </div>
                  <div>
                    <div className="text-[13px] font-medium" style={{ color: "var(--ink-primary)" }}>
                      {snap.voice_active ? "正在采集硬件 11 频段声纹…" : "声纹胶囊待命中"}
                    </div>
                    <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                      多屏跟随光标显示，使用 Win32 SWP_NOACTIVATE 永不抢 IDE 焦点
                    </div>
                  </div>
                </div>
                <RippleWaveform
                  bands={snap.voice_bands}
                  level={
                    snap.voice_bands.reduce((a, b) => a + b, 0) /
                    Math.max(1, snap.voice_bands.length)
                  }
                  active={snap.voice_active}
                  arming={snap.voice_arming}
                  accentColor={snap.voice_hands_free ? "var(--amber)" : "var(--accent-bright)"}
                  height={22}
                />
              </div>
            </div>
          </SectionCard>
        </div>
      </div>

      <SectionCard title="悬浮视觉反馈与系统常驻" padded={false}>
        <SettingRow
          title="录音时显示非抢焦点语音胶囊 HUD"
          description="自动识别鼠标所在显示器，支持预热波纹、240Hz 弹簧阻尼声纹与免提锁定琥珀态"
          right={
            <Switch
              checked={snap.settings.show_floating_hud}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ show_floating_hud: v }))
              }
            />
          }
        />
        <SettingRow
          title="悬浮胶囊停靠位置"
          description="顶部停靠适合习惯灵动岛视线的用户，底部停靠更靠近代码编辑器输入框"
          right={
            <SegmentedControl
              layoutId="hud-pos-seg"
              value={snap.settings.hud_position}
              onChange={async (pos) =>
                onSnapshot(await api.updateGeneralSettings({ hud_position: pos }))
              }
              options={[
                { value: "bottom", label: "屏幕底部居中" },
                { value: "top", label: "屏幕顶部吸附" },
              ]}
            />
          }
        />
        <SettingRow
          title="切换 Profile / Fn 层 / 发送宏时显示轻量微标签"
          description="复用同一悬浮容器平滑形变，2.4 秒后自动淡出不打断敲代码"
          right={
            <Switch
              checked={snap.settings.show_micro_toast}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ show_micro_toast: v }))
              }
            />
          }
        />
        <SettingRow
          title="按前台窗口自动切换硬件 Profile"
          description="通过 SetWinEventHook 在 <5ms 内感知应用切换并下发 0x02 指令"
          right={
            <Switch
              checked={snap.settings.auto_switch_profile}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ auto_switch_profile: v }))
              }
            />
          }
        />
        <SettingRow
          title="开机静默启动并常驻系统托盘"
          description="写入当前用户 HKCU Run 注册表项，以 --background 启动不弹窗"
          right={
            <Switch
              checked={snap.settings.launch_at_login}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ launch_at_login: v }))
              }
            />
          }
        />
      </SectionCard>
    </div>
  );
}
