import type { ControlId, KeyAction, MappingLayer, TriggerKind } from "./types";

export interface ControlMeta {
  id: ControlId;
  tag: string;
  name: string;
  keycap: string;
  triggers: TriggerKind[];
  column: "left" | "right";
  /** Anchor point inside CAD v6.9 SVG (viewBox 0 0 260 520) */
  anchorX: number;
  anchorY: number;
}

export const CONTROL_META: Record<ControlId, ControlMeta> = {
  Dial: {
    id: "Dial",
    tag: "DIAL",
    name: "外圈旋钮",
    keycap: "DIAL",
    triggers: ["Ccw", "Cw"],
    column: "left",
    anchorX: 74,
    anchorY: 112,
  },
  Nav: {
    id: "Nav",
    tag: "4向",
    name: "四向导航",
    keycap: "NAV",
    triggers: ["Single", "Long"],
    column: "left",
    anchorX: 90,
    anchorY: 148,
  },
  Ok: {
    id: "Ok",
    tag: "OK",
    name: "中心确认",
    keycap: "OK",
    triggers: ["Single", "Double", "Long"],
    column: "right",
    anchorX: 162,
    anchorY: 132,
  },
  SideLeft: {
    id: "SideLeft",
    tag: "左侧",
    name: "左侧键 (默认 Fn)",
    keycap: "Fn",
    triggers: ["Hold", "DualSideHold"],
    column: "left",
    anchorX: 46,
    anchorY: 196,
  },
  SideRight: {
    id: "SideRight",
    tag: "右侧",
    name: "右侧键 (默认 PTT)",
    keycap: "PTT",
    triggers: ["Hold", "DualSideHold"],
    column: "right",
    anchorX: 214,
    anchorY: 196,
  },
  K1: {
    id: "K1",
    tag: "K1",
    name: "上圆左 · 删除",
    keycap: "BK",
    triggers: ["Single", "Double", "Long"],
    column: "left",
    anchorX: 84,
    anchorY: 238,
  },
  K2: {
    id: "K2",
    tag: "K2",
    name: "上圆右 · Esc",
    keycap: "ESC",
    triggers: ["Single", "Double", "Long"],
    column: "right",
    anchorX: 176,
    anchorY: 238,
  },
  Wheel: {
    id: "Wheel",
    tag: "滚轮",
    name: "48齿冠形滚轮",
    keycap: "WHL",
    triggers: ["Scroll", "Single", "Double", "Long"],
    column: "right",
    anchorX: 142,
    anchorY: 274,
  },
  K3: {
    id: "K3",
    tag: "K3",
    name: "左胶囊上 · Tab",
    keycap: "TAB",
    triggers: ["Single", "Double", "Long"],
    column: "left",
    anchorX: 84,
    anchorY: 318,
  },
  K4: {
    id: "K4",
    tag: "K4",
    name: "右胶囊上 · 命令",
    keycap: "CMD",
    triggers: ["Single", "Double", "Long"],
    column: "right",
    anchorX: 176,
    anchorY: 318,
  },
  K5: {
    id: "K5",
    tag: "K5",
    name: "左胶囊下 · 切窗",
    keycap: "SW",
    triggers: ["Single", "Double", "Long"],
    column: "left",
    anchorX: 84,
    anchorY: 368,
  },
  K6: {
    id: "K6",
    tag: "K6",
    name: "右胶囊下 · 刷新",
    keycap: "REF",
    triggers: ["Single", "Double", "Long"],
    column: "right",
    anchorX: 176,
    anchorY: 368,
  },
  K7: {
    id: "K7",
    tag: "K7",
    name: "底圆左 · 粘贴",
    keycap: "PST",
    triggers: ["Single", "Double", "Long"],
    column: "left",
    anchorX: 84,
    anchorY: 432,
  },
  K8: {
    id: "K8",
    tag: "K8",
    name: "底圆右 · 新建/宏",
    keycap: "+",
    triggers: ["Single", "Double", "Long"],
    column: "right",
    anchorX: 176,
    anchorY: 432,
  },
};

