import {
  BatteryCharging,
  Download,
  FlipHorizontal2,
  Radio,
  Sliders,
  Vibrate,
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
import { api } from "@/lib/tauri";
import type { AppSnapshot, AudioDspSettings, FeedbackSettings, PttMode } from "@/lib/types";

export function DevicePage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const dsp = snap.settings.audio_dsp;
  const fb = snap.settings.feedback;
  const st = snap.status;

  const updateDsp = async (patch: Partial<AudioDspSettings>) => {
    onSnapshot(await api.updateAudioDsp({ ...dsp, ...patch }));
  };

  const updateFb = async (patch: Partial<FeedbackSettings>) => {
    onSnapshot(await api.updateFeedback({ ...fb, ...patch }));
  };

  const modeName =
    st.connection_mode === 0 ? "USB-C 有线" : st.connection_mode === 1 ? "2.4G ESP-NOW" : "BLE 备用";

  return (
    <div className="space-y-5">
      <PageHeader
        title="我的设备与板端 DSP"
        subtitle="参数经 64B Vendor HID 实时写入 ESP32-S3 硬件 NVS，换电脑不装软件依旧保持一致手感"
        actions={
          <>
            <ActionButton
              size="sm"
              variant="secondary"
              disabled={snap.sync_busy}
              onClick={async () => onSnapshot(await api.readHardwareAll())}
            >
              <Download className="w-3.5 h-3.5" />
              回读硬件参数
            </ActionButton>
            <ActionButton
              size="sm"
              variant="primary"
              disabled={snap.sync_busy}
              onClick={async () => onSnapshot(await api.startPairing())}
            >
              <Radio className="w-3.5 h-3.5" />
              2.4G 重新配对
            </ActionButton>
          </>
        }
      />

      <div className="grid grid-cols-[240px_1fr] gap-4 items-start">
        <div className="surface-card rounded-2xl p-4 space-y-4">
          <div className="flex items-center justify-between">
            <StatusPill tone={snap.connected ? "accent" : "amber"} pulse={snap.connected}>
              {snap.connected ? modeName : "离线调参模式"}
            </StatusPill>
            <span className="text-[12px] font-mono tabular-nums flex items-center gap-1">
              <BatteryCharging className="w-3.5 h-3.5" style={{ color: "var(--accent-bright)" }} />
              {st.battery_percent}%
            </span>
          </div>

          <div className="flex justify-center">
            <RemoteHardwareSvg
              selectedControl={null}
              hoveredControl={null}
              livePressedControl={snap.live_pressed_control}
              mirrorLeftHand={snap.settings.mirror_left_hand}
              ledActive={snap.connected || fb.led_brightness > 0}
              compact
            />
          </div>

          <div className="grid grid-cols-2 gap-2 text-[11.5px]">
            <div className="surface-card-2 rounded-xl p-2.5">
              <div style={{ color: "var(--ink-muted)" }}>无线信道</div>
              <div className="font-mono font-semibold mt-0.5">CH {st.wireless_channel}</div>
            </div>
            <div className="surface-card-2 rounded-xl p-2.5">
              <div style={{ color: "var(--ink-muted)" }}>链路信号</div>
              <div className="font-mono font-semibold mt-0.5">{st.rssi_dbm} dBm</div>
            </div>
            <div className="surface-card-2 rounded-xl p-2.5">
              <div style={{ color: "var(--ink-muted)" }}>主机固件</div>
              <div className="font-mono font-semibold mt-0.5">
                v{st.remote_fw.join(".")}
              </div>
            </div>
            <div className="surface-card-2 rounded-xl p-2.5">
              <div style={{ color: "var(--ink-muted)" }}>接收器固件</div>
              <div className="font-mono font-semibold mt-0.5">
                v{st.dongle_fw.join(".")}
              </div>
            </div>
          </div>
        </div>

        <div className="space-y-4">
          <SectionCard title="握持镜像与语音触发方式" padded={false}>
            <SettingRow
              title="左右手对称镜像握持"
              description="开启左手镜像后，左侧键自动接管语音 PTT，右侧键切 Fn 层，正面 8 键左右对调"
              right={
                <SegmentedControl
                  layoutId="mirror-hand-seg"
                  value={snap.settings.mirror_left_hand ? "left" : "right"}
                  onChange={async (v) =>
                    onSnapshot(await api.setMirrorLeftHand(v === "left"))
                  }
                  options={[
                    { value: "right", label: "右手标准", icon: <FlipHorizontal2 className="w-3.5 h-3.5" /> },
                    { value: "left", label: "左手镜像" },
                  ]}
                />
              }
            />
            <SettingRow
              title="语音侧键 PTT 触发逻辑"
              description="支持按住说话、智能双模（短按免提、长按松手停）或单击免提锁定"
              right={
                <SegmentedControl<PttMode>
                  layoutId="ptt-mode-seg"
                  value={dsp.ptt_mode}
                  onChange={(m) => updateDsp({ ptt_mode: m })}
                  options={[
                    { value: "PushToTalk", label: "按住说话" },
                    { value: "SmartToggle", label: "智能双模" },
                    { value: "HandsFreeTap", label: "单击免提" },
                  ]}
                />
              }
            />
          </SectionCard>

          <SectionCard
            title="板端防吞字音频 DSP 调优"
            subtitle="直写 0x05 AUDIO_DSP_CFG · 解决微动咔哒声与句尾切字问题"
            right={<Sliders className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />}
          >
            <div className="grid grid-cols-2 gap-x-6 gap-y-4">
              <SliderItem
                label="板端硅麦增益"
                valueText={`+${dsp.mic_gain_db} dB`}
                min={0}
                max={18}
                value={dsp.mic_gain_db}
                hint="配合板端 AGC，安静桌面建议 +6 ~ +10 dB"
                onChange={(v) => updateDsp({ mic_gain_db: v })}
              />
              <SliderItem
                label="按下软静音淡入 (softMute)"
                valueText={`${dsp.soft_mute_ms} ms`}
                min={0}
                max={60}
                value={dsp.soft_mute_ms}
                hint="吃掉 160gf 侧键微动按下的清脆咔哒声"
                onChange={(v) => updateDsp({ soft_mute_ms: v })}
              />
              <SliderItem
                label="松手消咔哒窗 (releaseDeclick)"
                valueText={`${dsp.release_declick_ms} ms`}
                min={0}
                max={40}
                value={dsp.release_declick_ms}
                hint="过滤手指松开微动瞬间的机械回弹杂音"
                onChange={(v) => updateDsp({ release_declick_ms: v })}
              />
              <SliderItem
                label="句尾保持缓冲 (tailHold)"
                valueText={`${dsp.tail_hold_ms} ms`}
                min={0}
                max={300}
                step={10}
                value={dsp.tail_hold_ms}
                hint="松手后多留 140~180ms 尾音，彻底防切尾字"
                onChange={(v) => updateDsp({ tail_hold_ms: v })}
              />
            </div>
          </SectionCard>

          <SectionCard
            title="0827 线性微震与隐形导光柱"
            subtitle="直写 0x06 FEEDBACK_CFG · 待机保持全熄灭隐形，录音随人声 RMS 呼吸"
            right={<Vibrate className="w-4 h-4" style={{ color: "var(--sky)" }} />}
            padded={false}
          >
            <SettingRow
              title="0827 线性微震强度"
              description="USB-C 供电自动限幅 ≤60%，避免桌面共振"
              right={
                <SegmentedControl
                  layoutId="haptic-lvl-seg"
                  value={String(fb.haptic_level)}
                  onChange={(v) => updateFb({ haptic_level: Number(v) })}
                  options={[
                    { value: "0", label: "关闭" },
                    { value: "1", label: "轻柔" },
                    { value: "2", label: "标准" },
                    { value: "3", label: "清晰" },
                  ]}
                />
              }
            />
            <div className="px-4 py-3.5 border-b" style={{ borderColor: "var(--border-subtle)" }}>
              <SliderItem
                label="顶部乳白导光柱亮度"
                valueText={`${fb.led_brightness}%`}
                min={0}
                max={100}
                value={fb.led_brightness}
                hint="夜间编程可调至 25%~40%，不刺眼"
                onChange={(v) => updateFb({ led_brightness: v })}
              />
            </div>
            <SettingRow
              title="录音时导光柱随人声 RMS 呼吸"
              description="开启后顶部乳白条实时映射麦克风声压，一眼确认收音中"
              right={
                <Switch
                  checked={fb.led_rms_breath}
                  onChange={(v) => updateFb({ led_rms_breath: v })}
                />
              }
            />
          </SectionCard>
        </div>
      </div>
    </div>
  );
}

function SliderItem({
  label,
  valueText,
  min,
  max,
  step = 1,
  value,
  hint,
  onChange,
}: {
  label: string;
  valueText: string;
  min: number;
  max: number;
  step?: number;
  value: number;
  hint: string;
  onChange: (v: number) => void;
}) {
  return (
    <div className="space-y-1.5">
      <div className="flex items-center justify-between">
        <span className="text-[12.5px] font-medium" style={{ color: "var(--ink-primary)" }}>
          {label}
        </span>
        <span className="text-[12px] font-mono font-semibold tabular-nums" style={{ color: "var(--accent-bright)" }}>
          {valueText}
        </span>
      </div>
      <input
        type="range"
        className="vibe-slider"
        min={min}
        max={max}
        step={step}
        value={value}
        onChange={(e) => onChange(Number(e.target.value))}
      />
      <p className="text-[11px]" style={{ color: "var(--ink-muted)" }}>
        {hint}
      </p>
    </div>
  );
}
