//! Shared application state + serializable frontend snapshot for Tauri 2 IPC & events.

use crate::mic_guard::MicDevice;
use crate::profiles::{
    built_in_profiles, AppIntegrationWin, ControlId, WinProfile, WinSettings,
};
use crate::protocol::DeviceStatus;
use serde::Serialize;
use std::collections::VecDeque;
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Instant;

pub static RUNNING: AtomicBool = AtomicBool::new(true);
pub static PROFILE_SYNC_IDX: AtomicU8 = AtomicU8::new(0xFF);
pub static FORCE_RECONNECT_HID: AtomicBool = AtomicBool::new(false);

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum HidCommand {
    RenewCompanionLease(bool),
    SetProfile(u8),
    SyncDsp,
    SyncFeedback,
    SetMeetingMic(bool),
    SyncMappings(String),
    SyncOfflineMacros,
    ReadHardwareAll(Option<String>),
    StartPairing,
}

#[derive(Debug, Clone, Serialize)]
pub struct LocalModelStatus {
    pub id: String,
    pub name: String,
    pub family: String,
    pub quant: String,
    pub size_mb: u64,
    pub languages: String,
    pub speed_hint: String,
    pub description: String,
    pub filename: String,
    pub recommended: bool,
    pub downloaded: bool,
    pub file_size_bytes: u64,
    pub loaded: bool,
    pub downloading: bool,
    pub download_progress: f32,
    pub downloaded_bytes: u64,
    pub total_bytes: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct ComputeDeviceInfo {
    pub name: String,
    pub description: String,
    pub kind: String,
    pub is_gpu: bool,
    pub vram_mb: u64,
}

#[derive(Debug, Clone, Serialize)]
pub struct AppSnapshot {
    pub settings: WinSettings,
    pub profiles: Vec<WinProfile>,
    pub connected: bool,
    pub status: DeviceStatus,
    pub active_exe: String,
    pub recent_exes: Vec<String>,
    pub voice_active: bool,
    pub voice_arming: bool,
    pub voice_transcribing: bool,
    pub voice_hands_free: bool,
    pub voice_state_byte: u8,
    pub voice_bands: [f32; 11],
    pub last_transcript: String,
    pub last_asr_error: Option<String>,
    pub last_asr_latency_ms: Option<u32>,
    pub local_models: Vec<LocalModelStatus>,
    pub local_loaded_model_id: Option<String>,
    pub local_engine_backend: String,
    pub local_loading: bool,
    pub local_download_error: Option<String>,
    pub local_devices: Vec<ComputeDeviceInfo>,
    pub local_gpu_available: bool,
    pub event_log: Vec<String>,
    pub toast_seq: u64,
    pub toast_title: String,
    pub toast_detail: String,
    pub live_pressed_control: Option<ControlId>,
    pub live_press_seq: u64,
    pub sync_status: String,
    pub sync_busy: bool,
    pub available_mics: Vec<MicDevice>,
    pub default_mic_id: Option<String>,
    pub mic_guard_notice: Option<String>,
    pub mic_test_active: bool,
    pub mic_live_rms: f32,
    pub mic_peak_rms: Option<f32>,
    pub mic_test_error: Option<String>,
}

#[derive(Debug, Clone, Serialize)]
pub struct HudPayload {
    pub show_hud: bool,
    pub show_toast: bool,
    pub hud_position: String,
    pub dark_mode: bool,
    pub voice_active: bool,
    pub voice_arming: bool,
    pub voice_transcribing: bool,
    pub voice_hands_free: bool,
    pub voice_state_byte: u8,
    pub voice_bands: [f32; 11],
    pub voice_level: f32,
    pub last_transcript: String,
    pub toast_seq: u64,
    pub toast_title: String,
    pub toast_detail: String,
    pub active_profile_name: String,
}

pub struct AppState {
    pub settings: WinSettings,
    pub profiles: Vec<WinProfile>,
    pub connected: bool,
    pub status: DeviceStatus,
    pub active_exe: String,
    pub recent_exes: Vec<String>,
    pub voice_active: bool,
    pub voice_arming: bool,
    pub voice_transcribing: bool,
    pub voice_hands_free: bool,
    pub voice_state_byte: u8,
    pub voice_bands: [f32; 11],
    pub last_transcript: String,
    pub last_asr_error: Option<String>,
    pub last_asr_latency_ms: Option<u32>,
    pub local_loaded_model_id: Option<String>,
    pub local_engine_backend: String,
    pub local_loading: bool,
    pub local_download_error: Option<String>,
    pub last_voice_packet: Option<Instant>,
    pub event_log: Vec<String>,
    pub toast_seq: u64,
    pub toast_title: String,
    pub toast_detail: String,
    pub hid_queue: VecDeque<HidCommand>,
    pub live_pressed_control: Option<ControlId>,
    pub live_press_seq: u64,
    pub live_press_time: Option<Instant>,
    pub sync_status: String,
    pub sync_busy: bool,
    pub available_mics: Vec<MicDevice>,
    pub default_mic_id: Option<String>,
    pub mic_guard_notice: Option<String>,
    pub mic_test_active: bool,
    pub mic_live_rms: f32,
    pub mic_peak_rms: Option<f32>,
    pub mic_test_error: Option<String>,
}

impl AppState {
    pub fn new() -> Self {
        let settings = WinSettings::load();
        let profiles = built_in_profiles();
        let mut st = Self {
            settings,
            profiles,
            connected: false,
            status: DeviceStatus {
                remote_fw: (1, 0, 0),
                dongle_fw: (1, 0, 0),
                battery_percent: 88,
                is_charging: false,
                connection_mode: 1,
                active_profile_index: 1,
                mirror_left_hand: false,
                wireless_channel: 6,
                rssi_dbm: -42,
                is_hold_locked: false,
            },
            active_exe: "explorer.exe".into(),
            recent_exes: Vec::new(),
            voice_active: false,
            voice_arming: false,
            voice_transcribing: false,
            voice_hands_free: false,
            voice_state_byte: 0,
            voice_bands: [0.18; 11],
            last_transcript: String::new(),
            last_asr_error: None,
            last_asr_latency_ms: None,
            local_loaded_model_id: None,
            local_engine_backend: "ggml CPU (transcribe.cpp)".into(),
            local_loading: false,
            local_download_error: None,
            last_voice_packet: None,
            event_log: Vec::new(),
            toast_seq: 0,
            toast_title: String::new(),
            toast_detail: String::new(),
            hid_queue: VecDeque::new(),
            live_pressed_control: None,
            live_press_seq: 0,
            live_press_time: None,
            sync_status: "就绪 · 未检测到实机（离线可自由编辑与预览）".into(),
            sync_busy: false,
            available_mics: Vec::new(),
            default_mic_id: None,
            mic_guard_notice: None,
            mic_test_active: false,
            mic_live_rms: 0.0,
            mic_peak_rms: None,
            mic_test_error: None,
        };
        st.push_log("Vibe Remote Companion v2.0.0 已启动，监听 2.4G 接收器 / Type-C Vendor HID 设备…");
        st
    }

