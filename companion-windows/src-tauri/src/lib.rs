//! Tauri 2 application bridge: IPC commands, real-time state/HUD event streaming,
//! native system tray, and multi-monitor non-activating overlay window management.

pub mod local_asr;
pub mod mic_guard;
pub mod profiles;
pub mod protocol;
pub mod state;
pub mod voice_engine;
#[cfg(windows)]
pub mod win_app;

use profiles::{
    AppIntegrationWin, AudioDspSettings, BuiltInAsrSettings, ControlId, FeedbackSettings,
    KeyAction, LocalAsrSettings, MappingLayer, PromptMacroWin, TriggerKind, VoiceDeliveryMode,
    VoiceHotkeyWin,
};
use state::{AppSnapshot, HidCommand, HudPayload, SharedState, RUNNING};
use std::sync::atomic::Ordering;
use std::sync::Arc;
use std::time::Duration;
use tauri::menu::{CheckMenuItem, Menu, MenuItem, PredefinedMenuItem, Submenu};
use tauri::tray::{MouseButton, MouseButtonState, TrayIconBuilder, TrayIconEvent};
use tauri::{AppHandle, Emitter, Manager, PhysicalPosition, PhysicalSize, State, WebviewUrl, WebviewWindowBuilder};

pub struct ManagedState(pub SharedState);

const HUD_WIN_WIDTH_LOGICAL: f64 = 460.0;
const HUD_WIN_HEIGHT_LOGICAL: f64 = 160.0;

fn emit_updates(app: &AppHandle, shared: &SharedState) {
    let (snap, hud) = {
        let st = shared.lock().unwrap();
        (st.snapshot(), st.hud_payload())
    };
    let _ = app.emit("vibe://state", &snap);
    let _ = app.emit("vibe://hud", &hud);
    sync_overlay_window(app, &hud);
}

fn sync_overlay_window(app: &AppHandle, hud: &HudPayload) {
    let Some(win) = app.get_webview_window("voice-hud") else {
        return;
    };
    let need_visible = (hud.show_hud && (hud.voice_active || hud.voice_transcribing))
        || (hud.show_toast && !hud.toast_title.is_empty());
    if !need_visible {
        return;
    }
    position_overlay_on_cursor_monitor(&win, &hud.hud_position);
    #[cfg(windows)]
    if let Ok(hwnd) = win.hwnd() {
        win_app::force_overlay_topmost(hwnd.0 as isize, true);
    }
    #[cfg(not(windows))]
    {
        let _ = win.show();
    }
}

fn position_overlay_on_cursor_monitor(win: &tauri::WebviewWindow, position: &str) {
    let scale = win.scale_factor().unwrap_or(1.0);
    let w_px = (HUD_WIN_WIDTH_LOGICAL * scale).round() as i32;
    let h_px = (HUD_WIN_HEIGHT_LOGICAL * scale).round() as i32;
    let _ = win.set_size(PhysicalSize::new(w_px as u32, h_px as u32));

    #[cfg(windows)]
    let (left, top, right, bottom) = win_app::cursor_monitor_work_area();
    #[cfg(not(windows))]
    let (left, top, right, bottom) = (0i32, 0i32, 1920i32, 1040i32);

    let x = left + ((right - left) - w_px) / 2;
    let margin = (18.0 * scale).round() as i32;
    let y = if position == "top" {
        top + margin
    } else {
        bottom - h_px - margin
    };
    let _ = win.set_position(PhysicalPosition::new(x, y));
}

fn ensure_overlay_window(app: &AppHandle) {
    if app.get_webview_window("voice-hud").is_some() {
        return;
    }
    let builder = WebviewWindowBuilder::new(app, "voice-hud", WebviewUrl::App("overlay.html".into()))
        .title("Vibe Remote HUD")
        .inner_size(HUD_WIN_WIDTH_LOGICAL, HUD_WIN_HEIGHT_LOGICAL)
        .decorations(false)
        .transparent(true)
        .shadow(false)
        .always_on_top(true)
        .skip_taskbar(true)
        .resizable(false)
        .focusable(false)
        .visible(false);

    if let Ok(win) = builder.build() {
        let _ = win.set_ignore_cursor_events(true);
        let _ = win.set_background_color(Some(tauri::window::Color(0, 0, 0, 0)));
        #[cfg(windows)]
        if let Ok(hwnd) = win.hwnd() {
            win_app::configure_overlay_window(hwnd.0 as isize);
        }
        position_overlay_on_cursor_monitor(&win, "bottom");
    }
}

