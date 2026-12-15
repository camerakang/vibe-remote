import { useEffect, useRef } from "react";

/**
 * 240Hz spring-damped ripple waveform (inspired by amicalhq/amical RippleWaveform.tsx
 * + Handy RecordingOverlay arming pulse).
 * Updates bar heights directly via DOM style to keep 120fps smooth with zero React re-renders.
 */
const RING_DELAY_MS = 46;
const RING_GAIN = [1.0, 0.88, 0.72, 0.56, 0.42, 0.3];
const CENTER = RING_GAIN.length - 1;
const BAR_COUNT = 2 * RING_GAIN.length - 1; // 11 bars matching hardware 11-band RMS
const HISTORY_MS = RING_DELAY_MS * CENTER + 60;
const SPRING_STIFFNESS = 420;
const SPRING_DAMPING = 2 * 0.58 * Math.sqrt(SPRING_STIFFNESS);
const SPRING_STEP_S = 1 / 240;
const BREATHE_AMPLITUDE = 0.09;
const BREATHE_HZ = 0.65;

const smoothstep = (a: number, b: number, x: number) => {
  const t = Math.min(1, Math.max(0, (x - a) / (b - a)));
  return t * t * (3 - 2 * t);
};

interface RippleWaveformProps {
  bands: number[];
  level: number;
  active: boolean;
  arming?: boolean;
  accentColor?: string;
  height?: number;
  barWidth?: number;
}

export function RippleWaveform({
  bands,
  level,
  active,
  arming = false,
  accentColor = "var(--accent-bright)",
  height = 22,
  barWidth = 3,
}: RippleWaveformProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const latestRef = useRef({ bands, level });
  latestRef.current = { bands, level };

  useEffect(() => {
    const root = rootRef.current;
    if (!root || !active || arming) return;
    const bars = Array.from(root.children) as HTMLElement[];
    const springs = Array.from({ length: BAR_COUNT }, () => ({ x: 0.12, v: 0 }));
    const history: Array<[number, number]> = [];
    let slowLevel = 0;
    let lastMs = performance.now();
    let raf = 0;

    const levelAt = (timeMs: number) => {
      for (let i = history.length - 1; i >= 0; i--) {
        const [t, lvl] = history[i];
        if (t > timeMs) continue;
        const next = history[i + 1];
        if (!next) return lvl;
        return lvl + ((next[1] - lvl) * (timeMs - t)) / Math.max(1, next[0] - t);
      }
      return 0;
    };

    const tick = (nowMs: number) => {
      const dt = Math.min(0.08, Math.max(0.001, (nowMs - lastMs) / 1000));
      lastMs = nowMs;
      const { bands: curBands, level: curLevel } = latestRef.current;
      history.push([nowMs, curLevel]);
      while (history.length > 2 && history[1][0] < nowMs - HISTORY_MS) {
        history.shift();
      }
      const tau = curLevel > slowLevel ? 0.05 : 0.32;
      slowLevel += (curLevel - slowLevel) * (1 - Math.exp(-dt / tau));
      const idle = 1 - smoothstep(0.04, 0.22, slowLevel);

      for (let i = 0; i < BAR_COUNT; i++) {
        const ring = Math.abs(i - CENTER);
        const breathe =
          0.5 + 0.5 * Math.sin(2 * Math.PI * BREATHE_HZ * (nowMs / 1000) - ring * 0.72);
        const bandVal = curBands[i] ?? curLevel;
        const rippleVal = levelAt(nowMs - ring * RING_DELAY_MS) * RING_GAIN[ring];
        const target = Math.min(
          1.05,
          bandVal * 0.58 + rippleVal * 0.48 + idle * BREATHE_AMPLITUDE * breathe,
        );
        const sp = springs[i];
        for (let rem = dt; rem > 0; rem -= SPRING_STEP_S) {
          const h = Math.min(rem, SPRING_STEP_S);
          sp.v += (SPRING_STIFFNESS * (target - sp.x) - SPRING_DAMPING * sp.v) * h;
          sp.x += sp.v * h;
        }
        const v = Math.min(1.06, Math.max(0.08, sp.x));
        const px = Math.round(3 + (height - 3) * v);
        const bar = bars[i];
        if (bar) {
          bar.style.height = `${px}px`;
          bar.style.opacity = `${(0.68 + 0.32 * Math.min(v, 1)).toFixed(2)}`;
        }
      }
      raf = requestAnimationFrame(tick);
    };
    raf = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(raf);
  }, [active, arming, height]);

  if (arming) {
    return (
      <div
        className="flex items-center gap-[3px]"
        style={{ height }}
        aria-label="麦克风预热中"
      >
        {Array.from({ length: BAR_COUNT }, (_, i) => {
          const dist = Math.abs(i - CENTER);
          return (
            <span
              key={i}
              className="arming-bar rounded-full"
              style={{
                width: barWidth,
                height: 6,
                background: "var(--ink-muted)",
                animationDelay: `${dist * 75}ms`,
              }}
            />
          );
        })}
      </div>
    );
  }

  return (
    <div
      ref={rootRef}
      className="flex items-center gap-[3px]"
      style={{ height }}
      aria-label="实时声纹"
    >
      {Array.from({ length: BAR_COUNT }, (_, i) => (
        <span
          key={i}
          className="rounded-full"
          style={{
            width: barWidth,
            height: active ? 6 : 4,
            background: accentColor,
            opacity: active ? 0.85 : 0.35,
          }}
        />
      ))}
    </div>
  );
}
