import { invoke } from "@tauri-apps/api/core";
import { listen, type UnlistenFn } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import type {
  AppIntegrationWin,
  AppSnapshot,
  AudioDspSettings,
  BuiltInAsrSettings,
  ControlId,
  FeedbackSettings,
  HudPayload,
  KeyAction,
  LocalAsrSettings,
  MappingLayer,
  PromptMacroWin,
  TriggerKind,
  VoiceDeliveryMode,
  VoiceHotkeyWin,
} from "./types";

export const isTauriEnv = () =>
  typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

export const api = {
  getState: () => invoke<AppSnapshot>("get_state"),
  getHudState: () => invoke<HudPayload>("get_hud_state"),
  getVoicePresets: () => invoke<VoiceHotkeyWin[]>("get_voice_presets"),
  setOverlayPassThrough: (ignore: boolean) =>
    invoke<void>("set_overlay_pass_through", { ignore }),
  hideOverlayWindow: () => invoke<void>("hide_overlay_window"),

  updateGeneralSettings: (patch: {
    dark_mode?: boolean;
    show_floating_hud?: boolean;
    show_micro_toast?: boolean;
    hud_position?: "bottom" | "top";
    auto_switch_profile?: boolean;
    launch_at_login?: boolean;
    protect_default_mic?: boolean;
    enable_diagnostics_log?: boolean;
    completed_onboarding?: boolean;
    experimental_focus_chord?: boolean;
  }) => invoke<AppSnapshot>("update_general_settings", patch),

  dismissDiscovery: (key: string) =>
    invoke<AppSnapshot>("dismiss_discovery", { key }),

  selectProfile: (profileId: string, source?: string) =>
    invoke<AppSnapshot>("select_profile", { profileId, source }),

  setMirrorLeftHand: (mirror: boolean) =>
    invoke<AppSnapshot>("set_mirror_left_hand", { mirror }),

  setMeetingMicMode: (enabled: boolean) =>
    invoke<AppSnapshot>("set_meeting_mic_mode", { enabled }),

  updateAudioDsp: (dsp: AudioDspSettings) =>
    invoke<AppSnapshot>("update_audio_dsp", { dsp }),

  updateFeedback: (feedback: FeedbackSettings) =>
    invoke<AppSnapshot>("update_feedback", { feedback }),

  updateVoiceHotkey: (hotkey: VoiceHotkeyWin) =>
    invoke<AppSnapshot>("update_voice_hotkey", { hotkey }),

  updateVoiceDelivery: (
    mode: VoiceDeliveryMode,
    asr?: BuiltInAsrSettings,
    localAsr?: LocalAsrSettings,
  ) =>
    invoke<AppSnapshot>("update_voice_delivery", {
      mode,
      asr: asr ?? null,
      localAsr: localAsr ?? null,
    }),

  downloadLocalModel: (modelId: string, useChinaMirror: boolean) =>
    invoke<AppSnapshot>("download_local_model", { modelId, useChinaMirror }),

  cancelLocalModelDownload: (modelId: string) =>
    invoke<AppSnapshot>("cancel_local_model_download", { modelId }),

  loadLocalModel: (modelId: string) =>
    invoke<AppSnapshot>("load_local_model", { modelId }),

  unloadLocalModel: () => invoke<AppSnapshot>("unload_local_model"),

  deleteLocalModel: (modelId: string) =>
    invoke<AppSnapshot>("delete_local_model", { modelId }),

  emitVirtualHotkeyDelayed: (hotkey: VoiceHotkeyWin, delayMs = 3000) =>
    invoke<void>("emit_virtual_hotkey_delayed", { hotkey, delayMs }),

  toggleDirectVoiceTest: (pasteResult = false) =>
    invoke<void>("toggle_direct_voice_test", { pasteResult }),

  cancelDirectVoice: () => invoke<void>("cancel_direct_voice"),

  testVoiceHotkey: () => invoke<void>("test_voice_hotkey"),

  previewVoiceHud: (handsFree = false) =>
    invoke<void>("preview_voice_hud", { handsFree }),

  previewToast: (title: string, detail: string) =>
    invoke<void>("preview_toast", { title, detail }),

  setMappingAction: (args: {
    profileId: string;
    layer: MappingLayer;
    control: ControlId;
    trigger: TriggerKind;
    action: KeyAction;
  }) => invoke<AppSnapshot>("set_mapping_action", args),

  resetMappingSingle: (args: {
    profileId: string;
    layer: MappingLayer;
    control: ControlId;
    trigger: TriggerKind;
  }) => invoke<AppSnapshot>("reset_mapping_single", args),

  resetMappingProfile: (profileId: string) =>
    invoke<AppSnapshot>("reset_mapping_profile", { profileId }),

  syncMappingsToHardware: (profileId: string) =>
    invoke<AppSnapshot>("sync_mappings_to_hardware", { profileId }),

  readHardwareAll: (profileId?: string) =>
    invoke<AppSnapshot>("read_hardware_all", { profileId: profileId ?? null }),

  startPairing: () => invoke<AppSnapshot>("start_pairing"),

  saveMacros: (macros: PromptMacroWin[], syncHw: boolean) =>
    invoke<AppSnapshot>("save_macros", { macros, syncHw }),

  triggerMacroById: (macroId: string) =>
    invoke<void>("trigger_macro_by_id", { macroId }),

  saveAppIntegrations: (integrations: AppIntegrationWin[]) =>
    invoke<AppSnapshot>("save_app_integrations", { integrations }),

  refreshMics: () => invoke<AppSnapshot>("refresh_mics"),
  startMicTest: () => invoke<void>("start_mic_test"),
  simulateControlPress: (control: ControlId) =>
    invoke<void>("simulate_control_press", { control }),
  clearLogs: () => invoke<AppSnapshot>("clear_logs"),
};

export function listenState(cb: (snap: AppSnapshot) => void): Promise<UnlistenFn> {
  return listen<AppSnapshot>("vibe://state", (e) => cb(e.payload));
}

export function listenHud(cb: (hud: HudPayload) => void): Promise<UnlistenFn> {
  return listen<HudPayload>("vibe://hud", (e) => cb(e.payload));
}

export const winControls = {
  minimize: () => getCurrentWindow().minimize(),
  toggleMaximize: () => getCurrentWindow().toggleMaximize(),
  hideToTray: () => getCurrentWindow().hide(),
  startDragging: () => getCurrentWindow().startDragging(),
  isMaximized: () => getCurrentWindow().isMaximized(),
};
