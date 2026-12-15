import { Cpu, ShieldAlert, Terminal, Trash2 } from "lucide-react";
import {
  ActionButton,
  PageHeader,
  SectionCard,
  StatusPill,
} from "@/components/Primitives";
import { api } from "@/lib/tauri";
import type { AppSnapshot } from "@/lib/types";

export function AboutPage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  return (
    <div className="space-y-5">
      <PageHeader
        title="关于、固件维护与诊断"
        subtitle="Vibe Remote Companion v2.0.0 · Tauri 2 + Rust 原生核心 · 开源硬件 MIT License"
      />

      <div className="grid grid-cols-3 gap-3">
        <div className="surface-card rounded-2xl p-4">
          <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
            伴侣客户端版本
          </div>
          <div className="mt-1 text-[18px] font-mono font-semibold" style={{ color: "var(--ink-primary)" }}>
            v2.0.0
          </div>
          <div className="mt-1 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
            Tauri 2 + Rust 64B HID Engine
          </div>
        </div>
        <div className="surface-card rounded-2xl p-4">
          <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
            手持主机固件 (ESP32-S3)
          </div>
          <div className="mt-1 text-[18px] font-mono font-semibold" style={{ color: "var(--ink-primary)" }}>
            v{snap.status.remote_fw.join(".")}
          </div>
          <div className="mt-1 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
            PCB v5.3 · CAD v6.9
          </div>
        </div>
        <div className="surface-card rounded-2xl p-4">
          <div className="text-[11.5px]" style={{ color: "var(--ink-muted)" }}>
            2.4G 桌面接收器固件
          </div>
          <div className="mt-1 text-[18px] font-mono font-semibold" style={{ color: "var(--ink-primary)" }}>
            v{snap.status.dongle_fw.join(".")}
          </div>
          <div className="mt-1 text-[11.5px]" style={{ color: "var(--ink-secondary)" }}>
            VID 0x303A · PID 0x8201 / 0x8202
          </div>
        </div>
      </div>

      <div className="grid grid-cols-2 gap-4">
        <SectionCard
          title="免撬壳 ROM 救砖指南"
          subtitle="无需拆背壳，纯物理组合键软跳 ESP32-S3 下载口"
          right={<ShieldAlert className="w-4 h-4" style={{ color: "var(--amber)" }} />}
        >
          <ol className="space-y-2.5 text-[12.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
            <li>
              1. 将右上三档模式开关先拨至 <span className="kbd-cap">OFF</span>，再插上 Type-C 数据线。
            </li>
            <li>
              2. 同时按住正面 <span className="kbd-cap">OK</span> + <span className="kbd-cap">K2 (ESC)</span>，保持 1 秒并将开关拨至 <span className="kbd-cap">2.4G</span>。
            </li>
            <li>
              3. 顶部乳白导光柱白闪 3 次并伴随双短震，即自动进入原生 USB-JTAG/ROM 刷机口，可用 ESP Web Tools 刷写最新固件。
            </li>
          </ol>
        </SectionCard>

        <SectionCard
          title="2.4G 一机一密重配对"
          subtitle="更换接收器或无线失联时使用"
          right={<Cpu className="w-4 h-4" style={{ color: "var(--accent-bright)" }} />}
        >
          <ol className="space-y-2.5 text-[12.5px] leading-relaxed" style={{ color: "var(--ink-secondary)" }}>
            <li>
              1. 在「我的设备」页面点击「2.4G 重新配对」，接收器进入 15 秒配对窗口。
            </li>
            <li>
              2. 在遥控器上同时按住 <span className="kbd-cap">Fn</span> + <span className="kbd-cap">OK</span> + <span className="kbd-cap">K2</span> 约 2 秒靠近接收器。
            </li>
            <li>
              3. 听到微震确认且导光柱翠绿常亮 1 秒即完成加密绑定。
            </li>
          </ol>
        </SectionCard>
      </div>

      <SectionCard
        title="本地运行诊断日志"
        subtitle="100% 本地闭环，零遥测、零录音上传、不持久化剪贴板"
        right={
          <div className="flex items-center gap-2">
            <StatusPill tone={snap.connected ? "accent" : "neutral"}>
              {snap.event_log.length} 条记录
            </StatusPill>
            <ActionButton
              size="sm"
              variant="ghost"
              onClick={async () => onSnapshot(await api.clearLogs())}
            >
              <Trash2 className="w-3.5 h-3.5" />
              清空
            </ActionButton>
          </div>
        }
      >
        <div
          className="rounded-xl border p-3 h-[210px] overflow-y-auto font-mono text-[11.5px] space-y-1 select-text"
          style={{
            background: "var(--bg-canvas)",
            borderColor: "var(--border-subtle)",
            color: "var(--ink-secondary)",
          }}
        >
          {snap.event_log.length === 0 ? (
            <div className="flex items-center gap-2 py-8 justify-center" style={{ color: "var(--ink-muted)" }}>
              <Terminal className="w-4 h-4" />
              暂无日志记录
            </div>
          ) : (
            snap.event_log
              .slice()
              .reverse()
              .map((line, i) => (
                <div key={i} className="leading-relaxed">
                  {line}
                </div>
              ))
          )}
        </div>
      </SectionCard>
    </div>
  );
}
