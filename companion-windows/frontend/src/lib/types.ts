export type ControlId =
  | "Dial"
  | "Nav"
  | "Ok"
  | "Wheel"
  | "SideLeft"
  | "SideRight"
  | "K1"
  | "K2"
  | "K3"
  | "K4"
  | "K5"
  | "K6"
  | "K7"
  | "K8";

export type MappingLayer = "Layer0" | "Layer1Fn";

export type TriggerKind =
  | "Single"
  | "Double"
  | "Long"
  | "Ccw"
  | "Cw"
  | "Scroll"
  | "Hold"
  | "DualSideHold";

export type ActionCategory =
  | "Shortcut"
  | "Navigation"
  | "PromptMacro"
  | "System"
  | "Mouse"
  | "Disabled";

export type PttMode = "PushToTalk" | "SmartToggle" | "HandsFreeTap";
export type VoiceDeliveryMode = "LocalOffline" | "BuiltInDirect" | "ExternalHotkey";

export interface LocalAsrSettings {
  active_model_id: string;
  accelerator: "auto" | "gpu" | "cpu";
  language: string;
  use_china_mirror: boolean;
  enable_itn: boolean;
  auto_send_enter: boolean;
  prefer_vibe_mic: boolean;
  threads: number;
  preload_on_start: boolean;
}

export interface LocalModelStatus {
  id: string;
  name: string;
  family: string;
  quant: string;
  size_mb: number;
  languages: string;
  speed_hint: string;
  description: string;
  filename: string;
  recommended: boolean;
  downloaded: boolean;
  file_size_bytes: number;
  loaded: boolean;
  downloading: boolean;
  download_progress: number;
  downloaded_bytes: number;
  total_bytes: number;
}

export interface BuiltInAsrSettings {
  provider: string;
  endpoint: string;
  api_key: string;
  model: string;
  language: string;
  prompt: string;
  auto_send_enter: boolean;
  prefer_vibe_mic: boolean;
}

export interface HardwareAction {
  kind: number;
  a: number;
  b: number;
}

export interface KeyAction {
  label: string;
  category: ActionCategory;
  shortcut_display: string | null;
  prompt_macro_id: string | null;
  hardware_action: HardwareAction | null;
}

export interface ButtonMappingStore {
  global_bindings: Record<string, KeyAction>;
  profile_overrides: Record<string, Record<string, KeyAction>>;
}

export interface VoiceHotkeyWin {
  display: string;
  vk_code: number;
  ctrl: boolean;
  shift: boolean;
  alt: boolean;
  win: boolean;
  tap_to_toggle: boolean;
}

export interface PromptMacroWin {
  id: string;
  slot_wire_id: number | null;
  short_label: string;
  full_prompt: string;
  hardware_ascii_fallback: string;
  auto_send_enter: boolean;
}

export interface WinProfile {
  id: string;
  hardware_index: number;
  name: string;
  process_names: string[];
  bindings: Record<string, string>;
}

export interface AudioDspSettings {
  ptt_mode: PttMode;
  auto_stop_sec: number;
  mic_gain_db: number;
  soft_mute_ms: number;
  tail_hold_ms: number;
  release_declick_ms: number;
}

export interface FeedbackSettings {
  haptic_level: number;
  led_brightness: number;
  led_rms_breath: boolean;
}

export interface AppIntegrationWin {
  id: string;
  name: string;
  profile_id: string;
  description: string;
  process_names: string[];
  auto_switch_profile: boolean;
  auto_focus_composer: boolean;
  is_custom: boolean;
}

export interface WinSettings {
  active_profile_id: string;
  mirror_left_hand: boolean;
  meeting_mic_mode?: boolean;
  protect_default_mic: boolean;
  auto_switch_profile: boolean;
  launch_at_login: boolean;
  show_floating_hud: boolean;
  show_micro_toast: boolean;
  hud_position: "bottom" | "top";
  dark_mode: boolean;
  enable_diagnostics_log: boolean;
  completed_onboarding: boolean;
  launch_count: number;
  dismissed_discoveries: string[];
  voice_delivery_mode: VoiceDeliveryMode;
  local_asr: LocalAsrSettings;
  built_in_asr: BuiltInAsrSettings;
  experimental_focus_chord: boolean;
  voice_hotkey: VoiceHotkeyWin;
  macros: PromptMacroWin[];
  mapping_store: ButtonMappingStore;
  audio_dsp: AudioDspSettings;
  feedback: FeedbackSettings;
  app_integrations: AppIntegrationWin[];
}

export interface DeviceStatus {
  remote_fw: [number, number, number];
  dongle_fw: [number, number, number];
  battery_percent: number;
  is_charging: boolean;
  connection_mode: number;
  active_profile_index: number;
  mirror_left_hand: boolean;
  wireless_channel: number;
  rssi_dbm: number;
  is_hold_locked: boolean;
}

export interface MicDevice {
  id: string;
  name: string;
}

export interface ComputeDeviceInfo {
  name: string;
  description: string;
  kind: string;
  is_gpu: boolean;
  vram_mb: number;
}

export interface AppSnapshot {
  settings: WinSettings;
  profiles: WinProfile[];
  connected: boolean;
  status: DeviceStatus;
  active_exe: string;
  recent_exes: string[];
  voice_active: boolean;
  voice_arming: boolean;
  voice_transcribing: boolean;
  voice_hands_free: boolean;
  voice_state_byte: number;
  voice_bands: number[];
  last_transcript: string;
  last_asr_error: string | null;
  last_asr_latency_ms: number | null;
  local_models: LocalModelStatus[];
  local_loaded_model_id: string | null;
  local_engine_backend: string;
  local_loading: boolean;
  local_download_error: string | null;
  local_devices: ComputeDeviceInfo[];
  local_gpu_available: boolean;
  event_log: string[];
  toast_seq: number;
  toast_title: string;
  toast_detail: string;
  live_pressed_control: ControlId | null;
  live_press_seq: number;
  sync_status: string;
  sync_busy: boolean;
  available_mics: MicDevice[];
  default_mic_id: string | null;
  mic_guard_notice: string | null;
  mic_test_active: boolean;
  mic_live_rms: number;
  mic_peak_rms: number | null;
  mic_test_error: string | null;
}

export interface HudPayload {
  show_hud: boolean;
  show_toast: boolean;
  hud_position: "bottom" | "top";
  dark_mode: boolean;
  voice_active: boolean;
  voice_arming: boolean;
  voice_transcribing: boolean;
  voice_hands_free: boolean;
  voice_state_byte: number;
  voice_bands: number[];
  voice_level: number;
  last_transcript: string;
  toast_seq: number;
  toast_title: string;
  toast_detail: string;
  active_profile_name: string;
}

export type NavTab =
  | "overview"
  | "mapping"
  | "macros"
  | "voice"
  | "device"
  | "audio"
  | "apps"
  | "about";
