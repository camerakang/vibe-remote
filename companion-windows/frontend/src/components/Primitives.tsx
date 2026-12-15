import type { ReactNode } from "react";
import { motion } from "motion/react";

export function Switch({
  checked,
  onChange,
  disabled,
  label,
}: {
  checked: boolean;
  onChange: (next: boolean) => void;
  disabled?: boolean;
  label?: string;
}) {
  return (
    <button
      type="button"
      role="switch"
      aria-checked={checked}
      aria-label={label}
      disabled={disabled}
      onClick={() => onChange(!checked)}
      className="tactile relative inline-flex h-[22px] w-[40px] shrink-0 items-center rounded-full border p-[2px] cursor-pointer disabled:opacity-45"
      style={{
        background: checked ? "var(--accent)" : "var(--bg-surface-hover)",
        borderColor: checked ? "var(--accent)" : "var(--border-strong)",
      }}
    >
      <motion.span
        layout
        transition={{ type: "spring", stiffness: 560, damping: 36 }}
        className="block h-[16px] w-[16px] rounded-full bg-white shadow-sm"
        style={{ marginLeft: checked ? "auto" : 0 }}
      />
    </button>
  );
}

export function SettingRow({
  title,
  description,
  right,
  badge,
}: {
  title: string;
  description?: string;
  right: ReactNode;
  badge?: ReactNode;
}) {
  return (
    <div
      className="flex items-center justify-between gap-4 py-3.5 px-4 border-b last:border-b-0"
      style={{ borderColor: "var(--border-subtle)" }}
    >
      <div className="min-w-0">
        <div className="flex items-center gap-2">
          <span className="text-[13.5px] font-medium" style={{ color: "var(--ink-primary)" }}>
            {title}
          </span>
          {badge}
        </div>
        {description && (
          <p className="mt-0.5 text-[12px] leading-relaxed" style={{ color: "var(--ink-muted)" }}>
            {description}
          </p>
        )}
      </div>
      <div className="shrink-0">{right}</div>
    </div>
  );
}

export function SegmentedControl<T extends string>({
  options,
  value,
  onChange,
  layoutId,
}: {
  options: Array<{ value: T; label: string; icon?: ReactNode }>;
  value: T;
  onChange: (next: T) => void;
  layoutId: string;
}) {
  return (
    <div
      className="inline-flex items-center p-1 rounded-xl border gap-0.5"
      style={{
        background: "var(--bg-surface-2)",
        borderColor: "var(--border-subtle)",
      }}
    >
      {options.map((opt) => {
        const active = opt.value === value;
        return (
          <button
            key={opt.value}
            type="button"
            onClick={() => onChange(opt.value)}
            className="tactile relative px-3 py-1.5 rounded-lg text-[12px] font-medium flex items-center gap-1.5 cursor-pointer"
            style={{
              color: active ? "var(--ink-primary)" : "var(--ink-muted)",
            }}
          >
            {active && (
              <motion.span
                layoutId={layoutId}
                transition={{ type: "spring", stiffness: 520, damping: 38 }}
                className="absolute inset-0 rounded-lg border"
                style={{
                  background: "var(--bg-surface)",
                  borderColor: "var(--border-strong)",
                  boxShadow: "0 1px 2px rgba(0,0,0,0.18)",
                }}
              />
            )}
            <span className="relative z-10 flex items-center gap-1.5">
              {opt.icon}
              {opt.label}
            </span>
          </button>
        );
      })}
    </div>
  );
}

export function StatusPill({
  tone,
  children,
  pulse,
}: {
  tone: "accent" | "amber" | "sky" | "danger" | "neutral";
  children: ReactNode;
  pulse?: boolean;
}) {
  const styles = {
    accent: { bg: "var(--accent-soft)", fg: "var(--accent-bright)" },
    amber: { bg: "var(--amber-soft)", fg: "var(--amber)" },
    sky: { bg: "var(--sky-soft)", fg: "var(--sky)" },
    danger: { bg: "var(--danger-soft)", fg: "var(--danger)" },
    neutral: { bg: "var(--bg-surface-2)", fg: "var(--ink-secondary)" },
  }[tone];
  return (
    <span
      className="inline-flex items-center gap-1.5 px-2.5 py-1 rounded-full text-[11.5px] font-medium"
      style={{ background: styles.bg, color: styles.fg }}
    >
      <span
        className={`w-1.5 h-1.5 rounded-full ${pulse ? "vibe-live-dot" : ""}`}
        style={{ background: styles.fg }}
      />
      {children}
    </span>
  );
}

