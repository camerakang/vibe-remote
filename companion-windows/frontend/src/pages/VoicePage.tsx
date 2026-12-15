import { useEffect, useState } from "react";
import {
  AlertTriangle,
  Check,
  Clock,
  Cloud,
  Cpu,
  Download,
  Keyboard,
  Loader2,
  Mic,
  Play,
  PowerOff,
  Radio,
  ShieldCheck,
  Sparkles,
  Square,
  Trash2,
  X,
  Zap,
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
import {
  analyzeVoiceHotkeyConflict,
  browserKeyToVk,
  formatVoiceHotkey,
} from "@/lib/hardwareMeta";
import { api } from "@/lib/tauri";
import type {
  AppSnapshot,
  BuiltInAsrSettings,
  LocalAsrSettings,
  VoiceDeliveryMode,
  VoiceHotkeyWin,
} from "@/lib/types";

interface AsrProviderPreset {
  id: string;
  name: string;
  badge: string;
  endpoint: string;
  model: string;
  hint: string;
}

const ASR_PROVIDERS: AsrProviderPreset[] = [
  {
    id: "siliconflow",
    name: "硅基流动 · SenseVoiceSmall",
    badge: "中文极速 / 免费额度",
    endpoint: "https://api.siliconflow.cn/v1/audio/transcriptions",
    model: "FunAudioLLM/SenseVoiceSmall",
    hint: "国内直连毫秒级中英混排，几乎零延迟",
  },
  {
    id: "groq",
    name: "Groq · Whisper Large v3 Turbo",
    badge: "超低延迟",
    endpoint: "https://api.groq.com/openai/v1/audio/transcriptions",
    model: "whisper-large-v3-turbo",
    hint: "海外极速推理，英文/代码术语准确率极高",
  },
  {
    id: "openai",
    name: "OpenAI · Whisper / GPT-4o Transcribe",
    badge: "官方兼容",
    endpoint: "https://api.openai.com/v1/audio/transcriptions",
    model: "gpt-4o-mini-transcribe",
    hint: "支持所有 OpenAI 协议中转站",
  },
  {
    id: "local",
    name: "外部本地 HTTP 服务 (whisper-server)",
    badge: "自建服务免 Key",
    endpoint: "http://127.0.0.1:8080/v1/audio/transcriptions",
    model: "whisper-1",
    hint: "连接本机独立运行的 OpenAI 兼容语音服务",
  },
];

const VIRTUAL_F_KEYS: Array<{ label: string; vk: number }> = [
  { label: "F19（推荐）", vk: 0x82 },
  { label: "F20", vk: 0x83 },
  { label: "F21", vk: 0x84 },
  { label: "F22", vk: 0x85 },
  { label: "F23", vk: 0x86 },
  { label: "F24", vk: 0x87 },
];

function formatMb(bytes: number): string {
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export function VoicePage({
  snap,
  presets,
  onSnapshot,
}: {
  snap: AppSnapshot;
  presets: VoiceHotkeyWin[];
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const [recording, setRecording] = useState(false);
  const [countdown, setCountdown] = useState<number | null>(null);
  const [asrDraft, setAsrDraft] = useState<BuiltInAsrSettings>(snap.settings.built_in_asr);
  const [asrDirty, setAsrDirty] = useState(false);

  const mode = snap.settings.voice_delivery_mode;
  const localCfg = snap.settings.local_asr;
  const hk = snap.settings.voice_hotkey;
  const conflict = analyzeVoiceHotkeyConflict(hk);

  useEffect(() => {
    if (!asrDirty) {
      setAsrDraft(snap.settings.built_in_asr);
    }
  }, [snap.settings.built_in_asr, asrDirty]);

  useEffect(() => {
    if (!recording) return;
    const onKey = async (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      const vk = browserKeyToVk(e);
      if (vk === null) return;
      setRecording(false);
      const next: VoiceHotkeyWin = {
        display: "自定义语音快捷键",
        vk_code: vk,
        ctrl: e.ctrlKey,
        shift: e.shiftKey,
        alt: e.altKey || vk === 0xa5,
        win: e.metaKey,
        tap_to_toggle: hk.tap_to_toggle,
      };
      onSnapshot(await api.updateVoiceHotkey(next));
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [recording, hk.tap_to_toggle, onSnapshot]);

  const switchMode = async (nextMode: VoiceDeliveryMode) => {
    onSnapshot(await api.updateVoiceDelivery(nextMode, asrDraft, localCfg));
    setAsrDirty(false);
  };

  const patchLocalCfg = async (patch: Partial<LocalAsrSettings>) => {
    const next = { ...localCfg, ...patch };
    onSnapshot(await api.updateVoiceDelivery(mode, asrDraft, next));
  };

  const saveAsr = async () => {
    onSnapshot(await api.updateVoiceDelivery(mode, asrDraft, localCfg));
    setAsrDirty(false);
  };

  const triggerDelayedBindHelper = () => {
    if (countdown !== null) return;
    api.emitVirtualHotkeyDelayed(hk, 3000);
    setCountdown(3);
    const id = window.setInterval(() => {
      setCountdown((prev) => {
        if (prev === null || prev <= 1) {
          window.clearInterval(id);
          return null;
        }
        return prev - 1;
      });
    }, 1000);
  };

  const activeLocalModel = snap.local_models.find((m) => m.id === localCfg.active_model_id);

  return (
    <div className="space-y-5">
      <PageHeader
        title="语音识别引擎与防串台配置"
        subtitle="原生内嵌 transcribe.cpp (ggml) 本地极速推理，也支持云端 API 或零冲突 F19 热键桥接"
        actions={
          <ActionButton variant="primary" onClick={() => api.previewVoiceHud(false)}>
            <Sparkles className="w-3.5 h-3.5" />
            预览透明胶囊 HUD
          </ActionButton>
        }
      />

      <div className="grid grid-cols-3 gap-3">
        <button
          type="button"
          onClick={() => switchMode("LocalOffline")}
          className="tactile surface-card rounded-2xl p-3.5 text-left border cursor-pointer"
          style={{
            background: mode === "LocalOffline" ? "var(--accent-soft)" : "var(--bg-surface)",
            borderColor: mode === "LocalOffline" ? "var(--accent)" : "var(--border-subtle)",
          }}
        >
          <div className="flex items-center justify-between gap-2">
            <span
              className="w-7 h-7 rounded-xl flex items-center justify-center shrink-0"
              style={{ background: "var(--accent)", color: "#fff" }}
            >
              <Cpu className="w-3.5 h-3.5" />
            </span>
            {mode === "LocalOffline" ? (
              <StatusPill tone="accent">主力推荐</StatusPill>
            ) : (
              <span className="text-[10.5px] font-medium" style={{ color: "var(--accent-bright)" }}>
                100% 离线
              </span>
            )}
          </div>
          <div className="mt-2.5 text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
            本地离线极速 (GGUF)
          </div>
          <p className="mt-1 text-[11.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
            内嵌 transcribe.cpp 引擎直跑 SenseVoice / Qwen3-ASR，零弹窗、零联网、零费用。
          </p>
        </button>

        <button
          type="button"
          onClick={() => switchMode("BuiltInDirect")}
          className="tactile surface-card rounded-2xl p-3.5 text-left border cursor-pointer"
          style={{
            background: mode === "BuiltInDirect" ? "var(--sky-soft)" : "var(--bg-surface)",
            borderColor: mode === "BuiltInDirect" ? "var(--sky)" : "var(--border-subtle)",
          }}
        >
          <div className="flex items-center justify-between gap-2">
            <span
              className="w-7 h-7 rounded-xl flex items-center justify-center shrink-0"
              style={{ background: "var(--sky)", color: "#fff" }}
            >
              <Cloud className="w-3.5 h-3.5" />
            </span>
            {mode === "BuiltInDirect" && <StatusPill tone="sky">已启用</StatusPill>}
          </div>
          <div className="mt-2.5 text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
            云端 API 静默直出
          </div>
          <p className="mt-1 text-[11.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
            直连硅基流动 / Groq / OpenAI 接口，同样零弹窗，回执式剪贴板静默落字。
          </p>
        </button>

        <button
          type="button"
          onClick={() => switchMode("ExternalHotkey")}
          className="tactile surface-card rounded-2xl p-3.5 text-left border cursor-pointer"
          style={{
            background: mode === "ExternalHotkey" ? "var(--amber-soft)" : "var(--bg-surface)",
            borderColor: mode === "ExternalHotkey" ? "var(--amber)" : "var(--border-subtle)",
          }}
        >
          <div className="flex items-center justify-between gap-2">
            <span
              className="w-7 h-7 rounded-xl flex items-center justify-center shrink-0"
              style={{ background: "var(--amber)", color: "#fff" }}
            >
              <Keyboard className="w-3.5 h-3.5" />
            </span>
            {mode === "ExternalHotkey" && <StatusPill tone="amber">已启用</StatusPill>}
          </div>
          <div className="mt-2.5 text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
            零冲突热键桥接
          </div>
          <p className="mt-1 text-[11.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
            驱动微信输入法 / 豆包等第三方工具，支持 F19–F24 虚拟键与防弹菜单掩码。
          </p>
        </button>
      </div>

      {mode === "LocalOffline" ? (
        <>
          <SectionCard
            title="本地 GGUF 模型管理（进程内 transcribe.cpp · 零 Python 依赖）"
            subtitle={`计算后端：${snap.local_engine_backend} · 模型目录：%APPDATA%\\VibeRemote\\models`}
            right={
              <div className="flex items-center gap-2">
                <SegmentedControl
                  layoutId="mirror-source-seg"
                  value={localCfg.use_china_mirror ? "cn" : "hf"}
                  onChange={(v) => patchLocalCfg({ use_china_mirror: v === "cn" })}
                  options={[
                    { value: "cn", label: "国内镜像 hf-mirror" },
                    { value: "hf", label: "HuggingFace 官方" },
                  ]}
                />
                {snap.local_loaded_model_id && (
                  <ActionButton
                    size="sm"
                    variant="ghost"
                    onClick={async () => onSnapshot(await api.unloadLocalModel())}
                  >
                    <PowerOff className="w-3.5 h-3.5" />
                    释放内存
                  </ActionButton>
                )}
                <ActionButton
                  size="sm"
                  variant={snap.voice_active ? "danger" : "primary"}
                  disabled={snap.voice_transcribing || snap.local_loading || !activeLocalModel?.downloaded}
                  onClick={() => api.toggleDirectVoiceTest(false)}
                >
                  {snap.local_loading ? (
                    <>
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      加载模型中…
                    </>
                  ) : snap.voice_transcribing ? (
                    <>
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      本地推理中…
                    </>
                  ) : snap.voice_active ? (
                    <>
                      <Square className="w-3.5 h-3.5" />
                      停止并离线转写
                    </>
                  ) : (
                    <>
                      <Mic className="w-3.5 h-3.5" />
                      离线试录一句
                    </>
                  )}
                </ActionButton>
              </div>
            }
          >
            <div className="space-y-3">
              {snap.local_download_error && (
                <div
                  className="rounded-xl p-3 border text-[12px] flex items-center gap-2"
                  style={{
                    background: "var(--danger-soft)",
                    borderColor: "var(--danger)",
                    color: "var(--ink-primary)",
                  }}
                >
                  <AlertTriangle className="w-4 h-4 shrink-0" style={{ color: "var(--danger)" }} />
                  <span>{snap.local_download_error}</span>
                </div>
              )}

              <div className="grid grid-cols-2 gap-3">
                {snap.local_models.map((m) => {
                  const isSelected = m.id === localCfg.active_model_id;
                  const pct = Math.round(m.download_progress * 100);
                  return (
                    <div
                      key={m.id}
                      className="rounded-2xl p-4 border flex flex-col justify-between gap-3"
                      style={{
                        background: m.loaded
                          ? "var(--accent-soft)"
                          : isSelected
                            ? "var(--bg-surface-hover)"
                            : "var(--bg-surface-2)",
                        borderColor: m.loaded
                          ? "var(--accent)"
                          : isSelected
                            ? "var(--border-strong)"
                            : "var(--border-subtle)",
                      }}
                    >
                      <div>
                        <div className="flex items-start justify-between gap-2">
                          <div className="min-w-0">
                            <div className="flex items-center gap-1.5 flex-wrap">
                              <span className="text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                                {m.name}
                              </span>
                              {m.recommended && !m.loaded && (
                                <span
                                  className="text-[10px] font-semibold px-1.5 py-0.5 rounded-md"
                                  style={{ background: "var(--accent)", color: "#fff" }}
                                >
                                  极速首选
                                </span>
                              )}
                            </div>
                            <div className="mt-1 flex items-center gap-2 text-[11px]" style={{ color: "var(--ink-muted)" }}>
                              <span className="font-mono">{m.size_mb} MB</span>
                              <span>·</span>
                              <span>{m.speed_hint}</span>
                            </div>
                          </div>

                          {m.loaded ? (
                            <StatusPill tone="accent" pulse>
                              热加载就绪
                            </StatusPill>
                          ) : m.downloaded ? (
                            <StatusPill tone="sky">已下载</StatusPill>
                          ) : m.downloading ? (
                            <StatusPill tone="amber">下载中 {pct}%</StatusPill>
                          ) : (
                            <StatusPill tone="neutral">未下载</StatusPill>
                          )}
                        </div>

                        <p className="mt-2 text-[12px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
                          {m.description}
                        </p>
                        <div className="mt-1.5 text-[11px]" style={{ color: "var(--ink-muted)" }}>
                          语种：{m.languages}
                        </div>
                      </div>

                      {m.downloading ? (
                        <div className="space-y-2 pt-1">
                          <div
                            className="h-2 w-full rounded-full overflow-hidden"
                            style={{ background: "var(--bg-canvas)" }}
                          >
                            <div
                              className="h-full rounded-full transition-all duration-150"
                              style={{
                                width: `${Math.max(3, pct)}%`,
                                background: "var(--accent-bright)",
                              }}
                            />
                          </div>
                          <div className="flex items-center justify-between text-[11px]">
                            <span className="font-mono tabular-nums" style={{ color: "var(--ink-secondary)" }}>
                              {formatMb(m.downloaded_bytes)} / {formatMb(m.total_bytes)}
                            </span>
                            <ActionButton
                              size="sm"
                              variant="ghost"
                              onClick={async () => onSnapshot(await api.cancelLocalModelDownload(m.id))}
                            >
                              <X className="w-3 h-3" />
                              取消下载
                            </ActionButton>
                          </div>
                        </div>
                      ) : m.downloaded ? (
                        <div className="flex items-center justify-between gap-2 pt-1">
                          <span className="text-[11px] font-mono" style={{ color: "var(--ink-muted)" }}>
                            磁盘：{formatMb(m.file_size_bytes)}
                          </span>
                          <div className="flex items-center gap-1.5">
                            <ActionButton
                              size="sm"
                              variant={m.loaded ? "secondary" : "primary"}
                              disabled={snap.local_loading}
                              onClick={async () => onSnapshot(await api.loadLocalModel(m.id))}
                            >
                              <Zap className="w-3.5 h-3.5" />
                              {m.loaded ? "重新加载" : "启用并热加载"}
                            </ActionButton>
                            <ActionButton
                              size="sm"
                              variant="danger"
                              onClick={async () => onSnapshot(await api.deleteLocalModel(m.id))}
                            >
                              <Trash2 className="w-3.5 h-3.5" />
                            </ActionButton>
                          </div>
                        </div>
                      ) : (
                        <div className="flex items-center justify-between pt-1">
                          <span className="text-[11px] font-mono truncate max-w-[160px]" style={{ color: "var(--ink-muted)" }}>
                            {m.filename}
                          </span>
                          <ActionButton
                            size="sm"
                            variant="primary"
                            onClick={async () =>
                              onSnapshot(
                                await api.downloadLocalModel(m.id, localCfg.use_china_mirror),
                              )
                            }
                          >
                            <Download className="w-3.5 h-3.5" />
                            一键下载 ({m.size_mb} MB)
                          </ActionButton>
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>

              {(snap.last_transcript || snap.last_asr_error) && (
                <div
                  className="rounded-xl p-3.5 border text-[12.5px]"
                  style={{
                    background: snap.last_asr_error ? "var(--danger-soft)" : "var(--bg-canvas)",
                    borderColor: snap.last_asr_error ? "var(--danger)" : "var(--border-subtle)",
                  }}
                >
                  <div className="flex items-center justify-between mb-1">
                    <span
                      className="text-[11px] font-semibold"
                      style={{ color: snap.last_asr_error ? "var(--danger)" : "var(--accent-bright)" }}
                    >
                      {snap.last_asr_error ? "最近一次本地推理异常" : "最近一次离线转写结果"}
                    </span>
                    {snap.last_asr_latency_ms !== null && !snap.last_asr_error && (
                      <span className="text-[11px] font-mono tabular-nums" style={{ color: "var(--accent-bright)" }}>
                        本地推理耗时 {snap.last_asr_latency_ms} ms
                      </span>
                    )}
                  </div>
                  <div style={{ color: "var(--ink-primary)" }}>
                    {snap.last_asr_error ?? snap.last_transcript}
                  </div>
                </div>
              )}
            </div>
          </SectionCard>

          <SectionCard title="本地推理与静默上屏选项" padded={false}>
            <SettingRow
              title="硬件计算加速后端（GPU Vulkan / 多核 CPU）"
              description={
                snap.local_gpu_available
                  ? `已自动识别 GPU：${snap.local_devices
                      .filter((d) => d.is_gpu)
                      .map((d) =>
                        d.vram_mb > 0
                          ? `${d.description} (${(d.vram_mb / 1024).toFixed(0)}GB)`
                          : d.description,
                      )
                      .join(" / ")} · 切换后即时重新热加载模型`
                  : "未检测到兼容 Vulkan GPU，自动使用 AVX2 多核 CPU 推理"
              }
              badge={
                <StatusPill tone={snap.local_gpu_available ? "accent" : "neutral"} pulse={snap.local_gpu_available}>
                  {snap.local_gpu_available ? "GPU 就绪" : "CPU 模式"}
                </StatusPill>
              }
              right={
                <SegmentedControl
                  layoutId="local-accel-seg"
                  value={localCfg.accelerator ?? "auto"}
                  onChange={(v) => patchLocalCfg({ accelerator: v as "auto" | "gpu" | "cpu" })}
                  options={[
                    { value: "auto", label: "自动优先 GPU" },
                    { value: "gpu", label: "强制 Vulkan GPU" },
                    { value: "cpu", label: "仅 CPU" },
                  ]}
                />
              }
            />
            <SettingRow
              title="默认识别语言"
              description="SenseVoice / Qwen3-ASR 指定中文时同样原生支持中英代码术语混说"
              right={
                <select
                  value={localCfg.language}
                  onChange={(e) => patchLocalCfg({ language: e.target.value })}
                  className="h-9 px-3 rounded-xl border text-[12.5px] outline-none"
                  style={{
                    background: "var(--bg-surface-2)",
                    borderColor: "var(--border-strong)",
                    color: "var(--ink-primary)",
                  }}
                >
                  <option value="zh">中文（含中英代码混说）</option>
                  <option value="">自动识别 (Auto)</option>
                  <option value="en">English</option>
                  <option value="yue">粤语</option>
                  <option value="ja">日本語</option>
                </select>
              }
            />
            <SettingRow
              title="自动输出标点、大小写与数字规范化 (ITN)"
              description="开启后“二零二六年”自动转为“2026年”并补全自然逗号句号"
              right={
                <Switch
                  checked={localCfg.enable_itn}
                  onChange={(v) => patchLocalCfg({ enable_itn: v })}
                />
              }
            />
            <SettingRow
              title="软件启动后后台自动热加载模型"
              description="提前 mmap 进内存，第一次按下遥控器即可毫秒级响应无冷启动等待"
              right={
                <Switch
                  checked={localCfg.preload_on_start}
                  onChange={(v) => patchLocalCfg({ preload_on_start: v })}
                />
              }
            />
            <SettingRow
              title="优先直采 Vibe Remote 硬件麦克风"
              description="自动定位硬件 UAC 1.0 麦克风，不改动系统默认会议麦；拔出硬件自动回退默认麦"
              right={
                <Switch
                  checked={localCfg.prefer_vibe_mic}
                  onChange={(v) => patchLocalCfg({ prefer_vibe_mic: v })}
                />
              }
            />
            <SettingRow
              title="静默粘贴完成后自动按回车发送"
              description="通过 Windows WM_RENDERFORMAT 确认目标输入框已读走文字后，再按 Enter 提交"
              right={
                <Switch
                  checked={localCfg.auto_send_enter}
                  onChange={(v) => patchLocalCfg({ auto_send_enter: v })}
                />
              }
            />
          </SectionCard>
        </>
      ) : mode === "BuiltInDirect" ? (
        <>
          <SectionCard
            title="云端 OpenAI 兼容语音识别接口"
            subtitle="支持硅基流动 SenseVoice、Groq Whisper、OpenAI 或自建兼容服务"
            right={
              <div className="flex items-center gap-2">
                <ActionButton
                  size="sm"
                  variant={snap.voice_active ? "danger" : "secondary"}
                  disabled={snap.voice_transcribing}
                  onClick={() => api.toggleDirectVoiceTest(false)}
                >
                  {snap.voice_transcribing ? (
                    <>
                      <Loader2 className="w-3.5 h-3.5 animate-spin" />
                      转写中…
                    </>
                  ) : snap.voice_active ? (
                    <>
                      <Square className="w-3.5 h-3.5" />
                      停止并转写
                    </>
                  ) : (
                    <>
                      <Mic className="w-3.5 h-3.5" />
                      试录一句
                    </>
                  )}
                </ActionButton>
                <ActionButton size="sm" variant="primary" disabled={!asrDirty} onClick={saveAsr}>
                  <Check className="w-3.5 h-3.5" />
                  保存配置
                </ActionButton>
              </div>
            }
          >
            <div className="space-y-4">
              <div className="grid grid-cols-2 gap-2.5">
                {ASR_PROVIDERS.map((prov) => {
                  const active = asrDraft.provider === prov.id;
                  return (
                    <button
                      key={prov.id}
                      type="button"
                      onClick={() => {
                        setAsrDirty(true);
                        setAsrDraft((prev) => ({
                          ...prev,
                          provider: prov.id,
                          endpoint: prov.endpoint,
                          model: prov.model,
                        }));
                      }}
                      className="tactile rounded-xl p-3 border text-left cursor-pointer"
                      style={{
                        background: active ? "var(--sky-soft)" : "var(--bg-surface-2)",
                        borderColor: active ? "var(--sky)" : "var(--border-subtle)",
                      }}
                    >
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[12.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                          {prov.name}
                        </span>
                        <span
                          className="text-[10.5px] px-2 py-0.5 rounded-full"
                          style={{
                            background: active ? "var(--sky)" : "var(--bg-surface)",
                            color: active ? "#fff" : "var(--ink-muted)",
                          }}
                        >
                          {prov.badge}
                        </span>
                      </div>
                      <div className="mt-1 text-[11px]" style={{ color: "var(--ink-muted)" }}>
                        {prov.hint}
                      </div>
                    </button>
                  );
                })}
              </div>

              <div className="grid grid-cols-2 gap-3">
                <div>
                  <label className="block text-[12px] font-medium mb-1" style={{ color: "var(--ink-secondary)" }}>
                    API Endpoint URL
                  </label>
                  <input
                    value={asrDraft.endpoint}
                    onChange={(e) => {
                      setAsrDirty(true);
                      setAsrDraft({ ...asrDraft, endpoint: e.target.value });
                    }}
                    className="w-full h-9 px-3 rounded-xl border font-mono text-[12px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  />
                </div>
                <div>
                  <label className="block text-[12px] font-medium mb-1" style={{ color: "var(--ink-secondary)" }}>
                    API Key {asrDraft.provider === "local" ? "（可留空）" : "（仅存本机）"}
                  </label>
                  <input
                    type="password"
                    value={asrDraft.api_key}
                    onChange={(e) => {
                      setAsrDirty(true);
                      setAsrDraft({ ...asrDraft, api_key: e.target.value });
                    }}
                    placeholder={asrDraft.provider === "local" ? "无需填写" : "sk-..."}
                    className="w-full h-9 px-3 rounded-xl border font-mono text-[12px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  />
                </div>
              </div>

              <div className="grid grid-cols-3 gap-3">
                <div>
                  <label className="block text-[12px] font-medium mb-1" style={{ color: "var(--ink-secondary)" }}>
                    模型名称 (model)
                  </label>
                  <input
                    value={asrDraft.model}
                    onChange={(e) => {
                      setAsrDirty(true);
                      setAsrDraft({ ...asrDraft, model: e.target.value });
                    }}
                    className="w-full h-9 px-3 rounded-xl border font-mono text-[12px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  />
                </div>
                <div>
                  <label className="block text-[12px] font-medium mb-1" style={{ color: "var(--ink-secondary)" }}>
                    主要语种
                  </label>
                  <select
                    value={asrDraft.language}
                    onChange={(e) => {
                      setAsrDirty(true);
                      setAsrDraft({ ...asrDraft, language: e.target.value });
                    }}
                    className="w-full h-9 px-3 rounded-xl border text-[12.5px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  >
                    <option value="zh">中文（含中英混说）</option>
                    <option value="en">English</option>
                    <option value="">自动识别</option>
                  </select>
                </div>
                <div>
                  <label className="block text-[12px] font-medium mb-1" style={{ color: "var(--ink-secondary)" }}>
                    术语词库提示 (prompt)
                  </label>
                  <input
                    value={asrDraft.prompt}
                    onChange={(e) => {
                      setAsrDirty(true);
                      setAsrDraft({ ...asrDraft, prompt: e.target.value });
                    }}
                    placeholder="如 T3 Code, Rust, Vite"
                    className="w-full h-9 px-3 rounded-xl border text-[12px] outline-none"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-strong)",
                      color: "var(--ink-primary)",
                    }}
                  />
                </div>
              </div>
            </div>
          </SectionCard>
        </>
      ) : (
        <>
          <div
            className="rounded-2xl p-4 border flex items-start gap-3"
            style={{
              background:
                conflict.level === "danger"
                  ? "var(--danger-soft)"
                  : conflict.level === "warn"
                    ? "var(--amber-soft)"
                    : "var(--accent-soft)",
              borderColor:
                conflict.level === "danger"
                  ? "rgba(248, 113, 113, 0.45)"
                  : conflict.level === "warn"
                    ? "rgba(245, 158, 11, 0.4)"
                    : "rgba(16, 185, 129, 0.35)",
            }}
          >
            {conflict.level === "safe" ? (
              <ShieldCheck className="w-5 h-5 shrink-0 mt-0.5" style={{ color: "var(--accent-bright)" }} />
            ) : (
              <AlertTriangle
                className="w-5 h-5 shrink-0 mt-0.5"
                style={{ color: conflict.level === "danger" ? "var(--danger)" : "var(--amber)" }}
              />
            )}
            <div className="flex-1 text-[12.5px] leading-relaxed" style={{ color: "var(--ink-primary)" }}>
              <div className="font-semibold">
                当前热键 {formatVoiceHotkey(hk)} ·{" "}
                {conflict.level === "danger"
                  ? "存在高冲突风险（极易弹出其他界面）"
                  : conflict.level === "warn"
                    ? "可能与部分软件冲突"
                    : "低冲突安全配置"}
              </div>
              <p className="mt-0.5 opacity-90">{conflict.reason}</p>
            </div>
          </div>

          <div className="grid grid-cols-2 gap-4">
            <SectionCard title="当前触发快捷键" subtitle="已启用 amical/PowerToys 扩展键与防弹菜单掩码">
              <div className="space-y-4">
                <div
                  className="rounded-xl p-4 border flex items-center justify-between"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: recording ? "var(--accent)" : "var(--border-subtle)",
                  }}
                >
                  <div>
                    <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                      已绑定组合键
                    </div>
                    <div className="mt-1 text-[18px] font-mono font-semibold" style={{ color: "var(--ink-primary)" }}>
                      {recording ? "请直接按下目标热键…" : formatVoiceHotkey(hk)}
                    </div>
                  </div>
                  <div className="flex items-center gap-1.5">
                    <ActionButton
                      size="sm"
                      variant={recording ? "primary" : "secondary"}
                      onClick={() => setRecording((v) => !v)}
                    >
                      <Keyboard className="w-3.5 h-3.5" />
                      {recording ? "取消" : "录制"}
                    </ActionButton>
                    <ActionButton size="sm" variant="ghost" onClick={() => api.testVoiceHotkey()}>
                      <Play className="w-3.5 h-3.5" />
                      测试
                    </ActionButton>
                  </div>
                </div>

                <div className="flex items-center justify-between">
                  <div>
                    <div className="text-[13px] font-medium" style={{ color: "var(--ink-primary)" }}>
                      热键驱动方式
                    </div>
                    <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                      {hk.tap_to_toggle
                        ? "开始与结束时各点按一次（切换式）"
                        : "说话期间持续按住（按住说话式）"}
                    </div>
                  </div>
                  <SegmentedControl
                    layoutId="voice-drive-mode"
                    value={hk.tap_to_toggle ? "tap" : "hold"}
                    onChange={async (m) =>
                      onSnapshot(await api.updateVoiceHotkey({ ...hk, tap_to_toggle: m === "tap" }))
                    }
                    options={[
                      { value: "hold", label: "按住驱动" },
                      { value: "tap", label: "点按切换" },
                    ]}
                  />
                </div>
              </div>
            </SectionCard>

            <SectionCard
              title="零冲突虚拟键 F19–F24 助手"
              subtitle="实体键盘上没有这些键，因此永远不会和任何软件或系统撞车"
            >
              <div className="space-y-3">
                <div className="flex flex-wrap gap-1.5">
                  {VIRTUAL_F_KEYS.map((fk) => {
                    const active = hk.vk_code === fk.vk && !hk.ctrl && !hk.alt && !hk.shift && !hk.win;
                    return (
                      <button
                        key={fk.vk}
                        type="button"
                        onClick={async () =>
                          onSnapshot(
                            await api.updateVoiceHotkey({
                              display: `零冲突虚拟键 ${fk.label}`,
                              vk_code: fk.vk,
                              ctrl: false,
                              shift: false,
                              alt: false,
                              win: false,
                              tap_to_toggle: hk.tap_to_toggle,
                            }),
                          )
                        }
                        className="tactile px-2.5 py-1.5 rounded-xl border font-mono text-[12px] font-medium cursor-pointer"
                        style={{
                          background: active ? "var(--accent-soft)" : "var(--bg-surface-2)",
                          borderColor: active ? "var(--accent)" : "var(--border-subtle)",
                          color: active ? "var(--accent-bright)" : "var(--ink-primary)",
                        }}
                      >
                        {fk.label}
                      </button>
                    );
                  })}
                </div>

                <div
                  className="rounded-xl p-3 border flex items-center justify-between gap-3"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: "var(--border-subtle)",
                  }}
                >
                  <div className="text-[11.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
                    点右侧按钮后，3 秒内切到微信输入法 / 豆包的“修改语音快捷键”输入框，伴侣会自动帮你把{" "}
                    <span className="kbd-cap">{formatVoiceHotkey(hk)}</span> 录进去。
                  </div>
                  <ActionButton
                    size="sm"
                    variant="primary"
                    disabled={countdown !== null}
                    onClick={triggerDelayedBindHelper}
                    className="shrink-0"
                  >
                    <Clock className="w-3.5 h-3.5" />
                    {countdown !== null ? `${countdown}s 后注入…` : "3 秒后帮我录入"}
                  </ActionButton>
                </div>
              </div>
            </SectionCard>
          </div>

          <SectionCard title="第三方语音工具预设">
            <div className="grid grid-cols-2 gap-2.5">
              {presets.map((preset) => {
                const active =
                  preset.vk_code === hk.vk_code &&
                  preset.ctrl === hk.ctrl &&
                  preset.shift === hk.shift &&
                  preset.alt === hk.alt &&
                  preset.win === hk.win;
                const info = analyzeVoiceHotkeyConflict(preset);
                return (
                  <button
                    key={preset.display}
                    type="button"
                    onClick={async () => onSnapshot(await api.updateVoiceHotkey(preset))}
                    className="tactile rounded-2xl p-3.5 border text-left flex items-center justify-between gap-3 cursor-pointer"
                    style={{
                      background: active ? "var(--accent-soft)" : "var(--bg-surface-2)",
                      borderColor: active ? "var(--accent)" : "var(--border-subtle)",
                    }}
                  >
                    <div className="min-w-0">
                      <div className="flex items-center gap-2">
                        <span className="text-[13px] font-semibold truncate" style={{ color: "var(--ink-primary)" }}>
                          {preset.display}
                        </span>
                        {active && (
                          <span
                            className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-[10px] font-semibold shrink-0"
                            style={{ background: "var(--accent)", color: "#fff" }}
                          >
                            <Check className="w-2.5 h-2.5" />
                            使用中
                          </span>
                        )}
                      </div>
                      <div className="mt-1.5 flex items-center gap-2 text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
                        <span className="kbd-cap">{formatVoiceHotkey(preset)}</span>
                        <span>{preset.tap_to_toggle ? "点按开关" : "按住说话"}</span>
                        {info.level === "danger" && (
                          <span className="text-[10.5px] font-medium" style={{ color: "var(--danger)" }}>
                            高冲突
                          </span>
                        )}
                        {info.level === "safe" && preset.vk_code >= 0x7c && (
                          <span className="text-[10.5px] font-medium" style={{ color: "var(--accent-bright)" }}>
                            零冲突推荐
                          </span>
                        )}
                      </div>
                    </div>
                  </button>
                );
              })}
            </div>
          </SectionCard>
        </>
      )}

      <SectionCard title="防误弹其他面板保护" padded={false}>
        <SettingRow
          title="实验性：开口前向 IDE 发送快捷键聚焦输入框（默认关闭）"
          description="关闭可彻底防止按下语音键时向 T3 Code / Cursor 盲发 Ctrl+K / Ctrl+L 导致误弹命令面板或侧栏"
          badge={
            <StatusPill tone={snap.settings.experimental_focus_chord ? "amber" : "accent"}>
              {snap.settings.experimental_focus_chord ? "可能弹面板" : "已安全关闭"}
            </StatusPill>
          }
          right={
            <Switch
              checked={snap.settings.experimental_focus_chord}
              onChange={async (v) =>
                onSnapshot(await api.updateGeneralSettings({ experimental_focus_chord: v }))
              }
            />
          }
        />
        <SettingRow
          title="前台 Profile 监听已自动过滤输入法与悬浮工具窗"
          description="已忽略 WeType / 豆包 / TextInputHost / WS_EX_TOOLWINDOW 等浮窗，避免听写小条闪现导致误切微信 Profile"
          right={
            <StatusPill tone="accent">
              <Radio className="w-3 h-3" />
              始终开启
            </StatusPill>
          }
        />
        <SettingRow
          title="板端语音兜底热键无感接管（每 10 秒自动续约）"
          description="伴侣运行时自动向遥控器续约伴侣租约，固件自动静默脱机 Ctrl+Win+Shift 热键；退出伴侣或换电脑裸跑时瞬间无感恢复，全程无需改刷固件"
          right={
            <StatusPill tone={snap.connected ? "accent" : "neutral"} pulse={snap.connected}>
              {snap.connected ? "已接管 · 固件静默" : "等待实机接入"}
            </StatusPill>
          }
        />
      </SectionCard>
    </div>
  );
}