export const LEFT_COLUMN_CONTROLS: ControlId[] = [
  "Dial",
  "Nav",
  "SideLeft",
  "K1",
  "K3",
  "K5",
  "K7",
];

export const RIGHT_COLUMN_CONTROLS: ControlId[] = [
  "Ok",
  "SideRight",
  "K2",
  "Wheel",
  "K4",
  "K6",
  "K8",
];

export const TRIGGER_LABEL: Record<TriggerKind, string> = {
  Single: "单击",
  Double: "双击",
  Long: "长按",
  Ccw: "逆时针",
  Cw: "顺时针",
  Scroll: "滑动",
  Hold: "按住",
  DualSideHold: "双侧2s",
};

export function mirrorControl(ctrl: ControlId): ControlId {
  switch (ctrl) {
    case "SideLeft": return "SideRight";
    case "SideRight": return "SideLeft";
    case "K1": return "K2";
    case "K2": return "K1";
    case "K3": return "K4";
    case "K4": return "K3";
    case "K5": return "K6";
    case "K6": return "K5";
    case "K7": return "K8";
    case "K8": return "K7";
    default: return ctrl;
  }
}

export function logicalControl(ctrl: ControlId, mirrorLeftHand: boolean): ControlId {
  return mirrorLeftHand ? mirrorControl(ctrl) : ctrl;
}

export function mappingKey(layer: MappingLayer, control: ControlId, trigger: TriggerKind): string {
  const layerIdx = layer === "Layer0" ? 0 : 1;
  return `${layerIdx}:${control}:${trigger}`;
}

export function resolveAction(
  store: { global_bindings: Record<string, KeyAction>; profile_overrides: Record<string, Record<string, KeyAction>> },
  profileId: string,
  layer: MappingLayer,
  physicalControl: ControlId,
  trigger: TriggerKind,
  mirrorLeftHand: boolean,
): { action: KeyAction; overridden: boolean } {
  const logical = logicalControl(physicalControl, mirrorLeftHand);
  const key = mappingKey(layer, logical, trigger);
  if (profileId !== "global") {
    const ov = store.profile_overrides[profileId]?.[key];
    if (ov) return { action: ov, overridden: true };
  }
  const base = store.global_bindings[key];
  return {
    action: base ?? {
      label: "未设置",
      category: "Disabled",
      shortcut_display: null,
      prompt_macro_id: null,
      hardware_action: { kind: 5, a: 0, b: 0 },
    },
    overridden: false,
  };
}

/** ZMK-Studio inspired concise abbreviation for dense keycap pills */
export function shortActionBadge(action: KeyAction): string {
  if (action.category === "Disabled") return "—";
  if (action.shortcut_display) {
    return action.shortcut_display
      .replace("Ctrl+", "⌃")
      .replace("Shift+", "⇧")
      .replace("Alt+", "⌥")
      .replace("Win+", "⊞")
      .replace("Backspace", "⌫")
      .replace("Enter", "↵")
      .replace("Space", "␣");
  }
  return action.label.length > 7 ? `${action.label.slice(0, 6)}…` : action.label;
}

