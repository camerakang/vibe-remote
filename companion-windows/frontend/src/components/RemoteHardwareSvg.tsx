import type { ControlId } from "@/lib/types";

/**
 * Precision CAD v6.9 interactive SVG chassis of Vibe Remote:
 * - Anodized brushed aluminum silhouette with top acoustic mic port + hidden translucent LED bar
 * - Right-top 3-way mode slider (OFF / 2.4G / USB)
 * - Ø22.4mm 7-in-1 rotary encoder dial + 4-way navigation ring + sunken OK
 * - Ø19.0mm 48-tooth knurled center scroll wheel
 * - Symmetrical 16.5mm side switches (Fn / PTT) that flip cleanly in Left-Hand Mirror mode
 * - Front 8 keys: ○ K1/K2, dual-ended pills K3/K5 (with tactile nib) & K4/K6, bottom ○ K7/K8
 */
interface RemoteHardwareSvgProps {
  selectedControl: ControlId | null;
  hoveredControl: ControlId | null;
  livePressedControl: ControlId | null;
  mirrorLeftHand: boolean;
  overriddenControls?: Set<ControlId>;
  ledActive?: boolean;
  ledHandsFree?: boolean;
  compact?: boolean;
  onSelect?: (ctrl: ControlId) => void;
  onHover?: (ctrl: ControlId | null) => void;
}