fn show_main_window(app: &AppHandle) {
    if let Some(win) = app.get_webview_window("main") {
        let _ = win.show();
        let _ = win.unminimize();
        let _ = win.set_focus();
    }
}

fn build_tray(app: &AppHandle, shared: &SharedState) -> tauri::Result<()> {
    let (profiles, active_id, auto_sw, mirror, meeting) = {
        let st = shared.lock().unwrap();
        (
            st.profiles.clone(),
            st.settings.active_profile_id.clone(),
            st.settings.auto_switch_profile,
            st.settings.mirror_left_hand,
            st.settings.meeting_mic_mode,
        )
    };

    let open_item = MenuItem::with_id(app, "open_main", "打开 Vibe Remote 主界面", true, None::<&str>)?;
    let preview_hud = MenuItem::with_id(app, "preview_hud", "预览语音悬浮胶囊", true, None::<&str>)?;

    let prof_sub = Submenu::new(app, "切换应用 Profile", true)?;
    for p in &profiles {
        let item = CheckMenuItem::with_id(
            app,
            format!("profile:{}", p.id),
            &p.name,
            true,
            p.id == active_id,
            None::<&str>,
        )?;
        prof_sub.append(&item)?;
    }

    let auto_item = CheckMenuItem::with_id(app, "toggle_auto", "按前台软件自动切层", true, auto_sw, None::<&str>)?;
    let mirror_item = CheckMenuItem::with_id(app, "toggle_mirror", "左手镜像握持模式", true, mirror, None::<&str>)?;
    let meeting_item = CheckMenuItem::with_id(app, "toggle_meeting", "会议常开麦模式（本次会话）", true, meeting, None::<&str>)?;
    let quit_item = MenuItem::with_id(app, "quit_app", "退出 Vibe Remote", true, None::<&str>)?;

    let sep1 = PredefinedMenuItem::separator(app)?;
    let sep2 = PredefinedMenuItem::separator(app)?;
    let menu = Menu::with_items(
        app,
        &[
            &open_item,
            &preview_hud,
            &sep1,
            &prof_sub,
            &auto_item,
            &mirror_item,
            &meeting_item,
            &sep2,
            &quit_item,
        ],
    )?;

    let shared_for_menu = Arc::clone(shared);
    let mut builder = TrayIconBuilder::with_id("vibe-tray")
        .tooltip("Vibe Remote Companion")
        .menu(&menu)
        .show_menu_on_left_click(false)
        .on_tray_icon_event(|tray, event| {
            if let TrayIconEvent::Click {
                button: MouseButton::Left,
                button_state: MouseButtonState::Up,
                ..
            } = event
            {
                show_main_window(tray.app_handle());
            }
        })
        .on_menu_event(move |app, event| {
            let id = event.id().as_ref();
            if id == "open_main" {
                show_main_window(app);
            } else if id == "preview_hud" {
                spawn_hud_preview(app.clone(), Arc::clone(&shared_for_menu), false);
            } else if id == "toggle_auto" {
                {
                    let mut st = shared_for_menu.lock().unwrap();
                    st.settings.auto_switch_profile = !st.settings.auto_switch_profile;
                    st.settings.save();
                }
                emit_updates(app, &shared_for_menu);
            } else if id == "toggle_mirror" {
                {
                    let mut st = shared_for_menu.lock().unwrap();
                    st.settings.mirror_left_hand = !st.settings.mirror_left_hand;
                    st.enqueue_hid(HidCommand::SyncFeedback);
                    st.settings.save();
                }
                emit_updates(app, &shared_for_menu);
            } else if id == "toggle_meeting" {
                {
                    let mut st = shared_for_menu.lock().unwrap();
                    st.settings.meeting_mic_mode = !st.settings.meeting_mic_mode;
                    let en = st.settings.meeting_mic_mode;
                    st.enqueue_hid(HidCommand::SetMeetingMic(en));
                }
                #[cfg(windows)]
                win_app::refresh_audio_devices();
                emit_updates(app, &shared_for_menu);
            } else if let Some(pid) = id.strip_prefix("profile:") {
                {
                    let mut st = shared_for_menu.lock().unwrap();
                    st.select_profile_by_id(pid, "托盘");
                }
                emit_updates(app, &shared_for_menu);
            } else if id == "quit_app" {
                RUNNING.store(false, Ordering::Relaxed);
                // Brief yield so HID worker flushes LiveInputEvent([0]) lease release before exit
                std::thread::sleep(Duration::from_millis(90));
                app.exit(0);
            }
        });

    if let Some(icon) = app.default_window_icon() {
        builder = builder.icon(icon.clone());
    }
    let _ = builder.build(app)?;
    Ok(())
}