export const COMMON_ACTION_PRESETS: KeyAction[] = [
  { label: "Enter 发送", category: "Shortcut", shortcut_display: "Enter", prompt_macro_id: null, hardware_action: null },
  { label: "Shift+Enter 换行", category: "Shortcut", shortcut_display: "Shift+Enter", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+Enter 强发", category: "Shortcut", shortcut_display: "Ctrl+Enter", prompt_macro_id: null, hardware_action: null },
  { label: "Esc 打断 AI", category: "Shortcut", shortcut_display: "Esc", prompt_macro_id: null, hardware_action: null },
  { label: "Backspace 删除", category: "Shortcut", shortcut_display: "Backspace", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+Z 撤销", category: "Shortcut", shortcut_display: "Ctrl+Z", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+Shift+Z 重做", category: "Shortcut", shortcut_display: "Ctrl+Shift+Z", prompt_macro_id: null, hardware_action: null },
  { label: "Tab 补全", category: "Shortcut", shortcut_display: "Tab", prompt_macro_id: null, hardware_action: null },
  { label: "Shift+Tab 切 Plan", category: "Shortcut", shortcut_display: "Shift+Tab", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+K 命令面板", category: "Shortcut", shortcut_display: "Ctrl+K", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+P 搜文件", category: "Shortcut", shortcut_display: "Ctrl+P", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+Shift+P 全命令", category: "Shortcut", shortcut_display: "Ctrl+Shift+P", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+N 新建", category: "Shortcut", shortcut_display: "Ctrl+N", prompt_macro_id: null, hardware_action: null },
  { label: "Alt+Tab 秒切", category: "Shortcut", shortcut_display: "Alt+Tab", prompt_macro_id: null, hardware_action: null },
  { label: "Win+Tab 任务视图", category: "Shortcut", shortcut_display: "Win+Tab", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+V 粘贴", category: "Shortcut", shortcut_display: "Ctrl+V", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+C 复制/强杀", category: "Shortcut", shortcut_display: "Ctrl+C", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+R 刷新", category: "Shortcut", shortcut_display: "Ctrl+R", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+W 关标签", category: "Shortcut", shortcut_display: "Ctrl+W", prompt_macro_id: null, hardware_action: null },
  { label: "Ctrl+S 保存", category: "Shortcut", shortcut_display: "Ctrl+S", prompt_macro_id: null, hardware_action: null },
  { label: "Win+Shift+S 截图", category: "Shortcut", shortcut_display: "Win+Shift+S", prompt_macro_id: null, hardware_action: null },
  { label: "聚焦输入框", category: "System", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 3, a: 0, b: 1 } },
  { label: "切 Profile", category: "System", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 3, a: 0, b: 3 } },
  { label: "音量 +", category: "Mouse", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 2, a: 233, b: 0 } },
  { label: "音量 -", category: "Mouse", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 2, a: 234, b: 0 } },
  { label: "播放 / 暂停", category: "Mouse", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 2, a: 205, b: 0 } },
  { label: "鼠标左键", category: "Mouse", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 4, a: 1, b: 1 } },
  { label: "鼠标右键", category: "Mouse", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 4, a: 2, b: 1 } },
  { label: "禁用此触发", category: "Disabled", shortcut_display: null, prompt_macro_id: null, hardware_action: { kind: 5, a: 0, b: 0 } },
];

export const PROMPT_SLOT_NAMES = ["K8 长按", "Fn + K3", "Fn + K4", "Fn + K6", "Fn + K7"];

export function formatVoiceHotkey(hk: {
  vk_code: number;
  ctrl: boolean;
  shift: boolean;
  alt: boolean;
  win: boolean;
}): string {
  if (hk.vk_code === 0xa5 && !hk.ctrl && !hk.shift && !hk.win) return "Right Alt";
  const parts: string[] = [];
  if (hk.win) parts.push("Win");
  if (hk.ctrl) parts.push("Ctrl");
  if (hk.shift) parts.push("Shift");
  if (hk.alt && hk.vk_code !== 0xa5) parts.push("Alt");
  if (hk.vk_code !== 0) parts.push(vkCodeToName(hk.vk_code));
  return parts.length ? parts.join(" + ") : "未绑定";
}

export function vkCodeToName(vk: number): string {
  if (vk >= 0x41 && vk <= 0x5a) return String.fromCharCode(vk);
  if (vk >= 0x30 && vk <= 0x39) return String.fromCharCode(vk);
  if (vk >= 0x70 && vk <= 0x87) return `F${vk - 0x70 + 1}`;
  const map: Record<number, string> = {
    0x20: "Space",
    0x0d: "Enter",
    0x1b: "Esc",
    0x09: "Tab",
    0x08: "Backspace",
    0xa5: "Right Alt",
    0xa3: "Right Ctrl",
    0xc0: "`",
    0xbc: ",",
    0xbe: ".",
    0xbf: "/",
  };
  return map[vk] ?? `VK 0x${vk.toString(16).toUpperCase()}`;
}