    pub fn snapshot(&self) -> AppSnapshot {
        AppSnapshot {
            settings: self.settings.clone(),
            profiles: self.profiles.clone(),
            connected: self.connected,
            status: self.status,
            active_exe: self.active_exe.clone(),
            recent_exes: self.recent_exes.clone(),
            voice_active: self.voice_active,
            voice_arming: self.voice_arming,
            voice_transcribing: self.voice_transcribing,
            voice_hands_free: self.voice_hands_free,
            voice_state_byte: self.voice_state_byte,
            voice_bands: self.voice_bands,
            last_transcript: self.last_transcript.clone(),
            last_asr_error: self.last_asr_error.clone(),
            last_asr_latency_ms: self.last_asr_latency_ms,
            local_models: crate::local_asr::collect_model_statuses(self.local_loaded_model_id.as_deref()),
            local_loaded_model_id: self.local_loaded_model_id.clone(),
            local_engine_backend: self.local_engine_backend.clone(),
            local_loading: self.local_loading,
            local_download_error: self.local_download_error.clone(),
            local_devices: crate::local_asr::list_compute_devices(),
            local_gpu_available: crate::local_asr::is_gpu_available(),
            event_log: self.event_log.clone(),
            toast_seq: self.toast_seq,
            toast_title: self.toast_title.clone(),
            toast_detail: self.toast_detail.clone(),
            live_pressed_control: self.live_pressed_control,
            live_press_seq: self.live_press_seq,
            sync_status: self.sync_status.clone(),
            sync_busy: self.sync_busy,
            available_mics: self.available_mics.clone(),
            default_mic_id: self.default_mic_id.clone(),
            mic_guard_notice: self.mic_guard_notice.clone(),
            mic_test_active: self.mic_test_active,
            mic_live_rms: self.mic_live_rms,
            mic_peak_rms: self.mic_peak_rms,
            mic_test_error: self.mic_test_error.clone(),
        }
    }

