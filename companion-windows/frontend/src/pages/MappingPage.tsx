import { useEffect, useMemo, useState } from "react";
import { AnimatePresence, motion } from "motion/react";
import {
  Download,
  FlipHorizontal2,
  Keyboard,
  RotateCcw,
  Search,
  Sparkles,
  Upload,
  X,
} from "lucide-react";
import {
  ActionButton,
  PageHeader,
  SegmentedControl,
  StatusPill,
} from "@/components/Primitives";
import { RemoteHardwareSvg } from "@/components/RemoteHardwareSvg";
import {
  browserKeyToShortcutString,
  COMMON_ACTION_PRESETS,
  CONTROL_META,
  LEFT_COLUMN_CONTROLS,
  RIGHT_COLUMN_CONTROLS,
  resolveAction,
  shortActionBadge,
  TRIGGER_LABEL,
} from "@/lib/hardwareMeta";
import { api } from "@/lib/tauri";
import type {
  AppSnapshot,
  ControlId,
  KeyAction,
  MappingLayer,
  TriggerKind,
} from "@/lib/types";

export function MappingPage({
  snap,
  onSnapshot,
}: {
  snap: AppSnapshot;
  onSnapshot: (s: AppSnapshot) => void;
}) {
  const [profileId, setProfileId] = useState(snap.settings.active_profile_id);
  const [layer, setLayer] = useState<MappingLayer>("Layer0");
  const [selectedControl, setSelectedControl] = useState<ControlId | null>(null);
  const [activeTrigger, setActiveTrigger] = useState<TriggerKind>("Single");
  const [hoveredControl, setHoveredControl] = useState<ControlId | null>(null);
  const [recordingShortcut, setRecordingShortcut] = useState(false);
  const [presetSearch, setPresetSearch] = useState("");
  const [customLabel, setCustomLabel] = useState("");

  useEffect(() => {
    if (snap.live_pressed_control) {
      setSelectedControl(snap.live_pressed_control);
      const trigs = CONTROL_META[snap.live_pressed_control].triggers;
      if (!trigs.includes(activeTrigger)) {
        setActiveTrigger(trigs[0]);
      }
    }
  }, [snap.live_press_seq, snap.live_pressed_control]);

  useEffect(() => {
    if (!recordingShortcut || !selectedControl) return;
    const onKey = async (e: KeyboardEvent) => {
      e.preventDefault();
      e.stopPropagation();
      const sc = browserKeyToShortcutString(e);
      if (!sc) return;
      setRecordingShortcut(false);
      const nextAction: KeyAction = {
        label: customLabel.trim() || sc,
        category: "Shortcut",
        shortcut_display: sc,
        prompt_macro_id: null,
        hardware_action: null,
      };
      onSnapshot(
        await api.setMappingAction({
          profileId,
          layer,
          control: selectedControl,
          trigger: activeTrigger,
          action: nextAction,
        }),
      );
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [recordingShortcut, selectedControl, activeTrigger, profileId, layer, customLabel, onSnapshot]);

  const overriddenSet = useMemo(() => {
    const s = new Set<ControlId>();
    if (profileId === "global") return s;
    for (const ctrl of Object.keys(CONTROL_META) as ControlId[]) {
      for (const trig of CONTROL_META[ctrl].triggers) {
        if (
          resolveAction(
            snap.settings.mapping_store,
            profileId,
            layer,
            ctrl,
            trig,
            snap.settings.mirror_left_hand,
          ).overridden
        ) {
          s.add(ctrl);
          break;
        }
      }
    }
    return s;
  }, [snap.settings.mapping_store, profileId, layer, snap.settings.mirror_left_hand]);

  const openControl = (ctrl: ControlId, preferredTrigger?: TriggerKind) => {
    setSelectedControl(ctrl);
    setRecordingShortcut(false);
    setPresetSearch("");
    setCustomLabel("");
    const trigs = CONTROL_META[ctrl].triggers;
    setActiveTrigger(preferredTrigger && trigs.includes(preferredTrigger) ? preferredTrigger : trigs[0]);
  };

  const filteredPresets = useMemo(() => {
    const q = presetSearch.trim().toLowerCase();
    if (!q) return COMMON_ACTION_PRESETS;
    return COMMON_ACTION_PRESETS.filter(
      (a) =>
        a.label.toLowerCase().includes(q) ||
        (a.shortcut_display && a.shortcut_display.toLowerCase().includes(q)),
    );
  }, [presetSearch]);

  const selectedResolved = selectedControl
    ? resolveAction(
        snap.settings.mapping_store,
        profileId,
        layer,
        selectedControl,
        activeTrigger,
        snap.settings.mirror_left_hand,
      )
    : null;

  const renderControlCard = (ctrl: ControlId) => {
    const meta = CONTROL_META[ctrl];
    const isSelected = selectedControl === ctrl;
    const isHovered = hoveredControl === ctrl;
    const isLive = snap.live_pressed_control === ctrl;
    const isOverridden = overriddenSet.has(ctrl);

    return (
      <div
        key={ctrl}
        onMouseEnter={() => setHoveredControl(ctrl)}
        onMouseLeave={() => setHoveredControl(null)}
        onClick={() => openControl(ctrl)}
        className="tactile rounded-xl border px-3 py-2 cursor-pointer"
        style={{
          background: isLive
            ? "var(--accent-soft)"
            : isSelected
              ? "var(--sky-soft)"
              : isHovered
                ? "var(--bg-surface-hover)"
                : "var(--bg-surface)",
          borderColor: isLive
            ? "var(--accent)"
            : isSelected
              ? "var(--sky)"
              : isOverridden
                ? "rgba(245, 158, 11, 0.45)"
                : "var(--border-subtle)",
        }}
      >
        <div className="flex items-center justify-between gap-2 mb-1.5">
          <div className="flex items-center gap-1.5 min-w-0">
            <span
              className="text-[10.5px] font-mono font-bold px-1.5 py-0.5 rounded-md"
              style={{
                background: isOverridden ? "var(--amber-soft)" : "var(--bg-surface-2)",
                color: isOverridden ? "var(--amber)" : "var(--ink-secondary)",
              }}
            >
              {meta.tag}
            </span>
            <span className="text-[12px] font-medium truncate" style={{ color: "var(--ink-primary)" }}>
              {meta.name}
            </span>
          </div>
          {isOverridden && (
            <span className="w-1.5 h-1.5 rounded-full shrink-0" style={{ background: "var(--amber)" }} />
          )}
        </div>

        <div className="flex flex-wrap gap-1">
          {meta.triggers.map((trig) => {
            const { action, overridden } = resolveAction(
              snap.settings.mapping_store,
              profileId,
              layer,
              ctrl,
              trig,
              snap.settings.mirror_left_hand,
            );
            return (
              <button
                key={trig}
                type="button"
                onClick={(e) => {
                  e.stopPropagation();
                  openControl(ctrl, trig);
                }}
                className="inline-flex items-center gap-1 px-1.5 py-0.5 rounded-md text-[10.5px] border cursor-pointer"
                style={{
                  background: overridden ? "var(--amber-soft)" : "var(--bg-surface-2)",
                  borderColor: overridden ? "rgba(245, 158, 11, 0.35)" : "transparent",
                  color: overridden ? "var(--amber)" : "var(--ink-secondary)",
                }}
              >
                <span className="opacity-70">{TRIGGER_LABEL[trig]}</span>
                <span className="font-mono font-semibold" style={{ color: "var(--ink-primary)" }}>
                  {shortActionBadge(action)}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    );
  };

  return (
    <div className="space-y-4">
      <PageHeader
        title="按键映射画布"
        subtitle="点击画布上的实体按键或直接按下遥控器真机按键即可高亮定位；橙色角标表示当前应用覆写项"
        actions={
          <>
            <ActionButton
              size="sm"
              variant="secondary"
              disabled={snap.sync_busy}
              onClick={async () => onSnapshot(await api.readHardwareAll(profileId))}
            >
              <Download className="w-3.5 h-3.5" />
              从硬件回读
            </ActionButton>
            <ActionButton
              size="sm"
              variant="primary"
              disabled={snap.sync_busy}
              onClick={async () => onSnapshot(await api.syncMappingsToHardware(profileId))}
            >
              <Upload className="w-3.5 h-3.5" />
              写入硬件 NVS
            </ActionButton>
          </>
        }
      />

      <div className="surface-card rounded-2xl px-4 py-3 flex flex-wrap items-center justify-between gap-3">
        <div className="flex flex-wrap items-center gap-2.5">
          <select
            value={profileId}
            onChange={(e) => setProfileId(e.target.value)}
            className="h-9 px-3 rounded-xl border text-[12.5px] font-medium outline-none cursor-pointer"
            style={{
              background: "var(--bg-surface-2)",
              borderColor: "var(--border-strong)",
              color: "var(--ink-primary)",
            }}
          >
            {snap.profiles.map((p) => (
              <option key={p.id} value={p.id}>
                Profile · {p.name}
              </option>
            ))}
          </select>

          <SegmentedControl
            layoutId="mapping-layer-seg"
            value={layer}
            onChange={setLayer}
            options={[
              { value: "Layer0", label: "Layer 0 · 主力层" },
              { value: "Layer1Fn", label: "Layer 1 · 按住 Fn" },
            ]}
          />

          <ActionButton
            size="sm"
            variant={snap.settings.mirror_left_hand ? "primary" : "secondary"}
            onClick={async () =>
              onSnapshot(await api.setMirrorLeftHand(!snap.settings.mirror_left_hand))
            }
          >
            <FlipHorizontal2 className="w-3.5 h-3.5" />
            {snap.settings.mirror_left_hand ? "左手镜像已开启" : "右手标准"}
          </ActionButton>
        </div>

        <div className="flex items-center gap-2">
          <StatusPill tone={snap.sync_busy ? "sky" : "neutral"}>
            {snap.sync_status}
          </StatusPill>
          <ActionButton
            size="sm"
            variant="ghost"
            onClick={async () => onSnapshot(await api.resetMappingProfile(profileId))}
          >
            <RotateCcw className="w-3.5 h-3.5" />
            恢复默认
          </ActionButton>
        </div>
      </div>

      <div className="grid grid-cols-[1fr_250px_1fr] gap-4 items-center">
        <div className="space-y-2">{LEFT_COLUMN_CONTROLS.map(renderControlCard)}</div>

        <div className="flex flex-col items-center justify-center py-2">
          <RemoteHardwareSvg
            selectedControl={selectedControl}
            hoveredControl={hoveredControl}
            livePressedControl={snap.live_pressed_control}
            mirrorLeftHand={snap.settings.mirror_left_hand}
            overriddenControls={overriddenSet}
            ledActive={snap.connected || snap.voice_active}
            ledHandsFree={snap.voice_hands_free}
            onSelect={(c) => openControl(c)}
            onHover={setHoveredControl}
          />
          <div className="mt-2 flex items-center gap-3 text-[11px]" style={{ color: "var(--ink-muted)" }}>
            <span className="flex items-center gap-1">
              <span className="w-2 h-2 rounded-full" style={{ background: "var(--amber)" }} />
              应用覆写
            </span>
            <span className="flex items-center gap-1">
              <span className="w-2 h-2 rounded-full" style={{ background: "var(--sky)" }} />
              正在编辑
            </span>
            <span className="flex items-center gap-1">
              <span className="w-2 h-2 rounded-full" style={{ background: "var(--accent-bright)" }} />
              实体按下
            </span>
          </div>
        </div>

        <div className="space-y-2">{RIGHT_COLUMN_CONTROLS.map(renderControlCard)}</div>
      </div>

      <AnimatePresence>
        {selectedControl && selectedResolved && (
          <>
            <motion.div
              initial={{ opacity: 0 }}
              animate={{ opacity: 1 }}
              exit={{ opacity: 0 }}
              transition={{ duration: 0.16 }}
              className="fixed inset-0 z-40"
              style={{ background: "rgba(0, 0, 0, 0.36)" }}
              onClick={() => {
                setRecordingShortcut(false);
                setSelectedControl(null);
              }}
            />
            <motion.aside
              initial={{ x: "100%" }}
              animate={{ x: 0 }}
              exit={{ x: "100%" }}
              transition={{ duration: 0.26, ease: [0.32, 0.72, 0, 1] }}
              className="fixed top-9 right-0 bottom-0 w-[390px] z-50 border-l flex flex-col"
              style={{
                background: "var(--bg-surface)",
                borderColor: "var(--border-strong)",
                boxShadow: "var(--shadow-float)",
              }}
            >
              <div
                className="px-5 py-4 border-b flex items-center justify-between"
                style={{ borderColor: "var(--border-subtle)" }}
              >
                <div>
                  <div className="flex items-center gap-2">
                    <span className="kbd-cap">{CONTROL_META[selectedControl].tag}</span>
                    <h3 className="text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                      {CONTROL_META[selectedControl].name}
                    </h3>
                  </div>
                  <p className="text-[11.5px] mt-1" style={{ color: "var(--ink-muted)" }}>
                    {layer === "Layer0" ? "Layer 0 主力层" : "Layer 1 按住 Fn 层"} ·{" "}
                    {snap.profiles.find((p) => p.id === profileId)?.name}
                  </p>
                </div>
                <button
                  type="button"
                  onClick={() => {
                    setRecordingShortcut(false);
                    setSelectedControl(null);
                  }}
                  className="tactile w-8 h-8 rounded-xl flex items-center justify-center cursor-pointer"
                  style={{ background: "var(--bg-surface-2)", color: "var(--ink-muted)" }}
                >
                  <X className="w-4 h-4" />
                </button>
              </div>

              <div className="flex-1 overflow-y-auto p-5 space-y-5">
                <div>
                  <div className="text-[11.5px] font-medium mb-2" style={{ color: "var(--ink-muted)" }}>
                    选择触发手势
                  </div>
                  <div className="flex flex-wrap gap-1.5">
                    {CONTROL_META[selectedControl].triggers.map((trig) => {
                      const act = trig === activeTrigger;
                      return (
                        <button
                          key={trig}
                          type="button"
                          onClick={() => {
                            setActiveTrigger(trig);
                            setRecordingShortcut(false);
                          }}
                          className="tactile px-3 py-1.5 rounded-xl border text-[12px] font-medium cursor-pointer"
                          style={{
                            background: act ? "var(--sky-soft)" : "var(--bg-surface-2)",
                            borderColor: act ? "var(--sky)" : "var(--border-subtle)",
                            color: act ? "var(--sky)" : "var(--ink-secondary)",
                          }}
                        >
                          {TRIGGER_LABEL[trig]}
                        </button>
                      );
                    })}
                  </div>
                </div>

                <div
                  className="rounded-2xl p-4 border space-y-3"
                  style={{
                    background: "var(--bg-canvas)",
                    borderColor: recordingShortcut ? "var(--accent)" : "var(--border-subtle)",
                  }}
                >
                  <div className="flex items-center justify-between">
                    <span className="text-[11.5px] font-medium" style={{ color: "var(--ink-muted)" }}>
                      当前绑定动作
                    </span>
                    {selectedResolved.overridden && (
                      <StatusPill tone="amber">应用独立覆写</StatusPill>
                    )}
                  </div>
                  <div className="flex items-center justify-between gap-2">
                    <div className="text-[15px] font-semibold" style={{ color: "var(--ink-primary)" }}>
                      {selectedResolved.action.label}
                    </div>
                    {selectedResolved.action.shortcut_display && (
                      <span className="kbd-cap">{selectedResolved.action.shortcut_display}</span>
                    )}
                  </div>

                  <input
                    value={customLabel}
                    onChange={(e) => setCustomLabel(e.target.value)}
                    placeholder="可选：为录制快捷键起个中文名（如 切 Plan 模式）"
                    className="w-full h-9 px-3 rounded-xl border text-[12px] outline-none"
                    style={{
                      background: "var(--bg-surface)",
                      borderColor: "var(--border-subtle)",
                      color: "var(--ink-primary)",
                    }}
                  />

                  <div className="flex items-center gap-2">
                    <ActionButton
                      variant={recordingShortcut ? "primary" : "secondary"}
                      className="flex-1"
                      onClick={() => setRecordingShortcut((v) => !v)}
                    >
                      <Keyboard className="w-3.5 h-3.5" />
                      {recordingShortcut ? "请直接按下组合键…" : "录制键盘快捷键"}
                    </ActionButton>
                    <ActionButton
                      variant="ghost"
                      onClick={async () =>
                        onSnapshot(
                          await api.resetMappingSingle({
                            profileId,
                            layer,
                            control: selectedControl,
                            trigger: activeTrigger,
                          }),
                        )
                      }
                    >
                      <RotateCcw className="w-3.5 h-3.5" />
                      重置
                    </ActionButton>
                  </div>
                </div>

                <div>
                  <div className="text-[11.5px] font-medium mb-2 flex items-center gap-1.5" style={{ color: "var(--ink-muted)" }}>
                    <Sparkles className="w-3.5 h-3.5" style={{ color: "var(--accent-bright)" }} />
                    绑定常用语 Prompt 宏
                  </div>
                  <div className="grid grid-cols-2 gap-1.5">
                    {snap.settings.macros.map((m) => (
                      <button
                        key={m.id}
                        type="button"
                        onClick={async () =>
                          onSnapshot(
                            await api.setMappingAction({
                              profileId,
                              layer,
                              control: selectedControl,
                              trigger: activeTrigger,
                              action: {
                                label: `宏: ${m.short_label}`,
                                category: "PromptMacro",
                                shortcut_display: null,
                                prompt_macro_id: m.id,
                                hardware_action:
                                  m.slot_wire_id !== null
                                    ? { kind: 3, a: m.slot_wire_id, b: 0 }
                                    : null,
                              },
                            }),
                          )
                        }
                        className="tactile px-2.5 py-2 rounded-xl border text-left text-[12px] cursor-pointer"
                        style={{
                          background: "var(--bg-surface-2)",
                          borderColor: "var(--border-subtle)",
                          color: "var(--ink-primary)",
                        }}
                      >
                        <div className="font-medium truncate">{m.short_label}</div>
                        <div className="text-[10.5px] truncate mt-0.5" style={{ color: "var(--ink-muted)" }}>
                          {m.hardware_ascii_fallback || "伴侣剪贴板上屏"}
                        </div>
                      </button>
                    ))}
                  </div>
                </div>

                <div>
                  <div className="text-[11.5px] font-medium mb-2" style={{ color: "var(--ink-muted)" }}>
                    常用系统快捷键与动作库
                  </div>
                  <div
                    className="flex items-center gap-2 px-3 h-9 rounded-xl border mb-2"
                    style={{
                      background: "var(--bg-canvas)",
                      borderColor: "var(--border-subtle)",
                    }}
                  >
                    <Search className="w-3.5 h-3.5" style={{ color: "var(--ink-muted)" }} />
                    <input
                      value={presetSearch}
                      onChange={(e) => setPresetSearch(e.target.value)}
                      placeholder="筛选动作，如 Ctrl+K、音量、截图…"
                      className="flex-1 bg-transparent text-[12px] outline-none"
                      style={{ color: "var(--ink-primary)" }}
                    />
                  </div>
                  <div className="space-y-1 max-h-[240px] overflow-y-auto pr-1">
                    {filteredPresets.map((preset) => (
                      <button
                        key={preset.label}
                        type="button"
                        onClick={async () =>
                          onSnapshot(
                            await api.setMappingAction({
                              profileId,
                              layer,
                              control: selectedControl,
                              trigger: activeTrigger,
                              action: preset,
                            }),
                          )
                        }
                        className="tactile w-full flex items-center justify-between px-3 py-2 rounded-xl border text-left cursor-pointer"
                        style={{
                          background: "var(--bg-surface-2)",
                          borderColor: "transparent",
                        }}
                      >
                        <span className="text-[12.5px] font-medium" style={{ color: "var(--ink-primary)" }}>
                          {preset.label}
                        </span>
                        {preset.shortcut_display && (
                          <span className="kbd-cap">{preset.shortcut_display}</span>
                        )}
                      </button>
                    ))}
                  </div>
                </div>
              </div>
            </motion.aside>
          </>
        )}
      </AnimatePresence>
    </div>
  );
}