fn spawn_hud_preview(app: AppHandle, shared: SharedState, hands_free: bool) {
    std::thread::spawn(move || {
        // Phase 1: Arming state (320ms — authentic Handy-style mic warm-up pulse)
        {
            let mut st = shared.lock().unwrap();
            st.voice_active = true;
            st.voice_arming = true;
            st.voice_hands_free = hands_free;
            st.voice_state_byte = 1;
            st.voice_bands = [0.16; 11];
        }
        emit_updates(&app, &shared);
        std::thread::sleep(Duration::from_millis(320));

        // Phase 2: Live simulated vocal cadence for 2.2s
        for step in 0..44u32 {
            let t = step as f32 * 0.24;
            let env = (0.45 + 0.55 * (t * 0.9).sin().abs()) * (1.0 - (step as f32 / 55.0).powi(3));
            let mut bands = [0.12f32; 11];
            for (i, b) in bands.iter_mut().enumerate() {
                let dist = ((i as f32 - 5.0).abs() / 5.0).clamp(0.0, 1.0);
                let mod_v = ((t * 1.9 + i as f32 * 0.62).sin() * 0.5 + 0.5).powf(0.8);
                *b = (0.14 + (1.0 - dist * 0.48) * env * mod_v * 0.86).clamp(0.1, 1.0);
            }
            {
                let mut st = shared.lock().unwrap();
                st.voice_active = true;
                st.voice_arming = false;
                st.voice_hands_free = hands_free;
                st.voice_state_byte = if hands_free { 3 } else { 2 };
                st.voice_bands = bands;
            }
            emit_updates(&app, &shared);
            std::thread::sleep(Duration::from_millis(50));
        }

        // Phase 3: Tail hold & dismiss
        {
            let mut st = shared.lock().unwrap();
            st.voice_active = false;
            st.voice_arming = false;
            st.voice_hands_free = false;
            st.voice_state_byte = 0;
            st.voice_bands = [0.14; 11];
        }
        emit_updates(&app, &shared);
    });
}

// MARK: - Tauri IPC Commands