    pub fn hud_payload(&self) -> HudPayload {
        let avg = self.voice_bands.iter().copied().sum::<f32>() / 11.0;
        let active_name = self
            .profiles
            .iter()
            .find(|p| p.id == self.settings.active_profile_id)
            .map(|p| p.name.clone())
            .unwrap_or_else(|| "全局默认".into());
        HudPayload {
            show_hud: self.settings.show_floating_hud,
            show_toast: self.settings.show_micro_toast,
            hud_position: self.settings.hud_position.clone(),
            dark_mode: self.settings.dark_mode,
            voice_active: self.voice_active,
            voice_arming: self.voice_arming,
            voice_transcribing: self.voice_transcribing,
            voice_hands_free: self.voice_hands_free,
            voice_state_byte: self.voice_state_byte,
            voice_bands: self.voice_bands,
            voice_level: avg.clamp(0.0, 1.0),
            last_transcript: self.last_transcript.clone(),
            toast_seq: self.toast_seq,
            toast_title: self.toast_title.clone(),
            toast_detail: self.toast_detail.clone(),
            active_profile_name: active_name,
        }
    }

    pub fn enqueue_hid(&mut self, cmd: HidCommand) {
        if self.hid_queue.len() >= 32 {
            self.hid_queue.pop_front();
        }
        self.hid_queue.push_back(cmd);
    }

    pub fn pulse_control(&mut self, ctrl: ControlId, active: bool) {
        if active {
            self.live_pressed_control = Some(ctrl);
            self.live_press_seq = self.live_press_seq.wrapping_add(1);
            self.live_press_time = Some(Instant::now());
        } else if self.live_pressed_control == Some(ctrl) {
            self.live_pressed_control = None;
        }
    }

    pub fn record_recent_exe(&mut self, exe: &str) {
        let trimmed = exe.trim();
        if trimmed.is_empty() {
            return;
        }
        self.recent_exes.retain(|x| !x.eq_ignore_ascii_case(trimmed));
        self.recent_exes.insert(0, trimmed.to_string());
        if self.recent_exes.len() > 8 {
            self.recent_exes.truncate(8);
        }
    }

    pub fn trigger_toast(&mut self, title: impl Into<String>, detail: impl Into<String>) {
        self.toast_title = title.into();
        self.toast_detail = detail.into();
        self.toast_seq = self.toast_seq.wrapping_add(1);
    }

    pub fn push_log(&mut self, msg: impl Into<String>) {
        if !self.settings.enable_diagnostics_log {
            return;
        }
        self.event_log.push(msg.into());
        if self.event_log.len() > 140 {
            let excess = self.event_log.len() - 140;
            self.event_log.drain(0..excess);
        }
    }

    pub fn profile_hw_index(&self, profile_id: &str) -> u8 {
        self.profiles
            .iter()
            .find(|p| p.id == profile_id)
            .map(|p| p.hardware_index)
            .unwrap_or(0)
    }

    pub fn match_integration_for_process(&self, exe_name: &str) -> Option<&AppIntegrationWin> {
        let lower = exe_name.to_ascii_lowercase();
        self.settings.app_integrations.iter().find(|app| {
            app.process_names
                .iter()
                .any(|p| p.trim().eq_ignore_ascii_case(&lower))
        })
    }

    pub fn select_profile_by_id(&mut self, id: &str, source: &str) {
        if let Some((pid, hw_idx, name)) = self
            .profiles
            .iter()
            .find(|p| p.id == id)
            .map(|p| (p.id.clone(), p.hardware_index, p.name.clone()))
        {
            if self.settings.active_profile_id != pid {
                self.settings.active_profile_id = pid;
                PROFILE_SYNC_IDX.store(hw_idx, Ordering::Release);
                self.enqueue_hid(HidCommand::SetProfile(hw_idx));
                self.settings.save();
                self.push_log(format!("[{}] 切换 Profile → {}", source, name));
                if self.settings.show_micro_toast {
                    self.trigger_toast(format!("Profile · {}", name), format!("由 {} 切换", source));
                }
            }
        }
    }
}

pub type SharedState = Arc<Mutex<AppState>>;
