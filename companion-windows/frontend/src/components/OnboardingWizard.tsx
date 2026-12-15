import { useEffect, useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import {
  ArrowRight,
  Check,
  CheckCircle2,
  Mic,
  Radio,
  ShieldCheck,
  Sparkles,
  Usb,
  Volume2,
  X,
} from "lucide-react";
import { ActionButton, MicRmsMeter, StatusPill } from "./Primitives";
import { RemoteHardwareSvg } from "./RemoteHardwareSvg";
import { api } from "@/lib/tauri";
import { formatVoiceHotkey } from "@/lib/hardwareMeta";
import type { AppSnapshot, VoiceHotkeyWin } from "@/lib/types";

/**
 * 3-step interactive onboarding flow combining:
 * - Handy TryIt.tsx (hands-on try-it sandbox + finish -> tray orientation cue)
 * - VoiceInk OnboardingExperienceCard (left sample prompt -> right live notes box)
 * - Real hardware handshake + real WinMM microphone RMS level test
 */
interface OnboardingWizardProps {
  open: boolean;
  snap: AppSnapshot;
  presets: VoiceHotkeyWin[];
  onClose: () => void;
  onSnapshot: (s: AppSnapshot) => void;
}

export function OnboardingWizard({
  open,
  snap,
  presets,
  onClose,
  onSnapshot,
}: OnboardingWizardProps) {
  const [step, setStep] = useState(0);
  const [dir, setDir] = useState(1);
  const [sandboxText, setSandboxText] = useState("");
  const [testedHud, setTestedHud] = useState(false);
  const [trayCelebrate, setTrayCelebrate] = useState(false);

  useEffect(() => {
    if (open) {
      setStep(0);
      setDir(1);
      setTrayCelebrate(false);
    }
  }, [open]);

  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);

  if (!open) return null;

  const goto = (next: number) => {
    setDir(next >= step ? 1 : -1);
    setStep(next);
  };

  const finish = async () => {
    setTrayCelebrate(true);
    const next = await api.updateGeneralSettings({ completed_onboarding: true });
    onSnapshot(next);
    window.setTimeout(() => {
      onClose();
    }, 950);
  };

  const steps = [
    { title: "连接硬件", desc: "2.4G / USB-C 免驱握手" },
    { title: "拾音与守护", desc: "防抢麦 + 实时电平自检" },
    { title: "动手试说", desc: "绑定听写工具并实测闭环" },
  ];

  const modeLabel =
    snap.status.connection_mode === 0
      ? "USB-C 有线"
      : snap.status.connection_mode === 1
        ? "2.4G 超窄接收器"
        : "BLE 备用";

  return (
    <motion.div
      initial={{ opacity: 0 }}
      animate={{ opacity: 1 }}
      exit={{ opacity: 0 }}
      transition={{ duration: 0.18 }}
      className="fixed inset-0 z-50 flex items-center justify-center p-6"
      style={{ background: "rgba(5, 7, 11, 0.72)", backdropFilter: "blur(6px)" }}
    >
      <motion.div
        initial={{ opacity: 0, scale: 0.95, y: 8 }}
        animate={{ opacity: 1, scale: 1, y: 0 }}
        exit={{ opacity: 0, scale: 0.96, y: 6 }}
        transition={{ duration: 0.24, ease: [0.23, 1, 0.32, 1] }}
        className="w-full max-w-[780px] rounded-3xl border overflow-hidden flex flex-col"
        style={{
          background: "var(--bg-surface)",
          borderColor: "var(--border-strong)",
          boxShadow: "var(--shadow-float)",
        }}
      >
        <div
          className="px-6 py-4 border-b flex items-center justify-between gap-4"
          style={{ borderColor: "var(--border-subtle)" }}
        >
          <div className="flex items-center gap-6">
            {steps.map((s, idx) => {
              const done = idx < step;
              const current = idx === step;
              return (
                <button
                  key={s.title}
                  type="button"
                  onClick={() => goto(idx)}
                  className="flex items-center gap-2.5 text-left cursor-pointer group"
                >
                  <span
                    className="w-6 h-6 rounded-full flex items-center justify-center text-[11px] font-semibold transition-colors"
                    style={{
                      background: done || current ? "var(--accent)" : "var(--bg-surface-2)",
                      color: done || current ? "#fff" : "var(--ink-muted)",
                    }}
                  >
                    {done ? <Check className="w-3.5 h-3.5" /> : idx + 1}
                  </span>
                  <div>
                    <div
                      className="text-[12.5px] font-semibold"
                      style={{
                        color: current ? "var(--ink-primary)" : "var(--ink-muted)",
                      }}
                    >
                      {s.title}
                    </div>
                    <div className="text-[10.5px]" style={{ color: "var(--ink-muted)" }}>
                      {s.desc}
                    </div>
                  </div>
                </button>
              );
            })}
          </div>

          <button
            type="button"
            onClick={onClose}
            className="tactile w-8 h-8 rounded-xl flex items-center justify-center cursor-pointer"
            style={{ color: "var(--ink-muted)", background: "var(--bg-surface-2)" }}
            aria-label="关闭向导"
          >
            <X className="w-4 h-4" />
          </button>
        </div>

        <div className="relative min-h-[385px] px-7 py-6 overflow-hidden">
          <AnimatePresence mode="wait" initial={false}>
            {trayCelebrate ? (
              <motion.div
                key="done-stage"
                initial={{ opacity: 0, scale: 0.95 }}
                animate={{ opacity: 1, scale: 1 }}
                className="h-[340px] flex flex-col items-center justify-center text-center"
              >
                <motion.div
                  initial={{ scale: 0.7 }}
                  animate={{ scale: 1 }}
                  transition={{ type: "spring", stiffness: 420, damping: 24 }}
                  className="w-16 h-16 rounded-2xl flex items-center justify-center mb-4"
                  style={{ background: "var(--accent-soft)", color: "var(--accent-bright)" }}
                >
                  <CheckCircle2 className="w-8 h-8" />
                </motion.div>
                <h2 className="text-[19px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                  全部就绪，已常驻系统托盘
                </h2>
                <p className="mt-2 text-[13px] max-w-[420px]" style={{ color: "var(--ink-muted)" }}>
                  关闭主窗口不会中断后台服务。随时按遥控器侧键说话，或在右下角托盘图标快速切换 Profile 与握持镜像。
                </p>
              </motion.div>
            ) : step === 0 ? (
              <motion.div
                key="step-0"
                initial={{ opacity: 0, x: dir * 24 }}
                animate={{ opacity: 1, x: 0 }}
                exit={{ opacity: 0, x: -dir * 24 }}
                transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
                className="grid grid-cols-[200px_1fr] gap-7 items-center"
              >
                <div
                  className="rounded-2xl py-4 flex flex-col items-center justify-center border"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: "var(--border-subtle)",
                  }}
                >
                  <RemoteHardwareSvg
                    selectedControl={null}
                    hoveredControl={null}
                    livePressedControl={snap.live_pressed_control}
                    mirrorLeftHand={snap.settings.mirror_left_hand}
                    ledActive={snap.connected || snap.voice_active}
                    compact
                  />
                </div>

                <div className="space-y-4">
                  <StatusPill tone={snap.connected ? "accent" : "amber"} pulse={snap.connected}>
                    {snap.connected
                      ? `已握手 · ${modeLabel} · 电量 ${snap.status.battery_percent}%`
                      : "等待插入接收器或 USB-C（离线也可先配置）"}
                  </StatusPill>
                  <h2 className="text-[21px] font-semibold tracking-tight" style={{ color: "var(--ink-primary)" }}>
                    插上 2.4G 接收器，零驱动即刻上线
                  </h2>
                  <p className="text-[13px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
                    Vibe Remote 硬件原生枚举为标准 UAC 1.0 麦克风 + 键鼠 + 64 字节双向 Vendor HID。按下任意实体键，左侧硬件图会实时亮起回显。
                  </p>

                  <div className="grid grid-cols-2 gap-3 pt-1">
                    <div className="surface-card-2 rounded-xl p-3">
                      <div className="flex items-center gap-2 text-[12px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                        <Usb className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />
                        当前握持方式
                      </div>
                      <div className="mt-2 flex gap-1.5">
                        <ActionButton
                          size="sm"
                          variant={!snap.settings.mirror_left_hand ? "primary" : "secondary"}
                          onClick={async () => onSnapshot(await api.setMirrorLeftHand(false))}
                        >
                          右手标准
                        </ActionButton>
                        <ActionButton
                          size="sm"
                          variant={snap.settings.mirror_left_hand ? "primary" : "secondary"}
                          onClick={async () => onSnapshot(await api.setMirrorLeftHand(true))}
                        >
                          左手镜像
                        </ActionButton>
                      </div>
                    </div>

                    <div className="surface-card-2 rounded-xl p-3">
                      <div className="flex items-center gap-2 text-[12px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                        <Radio className="w-4 h-4" style={{ color: "var(--sky)" }} />
                        模拟按键回显
                      </div>
                      <p className="mt-1 text-[11px]" style={{ color: "var(--ink-muted)" }}>
                        手里还没拿实机？点一下看左侧硬件图实时脉动
                      </p>
                      <div className="mt-2">
                        <ActionButton
                          size="sm"
                          onClick={() => api.simulateControlPress("SideRight")}
                        >
                          脉冲测试 PTT 侧键
                        </ActionButton>
                      </div>
                    </div>
                  </div>
                </div>
              </motion.div>
            ) : step === 1 ? (
              <motion.div
                key="step-1"
                initial={{ opacity: 0, x: dir * 24 }}
                animate={{ opacity: 1, x: 0 }}
                exit={{ opacity: 0, x: -dir * 24 }}
                transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
                className="space-y-4"
              >
                <StatusPill tone="accent">零虚拟声卡 · 原生 UAC 1.0 + 默认麦守护</StatusPill>
                <h2 className="text-[20px] font-semibold tracking-tight" style={{ color: "var(--ink-primary)" }}>
                  确认麦克风正常拾音，且不抢占会议默认麦
                </h2>
                <p className="text-[13px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
                  开启默认麦防劫持保护后，插上接收器不会让飞书 / 腾讯会议 / Zoom 突然静音；下方可直接跑一次 3 秒真实硬件拾音电平检测。
                </p>

                <div className="grid grid-cols-2 gap-4 pt-1">
                  <div className="surface-card-2 rounded-2xl p-4 space-y-3">
                    <div className="flex items-center justify-between">
                      <div className="flex items-center gap-2 text-[13px] font-semibold">
                        <Volume2 className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />
                        3 秒实时拾音电平自检
                      </div>
                      <span className="text-[11.5px] font-mono tabular-nums" style={{ color: "var(--ink-muted)" }}>
                        {snap.mic_peak_rms !== null
                          ? `峰值 ${Math.round(snap.mic_peak_rms * 100)}%`
                          : "待检测"}
                      </span>
                    </div>
                    <MicRmsMeter
                      liveRms={snap.mic_live_rms}
                      peakRms={snap.mic_peak_rms}
                      active={snap.mic_test_active}
                    />
                    <div className="flex items-center justify-between pt-1">
                      <span className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                        {snap.mic_test_error
                          ? snap.mic_test_error
                          : snap.mic_test_active
                            ? "请正常说两句话，正在采集 16kHz PCM…"
                            : `已识别 ${snap.available_mics.length} 个 Windows 输入设备`}
                      </span>
                      <ActionButton
                        size="sm"
                        variant="primary"
                        disabled={snap.mic_test_active}
                        onClick={() => api.startMicTest()}
                      >
                        <Mic className="w-3.5 h-3.5" />
                        {snap.mic_test_active ? "采集中…" : "开始 3 秒测试"}
                      </ActionButton>
                    </div>
                  </div>

                  <div className="surface-card-2 rounded-2xl p-4 flex flex-col justify-between">
                    <div>
                      <div className="flex items-center gap-2 text-[13px] font-semibold">
                        <ShieldCheck className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />
                        系统默认麦克风守护
                      </div>
                      <p className="mt-1.5 text-[12px] leading-relaxed" style={{ color: "var(--ink-muted)" }}>
                        保持当前主力麦克风供日常会议使用，仅在按下遥控器 PTT 侧键时由语音听写软件拾音。
                      </p>
                    </div>
                    <div className="pt-3 flex items-center justify-between">
                      <StatusPill tone={snap.settings.protect_default_mic ? "accent" : "neutral"}>
                        {snap.settings.protect_default_mic ? "守护已开启" : "已关闭"}
                      </StatusPill>
                      <ActionButton
                        size="sm"
                        onClick={async () =>
                          onSnapshot(
                            await api.updateGeneralSettings({
                              protect_default_mic: !snap.settings.protect_default_mic,
                            }),
                          )
                        }
                      >
                        {snap.settings.protect_default_mic ? "暂时关闭" : "开启守护"}
                      </ActionButton>
                    </div>
                  </div>
                </div>
              </motion.div>
            ) : (
              <motion.div
                key="step-2"
                initial={{ opacity: 0, x: dir * 24 }}
                animate={{ opacity: 1, x: 0 }}
                exit={{ opacity: 0, x: -dir * 24 }}
                transition={{ duration: 0.22, ease: [0.23, 1, 0.32, 1] }}
                className="space-y-4"
              >
                <div className="flex items-center justify-between">
                  <div>
                    <h2 className="text-[19px] font-semibold tracking-tight" style={{ color: "var(--ink-primary)" }}>
                      选定你的语音听写工具，当场试说一句
                    </h2>
                    <p className="mt-0.5 text-[12.5px]" style={{ color: "var(--ink-muted)" }}>
                      当前热键：<span className="kbd-cap mx-1">{formatVoiceHotkey(snap.settings.voice_hotkey)}</span>
                      · 按遥控器右侧 PTT 键或点下方按钮预览悬浮胶囊
                    </p>
                  </div>
                  <ActionButton
                    size="sm"
                    variant="secondary"
                    onClick={() => {
                      setTestedHud(true);
                      api.previewVoiceHud(false);
                    }}
                  >
                    <Sparkles className="w-3.5 h-3.5" />
                    预览胶囊 HUD
                  </ActionButton>
                </div>

                <div className="flex flex-wrap gap-1.5">
                  {presets.slice(0, 5).map((preset) => {
                    const active =
                      preset.vk_code === snap.settings.voice_hotkey.vk_code &&
                      preset.ctrl === snap.settings.voice_hotkey.ctrl &&
                      preset.win === snap.settings.voice_hotkey.win;
                    return (
                      <button
                        key={preset.display}
                        type="button"
                        onClick={async () => onSnapshot(await api.updateVoiceHotkey(preset))}
                        className="tactile px-3 py-1.5 rounded-xl border text-[12px] font-medium cursor-pointer"
                        style={{
                          background: active ? "var(--accent-soft)" : "var(--bg-surface-2)",
                          borderColor: active ? "var(--accent)" : "var(--border-subtle)",
                          color: active ? "var(--accent-bright)" : "var(--ink-secondary)",
                        }}
                      >
                        {preset.display}
                      </button>
                    );
                  })}
                </div>

                <div className="grid grid-cols-[1fr_auto_1.25fr] gap-3 items-center pt-1">
                  <div className="surface-card-2 rounded-2xl p-4 h-[160px] flex flex-col justify-between">
                    <span className="text-[11px] font-semibold uppercase tracking-wider" style={{ color: "var(--accent-bright)" }}>
                      试着念出这一句
                    </span>
                    <p className="text-[14.5px] font-medium leading-relaxed" style={{ color: "var(--ink-primary)" }}>
                      “帮我把当前分支的单元测试跑一遍，如果有报错直接给出修复方案。”
                    </p>
                    <span className="text-[11px]" style={{ color: "var(--ink-muted)" }}>
                      光标点进右侧草稿箱后，按遥控器 PTT 即可体验
                    </span>
                  </div>

                  <div
                    className="w-8 h-8 rounded-full flex items-center justify-center shrink-0"
                    style={{ background: "var(--accent)", color: "#fff" }}
                  >
                    <ArrowRight className="w-4 h-4" />
                  </div>

                  <div
                    className="rounded-2xl border overflow-hidden h-[160px] flex flex-col"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: sandboxText.trim() ? "var(--accent)" : "var(--border-strong)",
                    }}
                  >
                    <div
                      className="h-8 px-3 border-b flex items-center justify-between"
                      style={{
                        background: "var(--bg-surface-2)",
                        borderColor: "var(--border-subtle)",
                      }}
                    >
                      <div className="flex items-center gap-1.5">
                        <span className="w-2.5 h-2.5 rounded-full bg-rose-400/70" />
                        <span className="w-2.5 h-2.5 rounded-full bg-amber-400/70" />
                        <span className="w-2.5 h-2.5 rounded-full bg-emerald-400/70" />
                        <span className="ml-2 text-[11px] font-medium" style={{ color: "var(--ink-secondary)" }}>
                          试说沙盒笔记
                        </span>
                      </div>
                      {(sandboxText.trim().length > 0 || testedHud) && (
                        <span className="text-[10.5px] font-medium" style={{ color: "var(--accent-bright)" }}>
                          已验证
                        </span>
                      )}
                    </div>
                    <textarea
                      value={sandboxText}
                      onChange={(e) => setSandboxText(e.target.value)}
                      placeholder="点这里聚焦光标，按下侧键开口说话，文字会直接落在这里…"
                      className="flex-1 w-full bg-transparent p-3 text-[13px] resize-none outline-none leading-relaxed"
                      style={{ color: "var(--ink-primary)" }}
                    />
                  </div>
                </div>
              </motion.div>
            )}
          </AnimatePresence>
        </div>

        <div
          className="px-6 py-4 border-t flex items-center justify-between"
          style={{
            background: "var(--bg-sidebar)",
            borderColor: "var(--border-subtle)",
          }}
        >
          <button
            type="button"
            onClick={finish}
            className="text-[12px] cursor-pointer hover:underline"
            style={{ color: "var(--ink-muted)" }}
          >
            跳过引导，稍后再说
          </button>

          <div className="flex items-center gap-2">
            {step > 0 && !trayCelebrate && (
              <ActionButton variant="secondary" onClick={() => goto(step - 1)}>
                上一步
              </ActionButton>
            )}
            {step < 2 ? (
              <ActionButton variant="primary" onClick={() => goto(step + 1)}>
                下一步
                <ArrowRight className="w-3.5 h-3.5" />
              </ActionButton>
            ) : (
              <ActionButton variant="primary" onClick={finish} disabled={trayCelebrate}>
                <Check className="w-3.5 h-3.5" />
                完成并进入工作台
              </ActionButton>
            )}
          </div>
        </div>
      </motion.div>
    </motion.div>
  );
}