export function browserKeyToVk(e: KeyboardEvent): number | null {
  if (e.code === "AltRight") return 0xa5;
  if (e.code === "ControlRight") return 0xa3;
  if (e.key.length === 1) {
    const code = e.key.toUpperCase().charCodeAt(0);
    if ((code >= 65 && code <= 90) || (code >= 48 && code <= 57)) return code;
  }
  if (/^F([1-9]|1[0-2])$/.test(e.key)) {
    return 0x70 + (parseInt(e.key.slice(1), 10) - 1);
  }
  if (/^F(1[3-9]|2[0-4])$/.test(e.key)) {
    return 0x70 + (parseInt(e.key.slice(1), 10) - 1);
  }
  const specials: Record<string, number> = {
    " ": 0x20,
    Enter: 0x0d,
    Escape: 0x1b,
    Tab: 0x09,
    Backspace: 0x08,
    "`": 0xc0,
    ",": 0xbc,
    ".": 0xbe,
    "/": 0xbf,
  };
  return specials[e.key] ?? null;
}

export interface HotkeyConflictInfo {
  level: "safe" | "warn" | "danger";
  reason: string;
}

/** Windows shortcut conflict advisor (inspired by amical shortcut-validation.ts) */
export function analyzeVoiceHotkeyConflict(hk: {
  vk_code: number;
  ctrl: boolean;
  shift: boolean;
  alt: boolean;
  win: boolean;
}): HotkeyConflictInfo {
  if (hk.vk_code >= 0x7c && hk.vk_code <= 0x87) {
    return {
      level: "safe",
      reason: "零冲突功能键（F13–F24）：Windows 系统与主流软件均不占用此键段。",
    };
  }
  if (hk.alt && hk.vk_code === 0x20 && !hk.ctrl && !hk.shift && !hk.win) {
    return {
      level: "danger",
      reason: "高冲突警告：Alt+Space 是 Windows 窗口菜单与 PowerToys / uTools / Listary 默认热键，极易弹出其他软件！建议改用 F19 或开启「内置静默直出」。",
    };
  }
  if (hk.win && hk.vk_code === 0x48) {
    return {
      level: "warn",
      reason: "系统听写会弹出 Windows 原生语音工具条；若不希望出现任何系统弹窗，请切换「内置静默直出」。",
    };
  }
  if (hk.ctrl && hk.shift && (hk.vk_code === 0x52 || hk.vk_code === 0x44)) {
    return {
      level: "warn",
      reason: "中度冲突：Ctrl+Shift+R/D 在浏览器与 IDE 中常被占用（强制刷新 / 调试栏），建议改绑 F19。",
    };
  }
  if (hk.vk_code === 0xa5 && !hk.ctrl && !hk.shift && !hk.win) {
    return {
      level: "safe",
      reason: "低冲突单修饰键：已启用 amical/PowerToys 级扩展键与掩码释放，防止弹出菜单栏。",
    };
  }
  return {
    level: "safe",
    reason: "已启用掩码释放保护，若仍与其他软件冲突推荐改用 F19 或内置静默直出。",
  };
}

export function browserKeyToShortcutString(e: KeyboardEvent): string | null {
  const ignored = new Set(["Control", "Shift", "Alt", "Meta"]);
  if (ignored.has(e.key)) return null;
  const parts: string[] = [];
  if (e.ctrlKey) parts.push("Ctrl");
  if (e.shiftKey) parts.push("Shift");
  if (e.altKey) parts.push("Alt");
  if (e.metaKey) parts.push("Win");

  let mainKey = e.key;
  if (mainKey === " ") mainKey = "Space";
  else if (mainKey === "Escape") mainKey = "Esc";
  else if (mainKey === "ArrowLeft") mainKey = "Left";
  else if (mainKey === "ArrowRight") mainKey = "Right";
  else if (mainKey === "ArrowUp") mainKey = "Up";
  else if (mainKey === "ArrowDown") mainKey = "Down";
  else if (mainKey === "PageUp") mainKey = "PgUp";
  else if (mainKey === "PageDown") mainKey = "PgDn";
  else if (mainKey === "Delete") mainKey = "Del";
  else if (mainKey.length === 1) mainKey = mainKey.toUpperCase();
  parts.push(mainKey);
  return parts.join("+");
}