export function RemoteHardwareSvg({
  selectedControl,
  hoveredControl,
  livePressedControl,
  mirrorLeftHand,
  overriddenControls,
  ledActive = false,
  ledHandsFree = false,
  compact = false,
  onSelect,
  onHover,
}: RemoteHardwareSvgProps) {
  const stateOf = (id: ControlId) => {
    const live = livePressedControl === id;
    const selected = selectedControl === id;
    const hovered = hoveredControl === id;
    const overridden = overriddenControls?.has(id) ?? false;
    return { live, selected, hovered, overridden };
  };

  const keyStroke = (id: ControlId) => {
    const s = stateOf(id);
    if (s.live) return "#34d399";
    if (s.selected) return "#38bdf8";
    if (s.overridden) return "#f59e0b";
    if (s.hovered) return "rgba(255,255,255,0.45)";
    return "rgba(255,255,255,0.14)";
  };

  const keyFill = (id: ControlId, base = "#1d222c") => {
    const s = stateOf(id);
    if (s.live) return "#065f46";
    if (s.selected) return "#0c2d48";
    if (s.hovered) return "#272e3c";
    return base;
  };

  const bind = (id: ControlId) => ({
    onClick: () => onSelect?.(id),
    onMouseEnter: () => onHover?.(id),
    onMouseLeave: () => onHover?.(null),
    style: { cursor: onSelect ? "pointer" : "default" },
  });

  const sideLeftLabel = mirrorLeftHand ? "PTT" : "Fn";
  const sideRightLabel = mirrorLeftHand ? "Fn" : "PTT";

  return (
    <svg
      viewBox="0 0 260 520"
      className={compact ? "w-[175px] h-auto drop-shadow-2xl" : "w-[238px] h-auto select-none"}
      role="img"
      aria-label="Vibe Remote 实体硬件交互图"
    >
      <defs>
        <linearGradient id="vibeChassis" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0%" stopColor="#2c323e" />
          <stop offset="48%" stopColor="#1b1f27" />
          <stop offset="100%" stopColor="#12151c" />
        </linearGradient>
        <linearGradient id="vibeRim" x1="0" y1="0" x2="0" y2="1">
          <stop offset="0%" stopColor="rgba(255,255,255,0.28)" />
          <stop offset="35%" stopColor="rgba(255,255,255,0.06)" />
          <stop offset="100%" stopColor="rgba(255,255,255,0.14)" />
        </linearGradient>
        <radialGradient id="dialMetal" cx="35%" cy="30%" r="70%">
          <stop offset="0%" stopColor="#323946" />
          <stop offset="100%" stopColor="#181c24" />
        </radialGradient>
        <linearGradient id="wheelMetal" x1="0" y1="0" x2="1" y2="0">
          <stop offset="0%" stopColor="#191d26" />
          <stop offset="50%" stopColor="#394150" />
          <stop offset="100%" stopColor="#191d26" />
        </linearGradient>
        <filter id="softGlow" x="-30%" y="-30%" width="160%" height="160%">
          <feGaussianBlur stdDeviation="4" result="blur" />
          <feMerge>
            <feMergeNode in="blur" />
            <feMergeNode in="SourceGraphic" />
          </feMerge>
        </filter>
      </defs>

      <ellipse cx="130" cy="496" rx="70" ry="12" fill="rgba(0,0,0,0.34)" />

      {/* Right-top 3-way physical mode slider */}
      <rect
        x="212"
        y="78"
        width="9"
        height="34"
        rx="4"
        fill="#11141b"
        stroke="rgba(255,255,255,0.16)"
        strokeWidth="1"
      />
      <rect x="214" y="88" width="5" height="12" rx="2" fill="#475569" />

      {/* Left 16.5mm Side Switch */}
      <g {...bind("SideLeft")}>
        <rect
          x="37"
          y="168"
          width="13"
          height="58"
          rx="5"
          fill={keyFill("SideLeft", "#252b36")}
          stroke={keyStroke("SideLeft")}
          strokeWidth={stateOf("SideLeft").selected || stateOf("SideLeft").live ? 2 : 1.2}
        />
        <text
          x="43"
          y="197"
          textAnchor="middle"
          dominantBaseline="central"
          fill={mirrorLeftHand ? "#34d399" : "#94a3b8"}
          fontSize="7.5"
          fontWeight="700"
          transform="rotate(-90 43 197)"
        >
          {sideLeftLabel}
        </text>
      </g>

      {/* Right 16.5mm Side Switch */}
      <g {...bind("SideRight")}>
        <rect
          x="210"
          y="168"
          width="13"
          height="58"
          rx="5"
          fill={keyFill("SideRight", "#252b36")}
          stroke={keyStroke("SideRight")}
          strokeWidth={stateOf("SideRight").selected || stateOf("SideRight").live ? 2 : 1.2}
        />
        <text
          x="217"
          y="197"
          textAnchor="middle"
          dominantBaseline="central"
          fill={mirrorLeftHand ? "#94a3b8" : "#34d399"}
          fontSize="7.5"
          fontWeight="700"
          transform="rotate(90 217 197)"
        >
          {sideRightLabel}
        </text>
      </g>

      {/* Main Anodized Body */}
      <rect
        x="48"
        y="22"
        width="164"
        height="466"
        rx="38"
        fill="url(#vibeChassis)"
        stroke="url(#vibeRim)"
        strokeWidth="1.6"
      />
      <rect
        x="53"
        y="27"
        width="154"
        height="456"
        rx="34"
        fill="none"
        stroke="rgba(255,255,255,0.04)"
        strokeWidth="1"
      />

      {/* Top MEMS Mic Port + Flush Milk-White LED Light Pipe */}
      <circle cx="130" cy="44" r="3" fill="#090b0f" stroke="rgba(255,255,255,0.18)" strokeWidth="0.8" />
      <rect
        x="110"
        y="55"
        width="40"
        height="4.5"
        rx="2.25"
        fill={ledActive ? (ledHandsFree ? "#f59e0b" : "#34d399") : "rgba(255,255,255,0.16)"}
        filter={ledActive ? "url(#softGlow)" : undefined}
      />

      {/* Ø22.4mm 7-in-1 Outer Rotary Dial */}
      <g {...bind("Dial")}>
        <circle
          cx="130"
          cy="132"
          r="56"
          fill={keyFill("Dial", "url(#dialMetal)")}
          stroke={keyStroke("Dial")}
          strokeWidth={stateOf("Dial").selected || stateOf("Dial").live ? 2.4 : 1.5}
        />
        {Array.from({ length: 24 }, (_, idx) => {
          const angle = (idx * 15 * Math.PI) / 180;
          const x1 = 130 + Math.cos(angle) * 51;
          const y1 = 132 + Math.sin(angle) * 51;
          const x2 = 130 + Math.cos(angle) * 54.5;
          const y2 = 132 + Math.sin(angle) * 54.5;
          return (
            <line
              key={idx}
              x1={x1}
              y1={y1}
              x2={x2}
              y2={y2}
              stroke="rgba(255,255,255,0.16)"
              strokeWidth="1"
            />
          );
        })}
      </g>

      {/* 4-Way Navigation Ring */}
      <g {...bind("Nav")}>
        <circle
          cx="130"
          cy="132"
          r="42"
          fill={keyFill("Nav", "#1b2029")}
          stroke={keyStroke("Nav")}
          strokeWidth={stateOf("Nav").selected || stateOf("Nav").live ? 2.2 : 1.1}
        />
        <polygon points="130,96 126,102 134,102" fill="rgba(255,255,255,0.45)" />
        <polygon points="130,168 126,162 134,162" fill="rgba(255,255,255,0.45)" />
        <polygon points="94,132 100,128 100,136" fill="rgba(255,255,255,0.45)" />
        <polygon points="166,132 160,128 160,136" fill="rgba(255,255,255,0.45)" />
      </g>

      {/* Sunken Center OK */}
      <g {...bind("Ok")}>
        <circle
          cx="130"
          cy="132"
          r="21"
          fill={keyFill("Ok", "#242a35")}
          stroke={keyStroke("Ok")}
          strokeWidth={stateOf("Ok").selected || stateOf("Ok").live ? 2.2 : 1.3}
        />
        <text
          x="130"
          y="133"
          textAnchor="middle"
          dominantBaseline="central"
          fill="#e2e8f0"
          fontSize="11"
          fontWeight="600"
          letterSpacing="0.06em"
        >
          OK
        </text>
      </g>

      {/* Upper Round Keys K1 / K2 */}
      {(["K1", "K2"] as const).map((id) => {
        const cx = id === "K1" ? 84 : 176;
        const label =
          (id === "K1" && !mirrorLeftHand) || (id === "K2" && mirrorLeftHand) ? "BK" : "ESC";
        return (
          <g key={id} {...bind(id)}>
            <circle
              cx={cx}
              cy="238"
              r="20"
              fill={keyFill(id)}
              stroke={keyStroke(id)}
              strokeWidth={stateOf(id).selected || stateOf(id).live ? 2.2 : 1.3}
            />
            <text
              x={cx}
              y="238"
              textAnchor="middle"
              dominantBaseline="central"
              fill="#cbd5e1"
              fontSize="10"
              fontWeight="600"
            >
              {label}
            </text>
          </g>
        );
      })}

      {/* Center Ø19.0mm 48-Tooth Crown Scroll Wheel */}
      <g {...bind("Wheel")}>
        <rect
          x="119"
          y="224"
          width="22"
          height="84"
          rx="11"
          fill={stateOf("Wheel").selected || stateOf("Wheel").live ? keyFill("Wheel") : "url(#wheelMetal)"}
          stroke={keyStroke("Wheel")}
          strokeWidth={stateOf("Wheel").selected || stateOf("Wheel").live ? 2.2 : 1.3}
        />
        {Array.from({ length: 11 }, (_, idx) => (
          <line
            key={idx}
            x1="122"
            y1={234 + idx * 6.4}
            x2="138"
            y2={234 + idx * 6.4}
            stroke="rgba(255,255,255,0.22)"
            strokeWidth="1.2"
            strokeLinecap="round"
          />
        ))}
      </g>

      {/* Left Dual-ended Pill Rocker: K3 / K5 */}
      <rect
        x="64"
        y="294"
        width="40"
        height="98"
        rx="20"
        fill="#161a22"
        stroke="rgba(255,255,255,0.1)"
        strokeWidth="1"
      />
      <g {...bind("K3")}>
        <path
          d="M66,342 L66,314 A18,18 0 0 1 102,314 L102,342 Z"
          fill={keyFill("K3")}
          stroke={keyStroke("K3")}
          strokeWidth={stateOf("K3").selected || stateOf("K3").live ? 2 : 1.1}
        />
        <text x="84" y="322" textAnchor="middle" fill="#cbd5e1" fontSize="9.5" fontWeight="600">
          {mirrorLeftHand ? "CMD" : "TAB"}
        </text>
      </g>
      <g {...bind("K5")}>
        <path
          d="M66,344 L102,344 L102,372 A18,18 0 0 1 66,372 Z"
          fill={keyFill("K5")}
          stroke={keyStroke("K5")}
          strokeWidth={stateOf("K5").selected || stateOf("K5").live ? 2 : 1.1}
        />
        <text x="84" y="366" textAnchor="middle" fill="#cbd5e1" fontSize="9.5" fontWeight="600">
          {mirrorLeftHand ? "REF" : "SW"}
        </text>
      </g>
      <rect x="78" y="341.5" width="12" height="2.4" rx="1.2" fill="rgba(255,255,255,0.4)" />

      {/* Right Dual-ended Pill Rocker: K4 / K6 */}
      <rect
        x="156"
        y="294"
        width="40"
        height="98"
        rx="20"
        fill="#161a22"
        stroke="rgba(255,255,255,0.1)"
        strokeWidth="1"
      />
      <g {...bind("K4")}>
        <path
          d="M158,342 L158,314 A18,18 0 0 1 194,314 L194,342 Z"
          fill={keyFill("K4")}
          stroke={keyStroke("K4")}
          strokeWidth={stateOf("K4").selected || stateOf("K4").live ? 2 : 1.1}
        />
        <text x="176" y="322" textAnchor="middle" fill="#cbd5e1" fontSize="9.5" fontWeight="600">
          {mirrorLeftHand ? "TAB" : "CMD"}
        </text>
      </g>
      <g {...bind("K6")}>
        <path
          d="M158,344 L194,344 L194,372 A18,18 0 0 1 158,372 Z"
          fill={keyFill("K6")}
          stroke={keyStroke("K6")}
          strokeWidth={stateOf("K6").selected || stateOf("K6").live ? 2 : 1.1}
        />
        <text x="176" y="366" textAnchor="middle" fill="#cbd5e1" fontSize="9.5" fontWeight="600">
          {mirrorLeftHand ? "SW" : "REF"}
        </text>
      </g>

      {/* Bottom Round Keys K7 / K8 */}
      {(["K7", "K8"] as const).map((id) => {
        const cx = id === "K7" ? 84 : 176;
        const label =
          (id === "K7" && !mirrorLeftHand) || (id === "K8" && mirrorLeftHand) ? "PST" : "+";
        return (
          <g key={id} {...bind(id)}>
            <circle
              cx={cx}
              cy="432"
              r="20"
              fill={keyFill(id)}
              stroke={keyStroke(id)}
              strokeWidth={stateOf(id).selected || stateOf(id).live ? 2.2 : 1.3}
            />
            <text
              x={cx}
              y="432"
              textAnchor="middle"
              dominantBaseline="central"
              fill="#cbd5e1"
              fontSize={label === "+" ? "15" : "10"}
              fontWeight="600"
            >
              {label}
            </text>
          </g>
        );
      })}

      <text
        x="130"
        y="472"
        textAnchor="middle"
        fill="rgba(255,255,255,0.22)"
        fontSize="7.5"
        fontWeight="600"
        letterSpacing="0.22em"
      >
        VIBE REMOTE
      </text>
    </svg>
  );
}