#[tauri::command]
fn get_state(state: State<'_, ManagedState>) -> AppSnapshot {
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn get_hud_state(state: State<'_, ManagedState>) -> HudPayload {
    state.0.lock().unwrap().hud_payload()
}

#[tauri::command]
fn get_voice_presets() -> Vec<VoiceHotkeyWin> {
    VoiceHotkeyWin::presets()
}

#[tauri::command]
fn set_overlay_pass_through(app: AppHandle, ignore: bool) {
    if let Some(win) = app.get_webview_window("voice-hud") {
        let _ = win.set_ignore_cursor_events(ignore);
    }
}

#[tauri::command]
fn hide_overlay_window(app: AppHandle) {
    if let Some(win) = app.get_webview_window("voice-hud") {
        let _ = win.hide();
    }
}

#[tauri::command]
fn update_general_settings(
    app: AppHandle,
    state: State<'_, ManagedState>,
    dark_mode: Option<bool>,
    show_floating_hud: Option<bool>,
    show_micro_toast: Option<bool>,
    hud_position: Option<String>,
    auto_switch_profile: Option<bool>,
    launch_at_login: Option<bool>,
    protect_default_mic: Option<bool>,
    enable_diagnostics_log: Option<bool>,
    completed_onboarding: Option<bool>,
    experimental_focus_chord: Option<bool>,
) -> AppSnapshot {
    let mut dark_changed = None;
    let mut login_changed = None;
    let mut mic_changed = false;
    {
        let mut st = state.0.lock().unwrap();
        if let Some(v) = dark_mode {
            if st.settings.dark_mode != v {
                st.settings.dark_mode = v;
                dark_changed = Some(v);
            }
        }
        if let Some(v) = show_floating_hud { st.settings.show_floating_hud = v; }
        if let Some(v) = show_micro_toast { st.settings.show_micro_toast = v; }
        if let Some(v) = hud_position {
            if v == "top" || v == "bottom" {
                st.settings.hud_position = v;
            }
        }
        if let Some(v) = auto_switch_profile { st.settings.auto_switch_profile = v; }
        if let Some(v) = launch_at_login {
            if st.settings.launch_at_login != v {
                st.settings.launch_at_login = v;
                login_changed = Some(v);
            }
        }
        if let Some(v) = protect_default_mic {
            st.settings.protect_default_mic = v;
            mic_changed = true;
        }
        if let Some(v) = enable_diagnostics_log { st.settings.enable_diagnostics_log = v; }
        if let Some(v) = completed_onboarding { st.settings.completed_onboarding = v; }
        if let Some(v) = experimental_focus_chord { st.settings.experimental_focus_chord = v; }
        st.settings.save();
    }

    #[cfg(windows)]
    {
        if let Some(dark) = dark_changed {
            if let Some(win) = app.get_webview_window("main") {
                if let Ok(hwnd) = win.hwnd() {
                    win_app::apply_window_dwm_style(hwnd.0 as isize, dark);
                }
            }
        }
        if let Some(en) = login_changed {
            win_app::set_launch_at_login(en);
        }
        if mic_changed {
            win_app::refresh_audio_devices();
        }
    }

    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn dismiss_discovery(app: AppHandle, state: State<'_, ManagedState>, key: String) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        if !st.settings.dismissed_discoveries.contains(&key) {
            st.settings.dismissed_discoveries.push(key);
            st.settings.save();
        }
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn select_profile(app: AppHandle, state: State<'_, ManagedState>, profile_id: String, source: Option<String>) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.select_profile_by_id(&profile_id, source.as_deref().unwrap_or("主界面"));
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn set_mirror_left_hand(app: AppHandle, state: State<'_, ManagedState>, mirror: bool) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.mirror_left_hand = mirror;
        st.enqueue_hid(HidCommand::SyncFeedback);
        st.settings.save();
        if st.settings.show_micro_toast {
            st.trigger_toast(
                if mirror { "已切换为左手镜像握持" } else { "已切换为右手标准握持" },
                "双侧键与正面 8 键已完成物理对称镜像",
            );
        }
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn set_meeting_mic_mode(app: AppHandle, state: State<'_, ManagedState>, enabled: bool) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.meeting_mic_mode = enabled;
        st.enqueue_hid(HidCommand::SetMeetingMic(enabled));
        if st.settings.show_micro_toast {
            st.trigger_toast(
                if enabled { "会议常开麦已开启" } else { "会议常开麦已关闭" },
                "仅本次会话有效，断电自动恢复 PTT",
            );
        }
    }
    #[cfg(windows)]
    win_app::refresh_audio_devices();
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn update_audio_dsp(app: AppHandle, state: State<'_, ManagedState>, dsp: AudioDspSettings) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.audio_dsp = dsp;
        st.enqueue_hid(HidCommand::SyncDsp);
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn update_feedback(app: AppHandle, state: State<'_, ManagedState>, feedback: FeedbackSettings) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.feedback = feedback;
        st.enqueue_hid(HidCommand::SyncFeedback);
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn update_voice_hotkey(app: AppHandle, state: State<'_, ManagedState>, hotkey: VoiceHotkeyWin) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.voice_hotkey = hotkey;
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn update_voice_delivery(
    app: AppHandle,
    state: State<'_, ManagedState>,
    mode: VoiceDeliveryMode,
    asr: Option<BuiltInAsrSettings>,
    local_asr: Option<LocalAsrSettings>,
) -> AppSnapshot {
    let mut preload_target: Option<(String, i32, String)> = None;
    {
        let mut st = state.0.lock().unwrap();
        st.settings.voice_delivery_mode = mode;
        if let Some(cfg) = asr {
            st.settings.built_in_asr = cfg;
        }
        if let Some(lcfg) = local_asr {
            st.settings.local_asr = lcfg;
        }
        // Immediately renew firmware companion lease so board stays silent (no Ctrl+Win+Shift fallback)
        st.enqueue_hid(HidCommand::RenewCompanionLease(true));
        if mode == VoiceDeliveryMode::LocalOffline {
            preload_target = Some((
                st.settings.local_asr.active_model_id.clone(),
                st.settings.local_asr.threads,
                st.settings.local_asr.accelerator.clone(),
            ));
        }
        st.settings.save();
    }
    if let Some((mid, threads, accel)) = preload_target {
        local_asr::preload_if_available_async(mid, threads, accel);
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn download_local_model(
    app: AppHandle,
    state: State<'_, ManagedState>,
    model_id: String,
    use_china_mirror: bool,
) -> AppSnapshot {
    let (threads, accel) = {
        let mut st = state.0.lock().unwrap();
        st.settings.local_asr.use_china_mirror = use_china_mirror;
        st.settings.save();
        (
            st.settings.local_asr.threads,
            st.settings.local_asr.accelerator.clone(),
        )
    };
    local_asr::start_model_download(model_id, use_china_mirror, threads, accel);
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn cancel_local_model_download(
    app: AppHandle,
    state: State<'_, ManagedState>,
    model_id: String,
) -> AppSnapshot {
    local_asr::cancel_download(&model_id);
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn load_local_model(
    app: AppHandle,
    state: State<'_, ManagedState>,
    model_id: String,
) -> AppSnapshot {
    let (threads, accel) = {
        let mut st = state.0.lock().unwrap();
        st.settings.local_asr.active_model_id = model_id.clone();
        st.settings.voice_delivery_mode = VoiceDeliveryMode::LocalOffline;
        st.settings.save();
        (
            st.settings.local_asr.threads,
            st.settings.local_asr.accelerator.clone(),
        )
    };
    emit_updates(&app, &state.0);
    let shared = Arc::clone(&state.0);
    let app_c = app.clone();
    std::thread::spawn(move || {
        if let Err(err) = local_asr::ensure_model_loaded(&model_id, threads, &accel) {
            {
                let mut st = shared.lock().unwrap();
                st.local_loading = false;
                st.last_asr_error = Some(err.clone());
                st.push_log(format!("[本地 ASR] {}", err));
            }
            emit_updates(&app_c, &shared);
        }
    });
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn unload_local_model(app: AppHandle, state: State<'_, ManagedState>) -> AppSnapshot {
    local_asr::unload_model();
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn delete_local_model(
    app: AppHandle,
    state: State<'_, ManagedState>,
    model_id: String,
) -> AppSnapshot {
    if let Err(err) = local_asr::delete_model(&model_id) {
        let mut st = state.0.lock().unwrap();
        st.local_download_error = Some(err);
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn emit_virtual_hotkey_delayed(
    app: AppHandle,
    state: State<'_, ManagedState>,
    hotkey: VoiceHotkeyWin,
    delay_ms: u64,
) {
    let disp = hotkey.shortcut_text();
    {
        let mut st = state.0.lock().unwrap();
        st.push_log(format!(
            "[零冲突辅助] 将在 {:.1} 秒后向当前光标焦点发送虚拟按键 {}",
            delay_ms as f32 / 1000.0,
            disp
        ));
        if st.settings.show_micro_toast {
            st.trigger_toast(
                format!("将在 {} 秒后注入 {}", (delay_ms / 1000).max(1), disp),
                "请立即切到微信输入法 / 豆包的快捷键录入框",
            );
        }
    }
    emit_updates(&app, &state.0);
    #[cfg(windows)]
    win_app::emit_virtual_hotkey_delayed(hotkey, delay_ms);
}

#[tauri::command]
fn toggle_direct_voice_test(state: State<'_, ManagedState>, paste_result: bool) {
    if voice_engine::is_session_recording() {
        voice_engine::stop_direct_session();
    } else {
        let max_secs = state.0.lock().unwrap().settings.audio_dsp.auto_stop_sec as u64;
        voice_engine::start_direct_session(max_secs.min(30), !paste_result);
    }
}

#[tauri::command]
fn cancel_direct_voice() {
    voice_engine::cancel_direct_session();
}

#[tauri::command]
fn test_voice_hotkey(state: State<'_, ManagedState>) {
    let hk = state.0.lock().unwrap().settings.voice_hotkey.clone();
    #[cfg(windows)]
    win_app::tap_voice_hotkey(hk);
    #[cfg(not(windows))]
    let _ = hk;
}

#[tauri::command]
fn preview_voice_hud(app: AppHandle, state: State<'_, ManagedState>, hands_free: bool) {
    spawn_hud_preview(app, Arc::clone(&state.0), hands_free);
}

#[tauri::command]
fn preview_toast(app: AppHandle, state: State<'_, ManagedState>, title: String, detail: String) {
    {
        let mut st = state.0.lock().unwrap();
        st.trigger_toast(title, detail);
    }
    emit_updates(&app, &state.0);
}

#[tauri::command]
fn set_mapping_action(
    app: AppHandle,
    state: State<'_, ManagedState>,
    profile_id: String,
    layer: MappingLayer,
    control: ControlId,
    trigger: TriggerKind,
    action: KeyAction,
) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        let mirror = st.settings.mirror_left_hand;
        st.settings
            .mapping_store
            .set_action(&profile_id, layer, control, trigger, mirror, action);
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn reset_mapping_single(
    app: AppHandle,
    state: State<'_, ManagedState>,
    profile_id: String,
    layer: MappingLayer,
    control: ControlId,
    trigger: TriggerKind,
) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        let mirror = st.settings.mirror_left_hand;
        st.settings
            .mapping_store
            .reset_single(&profile_id, layer, control, trigger, mirror);
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn reset_mapping_profile(app: AppHandle, state: State<'_, ManagedState>, profile_id: String) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.mapping_store.reset_profile(&profile_id);
        st.settings.save();
        if st.settings.show_micro_toast {
            st.trigger_toast("已恢复默认键位", format!("Profile · {}", profile_id));
        }
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn sync_mappings_to_hardware(app: AppHandle, state: State<'_, ManagedState>, profile_id: String) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.enqueue_hid(HidCommand::SyncMappings(profile_id));
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn read_hardware_all(app: AppHandle, state: State<'_, ManagedState>, profile_id: Option<String>) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.enqueue_hid(HidCommand::ReadHardwareAll(profile_id));
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn start_pairing(app: AppHandle, state: State<'_, ManagedState>) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.enqueue_hid(HidCommand::StartPairing);
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn save_macros(app: AppHandle, state: State<'_, ManagedState>, macros: Vec<PromptMacroWin>, sync_hw: bool) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.macros = macros;
        st.settings.save();
        if sync_hw {
            st.enqueue_hid(HidCommand::SyncOfflineMacros);
        }
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn trigger_macro_by_id(macro_id: String) {
    #[cfg(windows)]
    win_app::trigger_prompt_macro_by_id(&macro_id);
    #[cfg(not(windows))]
    let _ = macro_id;
}

#[tauri::command]
fn save_app_integrations(
    app: AppHandle,
    state: State<'_, ManagedState>,
    integrations: Vec<AppIntegrationWin>,
) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.settings.app_integrations = integrations;
        st.settings.save();
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn refresh_mics(app: AppHandle, state: State<'_, ManagedState>) -> AppSnapshot {
    #[cfg(windows)]
    win_app::refresh_audio_devices();
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

#[tauri::command]
fn start_mic_test() {
    #[cfg(windows)]
    win_app::start_mic_capture_test();
}

#[tauri::command]
fn simulate_control_press(app: AppHandle, state: State<'_, ManagedState>, control: ControlId) {
    {
        let mut st = state.0.lock().unwrap();
        st.pulse_control(control, true);
    }
    emit_updates(&app, &state.0);
    let shared = Arc::clone(&state.0);
    std::thread::spawn(move || {
        std::thread::sleep(Duration::from_millis(260));
        {
            let mut st = shared.lock().unwrap();
            st.pulse_control(control, false);
        }
        emit_updates(&app, &shared);
    });
}

#[tauri::command]
fn clear_logs(app: AppHandle, state: State<'_, ManagedState>) -> AppSnapshot {
    {
        let mut st = state.0.lock().unwrap();
        st.event_log.clear();
        st.push_log("[诊断] 已清空运行日志");
    }
    emit_updates(&app, &state.0);
    state.0.lock().unwrap().snapshot()
}

pub fn run_tauri_app(shared: SharedState, start_background: bool) {
    let shared_for_setup = Arc::clone(&shared);
    tauri::Builder::default()
        .manage(ManagedState(shared))
        .invoke_handler(tauri::generate_handler![
            get_state,
            get_hud_state,
            get_voice_presets,
            set_overlay_pass_through,
            hide_overlay_window,
            update_general_settings,
            dismiss_discovery,
            select_profile,
            set_mirror_left_hand,
            set_meeting_mic_mode,
            update_audio_dsp,
            update_feedback,
            update_voice_hotkey,
            update_voice_delivery,
            download_local_model,
            cancel_local_model_download,
            load_local_model,
            unload_local_model,
            delete_local_model,
            emit_virtual_hotkey_delayed,
            toggle_direct_voice_test,
            cancel_direct_voice,
            test_voice_hotkey,
            preview_voice_hud,
            preview_toast,
            set_mapping_action,
            reset_mapping_single,
            reset_mapping_profile,
            sync_mappings_to_hardware,
            read_hardware_all,
            start_pairing,
            save_macros,
            trigger_macro_by_id,
            save_app_integrations,
            refresh_mics,
            start_mic_test,
            simulate_control_press,
            clear_logs,
        ])
        .setup(move |app| {
            let handle = app.handle().clone();
            let dark = shared_for_setup.lock().unwrap().settings.dark_mode;

            if let Some(main_win) = app.get_webview_window("main") {
                #[cfg(windows)]
                if let Ok(hwnd) = main_win.hwnd() {
                    win_app::apply_window_dwm_style(hwnd.0 as isize, dark);
                }
                if !start_background {
                    let _ = main_win.show();
                    let _ = main_win.set_focus();
                }
                // Close main window hides to system tray rather than killing background HID service
                let win_clone = main_win.clone();
                main_win.on_window_event(move |event| {
                    if let tauri::WindowEvent::CloseRequested { api, .. } = event {
                        api.prevent_close();
                        let _ = win_clone.hide();
                    }
                });
            }

            ensure_overlay_window(&handle);
            let _ = build_tray(&handle, &shared_for_setup);

            let emit_handle = handle.clone();
            let emit_shared = Arc::clone(&shared_for_setup);
            let notify_cb: Arc<dyn Fn() + Send + Sync> = Arc::new(move || {
                emit_updates(&emit_handle, &emit_shared);
            });

            voice_engine::init_voice_engine(Arc::clone(&shared_for_setup), Arc::clone(&notify_cb));
            local_asr::init_local_asr(Arc::clone(&shared_for_setup), Arc::clone(&notify_cb));
            {
                let st = shared_for_setup.lock().unwrap();
                if st.settings.voice_delivery_mode == VoiceDeliveryMode::LocalOffline
                    && st.settings.local_asr.preload_on_start
                {
                    local_asr::preload_if_available_async(
                        st.settings.local_asr.active_model_id.clone(),
                        st.settings.local_asr.threads,
                        st.settings.local_asr.accelerator.clone(),
                    );
                }
            }

            #[cfg(windows)]
            win_app::start_background_services(Arc::clone(&shared_for_setup), notify_cb);

            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running Vibe Remote Tauri application");
}