export function ActionButton({
  variant = "secondary",
  size = "md",
  onClick,
  disabled,
  children,
  className = "",
}: {
  variant?: "primary" | "secondary" | "ghost" | "danger";
  size?: "sm" | "md";
  onClick?: () => void;
  disabled?: boolean;
  children: ReactNode;
  className?: string;
}) {
  const pad = size === "sm" ? "px-2.5 py-1.5 text-[12px]" : "px-3.5 py-2 text-[12.5px]";
  const palette = {
    primary: {
      background: "var(--accent)",
      color: "#ffffff",
      borderColor: "transparent",
    },
    secondary: {
      background: "var(--bg-surface-2)",
      color: "var(--ink-primary)",
      borderColor: "var(--border-strong)",
    },
    ghost: {
      background: "transparent",
      color: "var(--ink-secondary)",
      borderColor: "transparent",
    },
    danger: {
      background: "var(--danger-soft)",
      color: "var(--danger)",
      borderColor: "transparent",
    },
  }[variant];

  return (
    <button
      type="button"
      disabled={disabled}
      onClick={onClick}
      className={`tactile inline-flex items-center justify-center gap-1.5 rounded-xl font-medium border cursor-pointer disabled:opacity-45 disabled:cursor-not-allowed ${pad} ${className}`}
      style={palette}
    >
      {children}
    </button>
  );
}

export function PageHeader({
  title,
  subtitle,
  actions,
}: {
  title: string;
  subtitle: string;
  actions?: ReactNode;
}) {
  return (
    <div className="flex items-start justify-between gap-4 mb-5">
      <div>
        <h1
          className="text-[20px] font-semibold tracking-tight"
          style={{ color: "var(--ink-primary)" }}
        >
          {title}
        </h1>
        <p className="mt-1 text-[13px]" style={{ color: "var(--ink-muted)" }}>
          {subtitle}
        </p>
      </div>
      {actions && <div className="flex items-center gap-2 shrink-0">{actions}</div>}
    </div>
  );
}

export function SectionCard({
  title,
  subtitle,
  right,
  children,
  padded = true,
}: {
  title?: string;
  subtitle?: string;
  right?: ReactNode;
  children: ReactNode;
  padded?: boolean;
}) {
  return (
    <div className="surface-card rounded-2xl overflow-hidden">
      {title && (
        <div
          className="flex items-center justify-between gap-3 px-4 py-3 border-b"
          style={{ borderColor: "var(--border-subtle)" }}
        >
          <div>
            <h2 className="text-[13.5px] font-semibold" style={{ color: "var(--ink-primary)" }}>
              {title}
            </h2>
            {subtitle && (
              <p className="text-[11.5px] mt-0.5" style={{ color: "var(--ink-muted)" }}>
                {subtitle}
              </p>
            )}
          </div>
          {right}
        </div>
      )}
      <div className={padded ? "p-4" : ""}>{children}</div>
    </div>
  );
}

export function MicRmsMeter({
  liveRms,
  peakRms,
  active,
}: {
  liveRms: number;
  peakRms: number | null;
  active: boolean;
}) {
  const bars = 24;
  const filled = Math.round(liveRms * bars);
  const peakIdx = peakRms !== null ? Math.min(bars - 1, Math.round(peakRms * bars)) : -1;

  return (
    <div className="flex items-center gap-[3px] h-7">
      {Array.from({ length: bars }, (_, i) => {
        const lit = active && i < filled;
        const isPeak = peakIdx >= 0 && i === peakIdx && (peakRms ?? 0) > 0.04;
        const ratio = i / bars;
        const color =
          ratio > 0.8
            ? "var(--danger)"
            : ratio > 0.58
              ? "var(--amber)"
              : "var(--accent-bright)";
        return (
          <div
            key={i}
            className="flex-1 rounded-full transition-colors duration-75"
            style={{
              height: `${45 + Math.round(Math.sin((i / bars) * Math.PI) * 55)}%`,
              background: lit || isPeak ? color : "var(--bg-surface-hover)",
              opacity: lit ? 1 : isPeak ? 0.85 : 0.45,
            }}
          />
        );
      })}
    </div>
  );
}
