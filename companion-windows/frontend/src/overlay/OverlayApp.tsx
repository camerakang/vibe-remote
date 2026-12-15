import { useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import { Loader2, Lock, Mic, Sparkles } from "lucide-react";
import { RippleWaveform } from "@/components/RippleWaveform";
import { api, listenHud } from "@/lib/tauri";
import type { HudPayload } from "@/lib/types";

/**
 * Unified floating overlay stage (inspired by Handy RecordingOverlay + amical pass-through):
 * - Single reused transparent non-activating window
 * - Morphs smoothly between Arming -> Recording / Hands-Free Lock -> Micro-Toast
 * - Auto-hides native window when idle so zero GPU/desktop footprint remains
 */
export function OverlayApp() {
  const [hud, setHud] = useState<HudPayload | null>(null);
  const [toastVisible, setToastVisible] = useState(false);
  const [elapsedSec, setElapsedSec] = useState(0);
  const lastToastSeq = useRef(0);
  const toastTimer = useRef<number | null>(null);
  const hideTimer = useRef<number | null>(null);

  useEffect(() => {
    api.getHudState().then((initial) => {
      setHud(initial);
      lastToastSeq.current = initial.toast_seq;
    }).catch(() => {});

    let unlisten: (() => void) | null = null;
    listenHud((payload) => {
      setHud(payload);
      document.documentElement.classList.toggle("dark", payload.dark_mode);
      if (
        payload.show_toast &&
        payload.toast_seq !== lastToastSeq.current &&
        payload.toast_title
      ) {
        lastToastSeq.current = payload.toast_seq;
        setToastVisible(true);
        if (toastTimer.current) window.clearTimeout(toastTimer.current);
        toastTimer.current = window.setTimeout(() => {
          setToastVisible(false);
        }, 2400);
      }
    }).then((fn) => {
      unlisten = fn;
    });

    return () => {
      unlisten?.();
      if (toastTimer.current) window.clearTimeout(toastTimer.current);
      if (hideTimer.current) window.clearTimeout(hideTimer.current);
    };
  }, []);

  const voiceShown = Boolean(hud?.show_hud && hud.voice_active);
  const transcribingShown = Boolean(hud?.show_hud && !hud.voice_active && hud.voice_transcribing);
  const anyVisible = voiceShown || transcribingShown || toastVisible;

  // Recording elapsed timer
  useEffect(() => {
    if (!voiceShown) {
      setElapsedSec(0);
      return;
    }
    const started = Date.now();
    const id = window.setInterval(() => {
      setElapsedSec(Math.floor((Date.now() - started) / 1000));
    }, 250);
    return () => window.clearInterval(id);
  }, [voiceShown]);

  // Hide native transparent window after exit transition settles
  useEffect(() => {
    if (hideTimer.current) window.clearTimeout(hideTimer.current);
    if (!anyVisible) {
      hideTimer.current = window.setTimeout(() => {
        api.hideOverlayWindow().catch(() => {});
      }, 340);
    }
  }, [anyVisible]);

  const isTop = hud?.hud_position === "top";
  const fmtTime = `${Math.floor(elapsedSec / 60)}:${String(elapsedSec % 60).padStart(2, "0")}`;

  return (
    <div
      className={`fixed inset-0 flex flex-col items-center pointer-events-none px-4 ${
        isTop ? "justify-start pt-2" : "justify-end pb-2"
      }`}
    >
      <AnimatePresence mode="wait">
        {voiceShown && hud ? (
          <motion.div
            key="voice-capsule"
            initial={{ opacity: 0, scale: 0.92, y: isTop ? -10 : 12 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.95, y: isTop ? -6 : 8 }}
            transition={{ duration: 0.24, ease: [0.22, 1, 0.36, 1] }}
            className="flex items-center gap-3.5 px-4 h-[46px] rounded-full border backdrop-blur-md"
            style={{
              background: hud.dark_mode
                ? "rgba(17, 21, 28, 0.94)"
                : "rgba(255, 255, 255, 0.95)",
              borderColor: hud.voice_hands_free
                ? "rgba(245, 158, 11, 0.45)"
                : hud.voice_arming
                  ? "var(--border-strong)"
                  : "rgba(16, 185, 129, 0.42)",
              boxShadow: hud.dark_mode
                ? "0 14px 36px -10px rgba(0,0,0,0.78), 0 0 0 1px rgba(255,255,255,0.06) inset"
                : "0 14px 32px -10px rgba(15,23,42,0.22)",
            }}
          >
            {/* Left status beacon */}
            <div className="flex items-center gap-2 shrink-0">
              <span
                className={`w-2 h-2 rounded-full ${
                  hud.voice_arming ? "" : "vibe-live-dot"
                }`}
                style={{
                  background: hud.voice_arming
                    ? "var(--ink-muted)"
                    : hud.voice_hands_free
                      ? "var(--amber)"
                      : "var(--accent-bright)",
                }}
              />
              {hud.voice_hands_free ? (
                <Lock className="w-3.5 h-3.5" style={{ color: "var(--amber)" }} />
              ) : (
                <Mic
                  className="w-3.5 h-3.5"
                  style={{
                    color: hud.voice_arming ? "var(--ink-muted)" : "var(--accent-bright)",
                  }}
                />
              )}
              <span
                className="text-[12px] font-medium tracking-tight"
                style={{ color: "var(--ink-primary)" }}
              >
                {hud.voice_arming
                  ? "预热拾音"
                  : hud.voice_hands_free
                    ? "免提锁定"
                    : "正在倾听"}
              </span>
            </div>

            {/* Center 240Hz spring ripple waveform */}
            <div className="px-1">
              <RippleWaveform
                bands={hud.voice_bands}
                level={hud.voice_level}
                active={hud.voice_active}
                arming={hud.voice_arming}
                accentColor={hud.voice_hands_free ? "var(--amber)" : "var(--accent-bright)"}
                height={20}
                barWidth={3}
              />
            </div>

            {/* Right elapsed timer & profile pill */}
            <div className="flex items-center gap-2 shrink-0">
              <span
                className="text-[11px] font-mono tabular-nums"
                style={{ color: "var(--ink-muted)" }}
              >
                {fmtTime}
              </span>
              <span
                className="text-[10.5px] px-2 py-0.5 rounded-full font-medium"
                style={{
                  background: "var(--bg-surface-2)",
                  color: "var(--ink-secondary)",
                }}
              >
                {hud.active_profile_name}
              </span>
            </div>
          </motion.div>
        ) : transcribingShown && hud ? (
          <motion.div
            key="transcribing-capsule"
            initial={{ opacity: 0, scale: 0.94, y: isTop ? -8 : 8 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.95, y: isTop ? -6 : 6 }}
            transition={{ duration: 0.22, ease: [0.22, 1, 0.36, 1] }}
            className="flex items-center gap-3 px-4 h-[44px] rounded-full border backdrop-blur-md"
            style={{
              background: hud.dark_mode
                ? "rgba(17, 21, 28, 0.95)"
                : "rgba(255, 255, 255, 0.96)",
              borderColor: "rgba(56, 189, 248, 0.48)",
              boxShadow: hud.dark_mode
                ? "0 14px 36px -10px rgba(0,0,0,0.78)"
                : "0 14px 30px -10px rgba(15,23,42,0.22)",
            }}
          >
            <Loader2 className="w-4 h-4 animate-spin" style={{ color: "var(--sky)" }} />
            <span className="text-[12.5px] font-medium" style={{ color: "var(--ink-primary)" }}>
              正在静默转写并上屏…
            </span>
          </motion.div>
        ) : toastVisible && hud ? (
          <motion.div
            key={`toast-${hud.toast_seq}`}
            initial={{ opacity: 0, scale: 0.94, y: isTop ? -10 : 10 }}
            animate={{ opacity: 1, scale: 1, y: 0 }}
            exit={{ opacity: 0, scale: 0.96, y: isTop ? -6 : 6 }}
            transition={{ duration: 0.22, ease: [0.22, 1, 0.36, 1] }}
            className="flex items-center gap-2.5 px-4 py-2.5 rounded-2xl border backdrop-blur-md max-w-[380px]"
            style={{
              background: hud.dark_mode
                ? "rgba(17, 21, 28, 0.94)"
                : "rgba(255, 255, 255, 0.96)",
              borderColor: "var(--border-strong)",
              boxShadow: hud.dark_mode
                ? "0 14px 36px -10px rgba(0,0,0,0.78)"
                : "0 14px 30px -10px rgba(15,23,42,0.22)",
            }}
          >
            <div
              className="w-6 h-6 rounded-full flex items-center justify-center shrink-0"
              style={{ background: "var(--accent-soft)", color: "var(--accent-bright)" }}
            >
              <Sparkles className="w-3.5 h-3.5" />
            </div>
            <div className="min-w-0">
              <div
                className="text-[12.5px] font-semibold truncate"
                style={{ color: "var(--ink-primary)" }}
              >
                {hud.toast_title}
              </div>
              {hud.toast_detail && (
                <div
                  className="text-[11px] truncate"
                  style={{ color: "var(--ink-muted)" }}
                >
                  {hud.toast_detail}
                </div>
              )}
            </div>
          </motion.div>
        ) : null}
      </AnimatePresence>
    </div>
  );
}
