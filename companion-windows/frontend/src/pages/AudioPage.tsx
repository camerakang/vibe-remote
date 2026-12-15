import { Mic, RefreshCw, ShieldCheck, Volume2 } from "lucide-react";
import {
  ActionButton,
  MicRmsMeter,
  PageHeader,
  SectionCard,
  SettingRow,
  StatusPill,
  Switch,
} from "@/components/Primitives";
import { api } from "@/lib/tauri";
import type { AppSnapshot } from "@/lib/types";

export function AudioPage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const vibeDetected = snap.available_mics.some((m) =>
    m.name.toLowerCase().includes("vibe remote"),
  );

  return (
    <div className="space-y-5">
      <PageHeader
        title="音频拾音与防抢麦守护"
        subtitle="硬件原生免驱 UAC 1.0 麦克风（16kHz / 16-bit），无需任何虚拟声卡驱动"
        actions={
          <ActionButton
            size="sm"
            variant="secondary"
            onClick={async () => onSnapshot(await api.refreshMics())}
          >
            <RefreshCw className="w-3.5 h-3.5" />
            刷新录音设备
          </ActionButton>
        }
      />

      {snap.mic_guard_notice && (
        <div
          className="rounded-2xl p-4 border flex items-start gap-3"
          style={{
            background: "var(--amber-soft)",
            borderColor: "rgba(245, 158, 11, 0.4)",
          }}
        >
          <ShieldCheck className="w-5 h-5 shrink-0 mt-0.5" style={{ color: "var(--amber)" }} />
          <div className="text-[12.5px] leading-relaxed" style={{ color: "var(--ink-primary)" }}>
            {snap.mic_guard_notice}
          </div>
        </div>
      )}

      <SectionCard
        title="实时麦克风拾音自检（Windows WinMM 16kHz PCM）"
        subtitle="测试系统当前默认录音通道是否有有效信号输入"
        right={
          <ActionButton
            size="sm"
            variant="primary"
            disabled={snap.mic_test_active}
            onClick={() => api.startMicTest()}
          >
            <Mic className="w-3.5 h-3.5" />
            {snap.mic_test_active ? "采集中 (3s)…" : "开始 3 秒拾音测试"}
          </ActionButton>
        }
      >
        <div className="space-y-3">
          <MicRmsMeter
            liveRms={snap.mic_live_rms}
            peakRms={snap.mic_peak_rms}
            active={snap.mic_test_active}
          />
          <div className="flex items-center justify-between text-[12px]">
            <span style={{ color: snap.mic_test_error ? "var(--danger)" : "var(--ink-muted)" }}>
              {snap.mic_test_error
                ? snap.mic_test_error
                : snap.mic_test_active
                  ? "请对着遥控器或默认麦克风自然说话…"
                  : "点击右侧按钮即可进行 3 秒本地实时电平检测（不落盘、不上传）"}
            </span>
            <span className="font-mono tabular-nums" style={{ color: "var(--ink-secondary)" }}>
              峰值：{snap.mic_peak_rms !== null ? `${Math.round(snap.mic_peak_rms * 100)}%` : "—"}
            </span>
          </div>
        </div>
      </SectionCard>

      <SectionCard title="防抢麦守护策略与会议模式" padded={false}>
        <SettingRow
          title="保护系统默认麦克风不被 Vibe Remote 抢占"
          description="插上接收器时自动监测默认录音设备变更，避免飞书 / 腾讯会议 / Zoom 突然静音"
          badge={
            <StatusPill tone={snap.settings.protect_default_mic ? "accent" : "neutral"}>
              {snap.settings.protect_default_mic ? "守护中" : "已关闭"}
            </StatusPill>
          }
          right={
            <Switch
              checked={snap.settings.protect_default_mic}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ protect_default_mic: v }))
              }
            />
          }
        />
        <SettingRow
          title="临时开启「手持会议常开麦」模式（仅本次会话）"
          description="当你想把遥控器当无线手持麦开会时开启；拔掉或重启后自动还原为 PTT 防误开"
          badge={
            snap.settings.meeting_mic_mode ? (
              <StatusPill tone="amber" pulse>
                常开麦激活
              </StatusPill>
            ) : undefined
          }
          right={
            <Switch
              checked={Boolean(snap.settings.meeting_mic_mode)}
              onChange={async (v) => onSnapshot(await api.setMeetingMicMode(v))}
            />
          }
        />
      </SectionCard>

      <SectionCard
        title={`系统已识别录音设备 (${snap.available_mics.length})`}
        subtitle={
          vibeDetected
            ? "已检测到 Vibe Remote 原生免驱麦克风"
            : "当前未检测到 Vibe Remote Mic（插入接收器或 USB-C 后自动出现）"
        }
        padded={false}
      >
        {snap.available_mics.length === 0 ? (
          <div className="p-6 text-center text-[12.5px]" style={{ color: "var(--ink-muted)" }}>
            未枚举到可用录音设备
          </div>
        ) : (
          snap.available_mics.map((mic) => {
            const isDef = mic.id === snap.default_mic_id;
            const isVibe = mic.name.toLowerCase().includes("vibe remote");
            return (
              <div
                key={mic.id}
                className="flex items-center justify-between px-4 py-3 border-b last:border-b-0"
                style={{ borderColor: "var(--border-subtle)" }}
              >
                <div className="flex items-center gap-3 min-w-0">
                  <Volume2
                    className="w-4 h-4 shrink-0"
                    style={{ color: isVibe ? "var(--accent-bright)" : "var(--ink-muted)" }}
                  />
                  <div className="min-w-0">
                    <div className="text-[13px] font-medium truncate" style={{ color: "var(--ink-primary)" }}>
                      {mic.name}
                    </div>
                    <div className="text-[11px] font-mono" style={{ color: "var(--ink-muted)" }}>
                      {mic.id}
                    </div>
                  </div>
                </div>
                <div className="flex items-center gap-1.5 shrink-0">
                  {isVibe && <StatusPill tone="accent">Vibe 硬件麦</StatusPill>}
                  {isDef && <StatusPill tone="sky">系统默认</StatusPill>}
                </div>
              </div>
            );
          })
        )}
      </SectionCard>
    </div>
  );
}
