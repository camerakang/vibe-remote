//! Native Windows 10/11 background services for Tauri 2:
//! - Non-blocking overlapped HID transport worker (full NVS sync, DSP/Feedback/Pairing/LiveInput)
//! - Real Windows microphone enumeration & 3-second RMS capture test (`winmm waveIn*`)
//! - Default Mic Guard policy integration
//! - Foreground process watcher (`SetWinEventHook`, <5ms auto-profile switching)
//! - `WM_POWERBROADCAST` sleep/resume HID reconnect listener (inspired by OpenDeck)
//! - `SendInput` voice hotkey bridge, auto-focus composer & lossless Unicode clipboard macro engine
//! - Multi-monitor cursor-aware positioning & Win32 `HWND_TOPMOST | SWP_NOACTIVATE` overlay helper
//! - Win11 DWM native rounded corners + dark/light chrome sync + HKCU Run registry launch-at-login

#![cfg(windows)]

use crate::mic_guard::{MicDevice, MicGuardPolicy};
use crate::profiles::{
    match_profile_for_process, ControlId, PromptMacroWin, VoiceDeliveryMode, VoiceHotkeyWin,
};
use crate::protocol::{
    is_valid_hardware_ascii, AudioDspWire, DeviceStatus, FeedbackWire, HardwareMappingPage,
    LiveInputPhase, MacroActionType, VendorCommand, VendorPacket, VIBE_PACKET_SIZE,
    VIBE_PID_DONGLE, VIBE_PID_WIRED, VIBE_USAGE_PAGE, VIBE_VID,
};
use crate::state::{
    HidCommand, SharedState, FORCE_RECONNECT_HID, PROFILE_SYNC_IDX, RUNNING,
};
use std::ffi::OsString;
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::ptr::{null, null_mut};
use std::sync::atomic::Ordering;
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;
use std::time::{Duration, Instant};

use windows_sys::core::GUID;
use windows_sys::Win32::Devices::DeviceAndDriverInstallation::{
    SetupDiDestroyDeviceInfoList, SetupDiEnumDeviceInterfaces, SetupDiGetClassDevsW,
    SetupDiGetDeviceInterfaceDetailW, DIGCF_DEVICEINTERFACE, DIGCF_PRESENT,
    SP_DEVICE_INTERFACE_DATA, SP_DEVICE_INTERFACE_DETAIL_DATA_W,
};
use windows_sys::Win32::Devices::HumanInterfaceDevice::{
    HidD_FreePreparsedData, HidD_GetAttributes, HidD_GetHidGuid, HidD_GetPreparsedData,
    HidP_GetCaps, HIDD_ATTRIBUTES, HIDP_CAPS,
};
use windows_sys::Win32::Foundation::{
    CloseHandle, GetLastError, BOOL, GENERIC_READ, GENERIC_WRITE, HANDLE, HWND,
    INVALID_HANDLE_VALUE, LPARAM, LRESULT, POINT, RECT, WAIT_OBJECT_0, WAIT_TIMEOUT, WPARAM,
};
use windows_sys::Win32::Graphics::Gdi::{
    GetMonitorInfoW, MonitorFromPoint, MONITORINFO, MONITOR_DEFAULTTOPRIMARY,
};
use windows_sys::Win32::Media::Audio::{
    waveInAddBuffer, waveInClose, waveInGetDevCapsW, waveInGetNumDevs, waveInOpen,
    waveInPrepareHeader, waveInReset, waveInStart, waveInStop, waveInUnprepareHeader,
    CALLBACK_NULL, HWAVEIN, WAVEFORMATEX, WAVEHDR, WAVEINCAPSW, WAVE_FORMAT_PCM, WAVE_MAPPER,
    WHDR_DONE,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, ReadFile, WriteFile, FILE_ATTRIBUTE_NORMAL, FILE_FLAG_OVERLAPPED,
    FILE_SHARE_READ, FILE_SHARE_WRITE, OPEN_EXISTING,
};
use windows_sys::Win32::System::DataExchange::{
    CloseClipboard, EmptyClipboard, GetClipboardData, GetClipboardSequenceNumber, OpenClipboard,
    SetClipboardData,
};
use windows_sys::Win32::System::IO::{CancelIo, GetOverlappedResult, OVERLAPPED};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
    KEY_SET_VALUE, REG_SZ,
};
use windows_sys::Win32::System::Threading::{
    CreateEventW, OpenProcess, QueryFullProcessImageNameW, ResetEvent, WaitForSingleObject,
    PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows_sys::Win32::UI::Accessibility::{SetWinEventHook, UnhookWinEvent, HWINEVENTHOOK};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    MapVirtualKeyW, SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_EXTENDEDKEY,
    KEYEVENTF_KEYUP, MAPVK_VK_TO_VSC, VK_CONTROL, VK_LCONTROL, VK_LWIN, VK_MENU, VK_RETURN,
    VK_RMENU, VK_RWIN, VK_SHIFT,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DestroyWindow, DispatchMessageW, GetCursorPos,
    GetForegroundWindow, GetMessageW, GetWindowLongPtrW, GetWindowTextLengthW,
    GetWindowThreadProcessId, IsWindowVisible, KillTimer, PostQuitMessage, RegisterClassW,
    SetTimer, SetWindowLongPtrW, SetWindowPos, TranslateMessage, CREATESTRUCTW,
    EVENT_SYSTEM_FOREGROUND, GWL_EXSTYLE, GWLP_USERDATA, HWND_MESSAGE, HWND_TOPMOST, MSG,
    SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_SHOWWINDOW, WINEVENT_OUTOFCONTEXT, WM_DESTROY,
    WM_DESTROYCLIPBOARD, WM_RENDERALLFORMATS, WM_RENDERFORMAT, WM_TIMER, WNDCLASSW,
    WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW,
    WS_OVERLAPPEDWINDOW,
};

const ERROR_IO_PENDING_CODE: u32 = 997;
const WM_POWERBROADCAST_MSG: u32 = 0x0218;
const PBT_APMRESUMEAUTOMATIC_VAL: usize = 0x0012;
const PBT_APMRESUMESUSPEND_VAL: usize = 0x0007;
const CF_UNICODETEXT_VAL: u32 = 13;

static STATE: OnceLock<SharedState> = OnceLock::new();
static NOTIFY_CB: OnceLock<Arc<dyn Fn() + Send + Sync>> = OnceLock::new();
static MIC_GUARD: OnceLock<Mutex<MicGuardPolicy>> = OnceLock::new();
static SEQ_COUNTER: OnceLock<Mutex<u8>> = OnceLock::new();

#[link(name = "dwmapi")]
extern "system" {
    fn DwmSetWindowAttribute(
        hwnd: HWND,
        dwattribute: u32,
        pvattribute: *const std::ffi::c_void,
        cbattribute: u32,
    ) -> i32;
}

pub fn apply_window_dwm_style(hwnd_raw: isize, dark: bool) {
    let hwnd = hwnd_raw as HWND;
    if hwnd.is_null() {
        return;
    }
    unsafe {
        let dark_val: i32 = if dark { 1 } else { 0 };
        let _ = DwmSetWindowAttribute(hwnd, 20, &dark_val as *const i32 as *const _, size_of::<i32>() as u32);
        // Win11 native rounded corners (DWMWA_WINDOW_CORNER_PREFERENCE = 33, DWMWCP_ROUND = 2)
        let corner: i32 = 2;
        let _ = DwmSetWindowAttribute(hwnd, 33, &corner as *const i32 as *const _, size_of::<i32>() as u32);
    }
}

/// Configure a borderless overlay window as non-activating topmost toolwindow.
pub fn configure_overlay_window(hwnd_raw: isize) {
    let hwnd = hwnd_raw as HWND;
    if hwnd.is_null() {
        return;
    }
    unsafe {
        let ex = GetWindowLongPtrW(hwnd, GWL_EXSTYLE);
        let next = ex | (WS_EX_NOACTIVATE as isize) | (WS_EX_TOOLWINDOW as isize);
        SetWindowLongPtrW(hwnd, GWL_EXSTYLE, next);
        let _ = SetWindowPos(
            hwnd,
            HWND_TOPMOST,
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
        );
    }
}

/// Assert topmost z-order without stealing focus from IDE/editor (inspired by Handy overlay.rs).
pub fn force_overlay_topmost(hwnd_raw: isize, show: bool) {
    let hwnd = hwnd_raw as HWND;
    if hwnd.is_null() {
        return;
    }
    unsafe {
        let mut flags = SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE;
        if show {
            flags |= SWP_SHOWWINDOW;
        }
        let _ = SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0, flags);
    }
}

/// Return the physical work area `(left, top, right, bottom)` of the monitor currently holding the cursor.
pub fn cursor_monitor_work_area() -> (i32, i32, i32, i32) {
    unsafe {
        let mut pt = POINT { x: 0, y: 0 };
        let _ = GetCursorPos(&mut pt);
        let hmon = MonitorFromPoint(pt, MONITOR_DEFAULTTOPRIMARY);
        let mut info: MONITORINFO = zeroed();
        info.cbSize = size_of::<MONITORINFO>() as u32;
        if !hmon.is_null() && GetMonitorInfoW(hmon, &mut info as *mut MONITORINFO) != 0 {
            let r: RECT = info.rcWork;
            return (r.left, r.top, r.right, r.bottom);
        }
        (0, 0, 1920, 1040)
    }
}

// MARK: - Real Windows Microphone Enumeration & 3-Second RMS Capture Test

pub fn enumerate_windows_mics() -> (Vec<MicDevice>, Option<String>) {
    let mut mics = Vec::new();
    unsafe {
        let count = waveInGetNumDevs();
        for i in 0..count {
            let mut caps: WAVEINCAPSW = zeroed();
            if waveInGetDevCapsW(i as usize, &mut caps, size_of::<WAVEINCAPSW>() as u32) == 0 {
                let pname = caps.szPname;
                let end = pname.iter().position(|&c| c == 0).unwrap_or(pname.len());
                let name = OsString::from_wide(&pname[..end]).to_string_lossy().into_owned();
                mics.push(MicDevice {
                    id: format!("winmm-{}", i),
                    name,
                });
            }
        }
    }
    let default_id = mics.first().map(|m| m.id.clone());
    (mics, default_id)
}

pub fn refresh_audio_devices() {
    let Some(shared) = STATE.get() else {
        return;
    };
    let (mics, default_id) = enumerate_windows_mics();
    let cur_default = default_id
        .as_deref()
        .and_then(|id| mics.iter().find(|m| m.id == id))
        .cloned();

    let (guard_enabled, meeting_mode) = {
        let st = shared.lock().unwrap();
        (st.settings.protect_default_mic, st.settings.meeting_mic_mode)
    };

    let guard = MIC_GUARD.get_or_init(|| Mutex::new(MicGuardPolicy::default()));
    let restore_target = guard.lock().unwrap().on_default_changed(
        cur_default.as_ref(),
        &mics,
        guard_enabled,
        meeting_mode,
    );

    {
        let mut st = shared.lock().unwrap();
        st.available_mics = mics.clone();
        st.default_mic_id = default_id;
        if let Some(target_id) = restore_target {
            let target_name = mics
                .iter()
                .find(|m| m.id == target_id)
                .map(|m| m.name.clone())
                .unwrap_or(target_id);
            let notice = format!(
                "防抢麦守护提醒：系统默认麦被切到 Vibe Remote Mic，建议在声音设置保留「{}」为默认通信设备。",
                target_name
            );
            st.mic_guard_notice = Some(notice.clone());
            st.push_log(format!("[防抢麦] {}", notice));
        } else {
            st.mic_guard_notice = None;
        }
    }
    notify_ui();
}

pub fn start_mic_capture_test() {
    let Some(shared) = STATE.get() else {
        return;
    };
    {
        let mut st = shared.lock().unwrap();
        if st.mic_test_active {
            return;
        }
        st.mic_test_active = true;
        st.mic_live_rms = 0.0;
        st.mic_peak_rms = Some(0.0);
        st.mic_test_error = None;
        st.push_log("[音频] 开始 3 秒实时麦克风拾音测试…");
    }
    notify_ui();

    thread::spawn(|| {
        let Some(shared) = STATE.get() else {
            return;
        };
        let fmt = WAVEFORMATEX {
            wFormatTag: WAVE_FORMAT_PCM as u16,
            nChannels: 1,
            nSamplesPerSec: 16000,
            nAvgBytesPerSec: 32000,
            nBlockAlign: 2,
            wBitsPerSample: 16,
            cbSize: 0,
        };
        let mut hwi: HWAVEIN = null_mut();
        let open_res = unsafe {
            waveInOpen(&mut hwi, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL)
        };
        if open_res != 0 || hwi.is_null() {
            let mut st = shared.lock().unwrap();
            st.mic_test_active = false;
            st.mic_test_error = Some("无法打开默认录音设备，请检查系统麦克风隐私权限".into());
            st.push_log("[音频] 拾音测试打开失败（waveInOpen）");
            drop(st);
            notify_ui();
            return;
        }

        let mut buf_a = vec![0i16; 1600]; // 100ms
        let mut buf_b = vec![0i16; 1600];
        let mut hdr_a: WAVEHDR = unsafe { zeroed() };
        let mut hdr_b: WAVEHDR = unsafe { zeroed() };
        hdr_a.lpData = buf_a.as_mut_ptr() as *mut _;
        hdr_a.dwBufferLength = (buf_a.len() * 2) as u32;
        hdr_b.lpData = buf_b.as_mut_ptr() as *mut _;
        hdr_b.dwBufferLength = (buf_b.len() * 2) as u32;

        unsafe {
            waveInPrepareHeader(hwi, &mut hdr_a, size_of::<WAVEHDR>() as u32);
            waveInPrepareHeader(hwi, &mut hdr_b, size_of::<WAVEHDR>() as u32);
            waveInAddBuffer(hwi, &mut hdr_a, size_of::<WAVEHDR>() as u32);
            waveInAddBuffer(hwi, &mut hdr_b, size_of::<WAVEHDR>() as u32);
            waveInStart(hwi);
        }

        let started = Instant::now();
        let mut peak: f32 = 0.0;
        while started.elapsed() < Duration::from_secs(3) && RUNNING.load(Ordering::Relaxed) {
            let mut updated = false;
            let mut cur_rms = 0.0f32;

            if (hdr_a.dwFlags & WHDR_DONE) != 0 {
                let samples = (hdr_a.dwBytesRecorded / 2) as usize;
                if samples > 0 {
                    let sum_sq: f64 = buf_a[..samples]
                        .iter()
                        .map(|&s| {
                            let v = s as f64 / 32768.0;
                            v * v
                        })
                        .sum();
                    cur_rms = ((sum_sq / samples as f64).sqrt() as f32 * 3.8).clamp(0.0, 1.0);
                    updated = true;
                }
                hdr_a.dwFlags &= !WHDR_DONE;
                unsafe {
                    waveInAddBuffer(hwi, &mut hdr_a, size_of::<WAVEHDR>() as u32);
                }
            }

            if (hdr_b.dwFlags & WHDR_DONE) != 0 {
                let samples = (hdr_b.dwBytesRecorded / 2) as usize;
                if samples > 0 {
                    let sum_sq: f64 = buf_b[..samples]
                        .iter()
                        .map(|&s| {
                            let v = s as f64 / 32768.0;
                            v * v
                        })
                        .sum();
                    cur_rms = ((sum_sq / samples as f64).sqrt() as f32 * 3.8).clamp(0.0, 1.0);
                    updated = true;
                }
                hdr_b.dwFlags &= !WHDR_DONE;
                unsafe {
                    waveInAddBuffer(hwi, &mut hdr_b, size_of::<WAVEHDR>() as u32);
                }
            }

            if updated {
                if cur_rms > peak {
                    peak = cur_rms;
                }
                {
                    let mut st = shared.lock().unwrap();
                    st.mic_live_rms = cur_rms;
                    st.mic_peak_rms = Some(peak);
                }
                notify_ui();
            }
            thread::sleep(Duration::from_millis(28));
        }

        unsafe {
            waveInStop(hwi);
            waveInReset(hwi);
            waveInUnprepareHeader(hwi, &mut hdr_a, size_of::<WAVEHDR>() as u32);
            waveInUnprepareHeader(hwi, &mut hdr_b, size_of::<WAVEHDR>() as u32);
            waveInClose(hwi);
        }

        {
            let mut st = shared.lock().unwrap();
            st.mic_test_active = false;
            st.mic_live_rms = 0.0;
            st.mic_peak_rms = Some(peak);
            st.push_log(format!("[音频] 拾音测试结束，峰值电平 {:.0}%", peak * 100.0));
        }
        notify_ui();
    });
}

// MARK: - Helpers

fn to_wide(s: &str) -> Vec<u16> {
    OsString::from(s).encode_wide().chain(std::iter::once(0)).collect()
}

fn state() -> &'static SharedState {
    STATE.get().expect("background services not started")
}

fn notify_ui() {
    if let Some(cb) = NOTIFY_CB.get() {
        cb();
    }
}

fn next_seq() -> u8 {
    let m = SEQ_COUNTER.get_or_init(|| Mutex::new(1));
    let mut g = m.lock().unwrap();
    let v = *g;
    *g = g.wrapping_add(1);
    v
}

// MARK: - Safe SendInput Engine (amical/PowerToys Extended-Key & Alt/Win Release Masking)

const SELF_INJECT_TAG: usize = 0x5649_4245; // 'VIBE'

fn is_extended_vk(vk: u16) -> bool {
    matches!(
        vk,
        VK_RMENU | 0xA3 /* VK_RCONTROL */ | VK_LWIN | VK_RWIN | 0x21..=0x28 | 0x2D | 0x2E
    )
}

fn make_key_input(vk: u16, up: bool) -> INPUT {
    let scan = unsafe { MapVirtualKeyW(vk as u32, MAPVK_VK_TO_VSC) as u16 };
    let mut flags = if up { KEYEVENTF_KEYUP } else { 0 };
    if is_extended_vk(vk) {
        flags |= KEYEVENTF_EXTENDEDKEY;
    }
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: vk,
                wScan: scan,
                dwFlags: flags,
                time: 0,
                dwExtraInfo: SELF_INJECT_TAG,
            },
        },
    }
}

/// Push a masked release for Alt/Win modifiers (inspired by amical KeyboardInjector.cs & PowerToys):
/// Sends `[LCtrl down, mod up, LCtrl up]` so Windows never sees a lone Alt/Win release that
/// activates the window menu bar or Start menu and steals focus from the editor.
fn push_masked_modifier_release(inputs: &mut Vec<INPUT>, mod_vk: u16) {
    inputs.push(make_key_input(VK_LCONTROL, false));
    inputs.push(make_key_input(mod_vk, true));
    inputs.push(make_key_input(VK_LCONTROL, true));
}

fn send_voice_hotkey(hk: &VoiceHotkeyWin, down: bool) {
    let mut inputs = Vec::new();
    let is_standalone_ralt = hk.vk_code == VK_RMENU && !hk.ctrl && !hk.shift && !hk.win;
    let is_modifier_only = hk.vk_code == 0 || is_standalone_ralt;

    if down {
        if hk.win { inputs.push(make_key_input(VK_LWIN, false)); }
        if hk.ctrl { inputs.push(make_key_input(VK_CONTROL, false)); }
        if hk.shift { inputs.push(make_key_input(VK_SHIFT, false)); }
        if hk.alt && hk.vk_code != VK_RMENU { inputs.push(make_key_input(VK_MENU, false)); }
        if hk.vk_code != 0 { inputs.push(make_key_input(hk.vk_code, false)); }
    } else {
        // Release main key first
        if hk.vk_code != 0 && !is_standalone_ralt {
            inputs.push(make_key_input(hk.vk_code, true));
        }
        // Mask standalone Alt / Right-Alt / Win releases so Start menu / system menu never pops
        if is_standalone_ralt {
            push_masked_modifier_release(&mut inputs, VK_RMENU);
        } else if hk.alt && hk.vk_code != VK_RMENU {
            if is_modifier_only || !hk.ctrl {
                push_masked_modifier_release(&mut inputs, VK_MENU);
            } else {
                inputs.push(make_key_input(VK_MENU, true));
            }
        }
        if hk.shift { inputs.push(make_key_input(VK_SHIFT, true)); }
        if hk.ctrl { inputs.push(make_key_input(VK_CONTROL, true)); }
        if hk.win {
            if is_modifier_only || !hk.ctrl {
                push_masked_modifier_release(&mut inputs, VK_LWIN);
            } else {
                inputs.push(make_key_input(VK_LWIN, true));
            }
        }
    }
    if !inputs.is_empty() {
        unsafe {
            SendInput(inputs.len() as u32, inputs.as_ptr(), size_of::<INPUT>() as i32);
        }
    }
}

pub fn tap_voice_hotkey(hk: VoiceHotkeyWin) {
    thread::spawn(move || {
        send_voice_hotkey(&hk, true);
        thread::sleep(Duration::from_millis(35));
        send_voice_hotkey(&hk, false);
    });
}

/// Helper for users configuring third-party dictation tools (WeType / Doubao / Wispr):
/// waits `delay_ms` so the user can focus the third-party app's hotkey box, then injects a clean F13-F24 tap.
pub fn emit_virtual_hotkey_delayed(hk: VoiceHotkeyWin, delay_ms: u64) {
    thread::spawn(move || {
        thread::sleep(Duration::from_millis(delay_ms.min(8000)));
        send_voice_hotkey(&hk, true);
        thread::sleep(Duration::from_millis(45));
        send_voice_hotkey(&hk, false);
    });
}

fn clipboard_get_text() -> Option<String> {
    unsafe {
        if OpenClipboard(null_mut()) == 0 {
            return None;
        }
        let h = GetClipboardData(CF_UNICODETEXT_VAL);
        let res = if !h.is_null() {
            let ptr = GlobalLock(h) as *const u16;
            if !ptr.is_null() {
                let mut len = 0usize;
                while *ptr.add(len) != 0 {
                    len += 1;
                }
                let slice = std::slice::from_raw_parts(ptr, len);
                let s = OsString::from_wide(slice).to_string_lossy().into_owned();
                GlobalUnlock(h);
                Some(s)
            } else {
                None
            }
        } else {
            None
        };
        CloseClipboard();
        res
    }
}

fn clipboard_set_text(text: &str) -> bool {
    let wide = to_wide(text);
    let bytes = wide.len() * 2;
    unsafe {
        if OpenClipboard(null_mut()) == 0 {
            return false;
        }
        EmptyClipboard();
        let hmem = GlobalAlloc(GMEM_MOVEABLE, bytes);
        if hmem.is_null() {
            CloseClipboard();
            return false;
        }
        let ptr = GlobalLock(hmem) as *mut u16;
        if !ptr.is_null() {
            std::ptr::copy_nonoverlapping(wide.as_ptr(), ptr, wide.len());
            GlobalUnlock(hmem);
            SetClipboardData(CF_UNICODETEXT_VAL, hmem);
        }
        CloseClipboard();
        true
    }
}

pub fn trigger_prompt_macro(slot_id: u8) {
    let macro_opt = {
        let st = state().lock().unwrap();
        st.settings
            .macros
            .iter()
            .find(|m| m.slot_wire_id == Some(slot_id))
            .or_else(|| st.settings.macros.get(slot_id as usize))
            .cloned()
    };
    if let Some(m) = macro_opt {
        send_macro_text(m);
    }
}

pub fn trigger_prompt_macro_by_id(macro_id: &str) {
    let macro_opt = {
        let st = state().lock().unwrap();
        st.settings.macros.iter().find(|m| m.id == macro_id).cloned()
    };
    if let Some(m) = macro_opt {
        send_macro_text(m);
    }
}

// MARK: - Handy-Style Delayed-Render Receipt-Sequenced Reliable Paste

struct PasteTxContext {
    text: String,
    backup: Option<String>,
    published_seq: u32,
    injected_at: Instant,
    last_receipt: Option<Instant>,
    ownership_lost: bool,
    auto_enter: bool,
    enter_sent: bool,
}

unsafe extern "system" fn paste_tx_wnd_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    let ptr = GetWindowLongPtrW(hwnd, GWLP_USERDATA) as *mut PasteTxContext;
    if ptr.is_null() {
        return DefWindowProcW(hwnd, msg, wparam, lparam);
    }
    let ctx = &mut *ptr;
    match msg {
        WM_RENDERFORMAT | WM_RENDERALLFORMATS => {
            if msg == WM_RENDERALLFORMATS {
                if OpenClipboard(hwnd) == 0 {
                    return 0;
                }
            }
            let wide = to_wide(&ctx.text);
            let hmem = GlobalAlloc(GMEM_MOVEABLE, wide.len() * 2);
            if !hmem.is_null() {
                let dst = GlobalLock(hmem) as *mut u16;
                if !dst.is_null() {
                    std::ptr::copy_nonoverlapping(wide.as_ptr(), dst, wide.len());
                    GlobalUnlock(hmem);
                    SetClipboardData(CF_UNICODETEXT_VAL, hmem);
                }
            }
            if msg == WM_RENDERALLFORMATS {
                CloseClipboard();
            }
            ctx.last_receipt = Some(Instant::now());
            if ctx.auto_enter && !ctx.enter_sent {
                ctx.enter_sent = true;
                thread::spawn(|| {
                    thread::sleep(Duration::from_millis(45));
                    let enter = [make_key_input(VK_RETURN, false), make_key_input(VK_RETURN, true)];
                    SendInput(enter.len() as u32, enter.as_ptr(), size_of::<INPUT>() as i32);
                });
            }
            0
        }
        WM_DESTROYCLIPBOARD => {
            ctx.ownership_lost = true;
            KillTimer(hwnd, 1);
            DestroyWindow(hwnd);
            0
        }
        WM_TIMER => {
            let should_finish = if let Some(last) = ctx.last_receipt {
                // Quiet period (180ms) after last consumer read (handles Electron/Chromium double-read)
                last.elapsed() >= Duration::from_millis(180)
            } else {
                // Bounded fallback timeout if target app doesn't read clipboard
                ctx.injected_at.elapsed() >= Duration::from_millis(1200)
            };
            if should_finish {
                KillTimer(hwnd, 1);
                if !ctx.ownership_lost && GetClipboardSequenceNumber() == ctx.published_seq {
                    if let Some(ref prev) = ctx.backup {
                        let _ = clipboard_set_text(prev);
                    }
                }
                DestroyWindow(hwnd);
            }
            0
        }
        WM_DESTROY => {
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

/// Reliable silent paste using Windows delayed clipboard rendering (`WM_RENDERFORMAT` receipt):
/// restores the user's original clipboard only after the target app actually reads the pasted text,
/// guarded by `GetClipboardSequenceNumber()` so we never clobber a newer user copy.
pub fn reliable_paste_text(text: &str, auto_send_enter: bool) {
    let text_owned = text.to_string();
    thread::spawn(move || unsafe {
        let backup = clipboard_get_text();
        let hinst = GetModuleHandleW(null());
        let cls_name = to_wide("VibeRemotePasteTxWnd");
        let wc = WNDCLASSW {
            style: 0,
            lpfnWndProc: Some(paste_tx_wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: null_mut(),
            hCursor: null_mut(),
            hbrBackground: null_mut(),
            lpszMenuName: null(),
            lpszClassName: cls_name.as_ptr(),
        };
        RegisterClassW(&wc);

        let hwnd = CreateWindowExW(
            0,
            cls_name.as_ptr(),
            null(),
            0,
            0,
            0,
            0,
            0,
            HWND_MESSAGE,
            null_mut(),
            hinst,
            null::<CREATESTRUCTW>() as *const _,
        );
        if hwnd.is_null() {
            // Fallback if message-only window failed
            if clipboard_set_text(&text_owned) {
                thread::sleep(Duration::from_millis(25));
                let paste = [
                    make_key_input(VK_CONTROL, false),
                    make_key_input(0x56, false),
                    make_key_input(0x56, true),
                    make_key_input(VK_CONTROL, true),
                ];
                SendInput(paste.len() as u32, paste.as_ptr(), size_of::<INPUT>() as i32);
                thread::sleep(Duration::from_millis(260));
                if let Some(prev) = backup {
                    let _ = clipboard_set_text(&prev);
                }
            }
            return;
        }

        let mut ctx = Box::new(PasteTxContext {
            text: text_owned,
            backup,
            published_seq: 0,
            injected_at: Instant::now(),
            last_receipt: None,
            ownership_lost: false,
            auto_enter: auto_send_enter,
            enter_sent: false,
        });
        SetWindowLongPtrW(hwnd, GWLP_USERDATA, (&mut *ctx as *mut PasteTxContext) as isize);

        if OpenClipboard(hwnd) == 0 {
            DestroyWindow(hwnd);
            return;
        }
        EmptyClipboard();
        // Delayed-render promise: NULL handle makes Windows send WM_RENDERFORMAT on paste read
        SetClipboardData(CF_UNICODETEXT_VAL, null_mut());
        CloseClipboard();
        ctx.published_seq = GetClipboardSequenceNumber();
        ctx.injected_at = Instant::now();

        thread::sleep(Duration::from_millis(20));
        let paste = [
            make_key_input(VK_CONTROL, false),
            make_key_input(0x56, false),
            make_key_input(0x56, true),
            make_key_input(VK_CONTROL, true),
        ];
        SendInput(paste.len() as u32, paste.as_ptr(), size_of::<INPUT>() as i32);

        SetTimer(hwnd, 1, 30, None);
        let mut msg: MSG = zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }
    });
}

fn send_macro_text(m: PromptMacroWin) {
    {
        let mut st = state().lock().unwrap();
        st.push_log(format!("[宏] 回执粘贴中文 Prompt「{}」", m.short_label));
        if st.settings.show_micro_toast {
            st.trigger_toast(format!("已发送宏 · {}", m.short_label), "延迟渲染回执上屏并自动还原剪贴板");
        }
    }
    notify_ui();
    reliable_paste_text(&m.full_prompt, m.auto_send_enter);
}

fn focus_active_composer() {
    let (exe, should_focus) = {
        let st = state().lock().unwrap();
        if !st.settings.experimental_focus_chord {
            return;
        }
        let exe = st.active_exe.clone();
        let enable = st
            .match_integration_for_process(&exe)
            .map(|a| a.auto_focus_composer)
            .unwrap_or(false);
        (exe, enable)
    };
    if !should_focus {
        return;
    }
    let lower = exe.to_ascii_lowercase();
    let chord: Option<Vec<u16>> = if lower.contains("cursor") || lower.contains("code") {
        Some(vec![VK_CONTROL, 0x4C])
    } else if lower.contains("t3") {
        Some(vec![VK_CONTROL, 0x4B])
    } else {
        None
    };
    if let Some(keys) = chord {
        let mut inputs = Vec::new();
        for &k in &keys {
            inputs.push(make_key_input(k, false));
        }
        for &k in keys.iter().rev() {
            inputs.push(make_key_input(k, true));
        }
        unsafe {
            SendInput(inputs.len() as u32, inputs.as_ptr(), size_of::<INPUT>() as i32);
        }
    }
}

pub fn set_launch_at_login(enabled: bool) {
    let subkey = to_wide("Software\\Microsoft\\Windows\\CurrentVersion\\Run");
    let val_name = to_wide("VibeRemoteCompanion");
    unsafe {
        let mut hkey: HKEY = null_mut();
        if RegOpenKeyExW(HKEY_CURRENT_USER, subkey.as_ptr(), 0, KEY_SET_VALUE, &mut hkey) == 0 {
            if enabled {
                if let Ok(exe) = std::env::current_exe() {
                    let cmd = format!("\"{}\" --background", exe.display());
                    let wide = to_wide(&cmd);
                    RegSetValueExW(
                        hkey,
                        val_name.as_ptr(),
                        0,
                        REG_SZ,
                        wide.as_ptr() as *const u8,
                        (wide.len() * 2) as u32,
                    );
                }
            } else {
                RegDeleteValueW(hkey, val_name.as_ptr());
            }
            RegCloseKey(hkey);
        }
    }
}

// MARK: - Overlapped Non-Blocking HID Transport Worker

fn open_vibe_hid_device() -> Option<HANDLE> {
    unsafe {
        let mut hid_guid: GUID = zeroed();
        HidD_GetHidGuid(&mut hid_guid);
        let dev_info = SetupDiGetClassDevsW(
            &hid_guid,
            null(),
            null_mut(),
            DIGCF_PRESENT | DIGCF_DEVICEINTERFACE,
        );
        if dev_info == INVALID_HANDLE_VALUE as isize {
            return None;
        }
        let mut found: Option<HANDLE> = None;
        let mut idx = 0u32;
        loop {
            let mut if_data: SP_DEVICE_INTERFACE_DATA = zeroed();
            if_data.cbSize = size_of::<SP_DEVICE_INTERFACE_DATA>() as u32;
            if SetupDiEnumDeviceInterfaces(dev_info, null(), &hid_guid, idx, &mut if_data) == 0 {
                break;
            }
            idx += 1;

            let mut req_size = 0u32;
            SetupDiGetDeviceInterfaceDetailW(
                dev_info,
                &if_data,
                null_mut(),
                0,
                &mut req_size,
                null_mut(),
            );
            if req_size == 0 || req_size > 4096 {
                continue;
            }
            let mut buf = vec![0u8; req_size as usize];
            let detail = buf.as_mut_ptr() as *mut SP_DEVICE_INTERFACE_DETAIL_DATA_W;
            (*detail).cbSize = size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>() as u32;
            if SetupDiGetDeviceInterfaceDetailW(
                dev_info,
                &if_data,
                detail,
                req_size,
                null_mut(),
                null_mut(),
            ) == 0
            {
                continue;
            }
            let path_ptr = &(*detail).DevicePath as *const u16;
            let handle = CreateFileW(
                path_ptr,
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                null(),
                OPEN_EXISTING,
                FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED,
                null_mut(),
            );
            if handle == INVALID_HANDLE_VALUE {
                continue;
            }
            let mut attrs: HIDD_ATTRIBUTES = zeroed();
            attrs.Size = size_of::<HIDD_ATTRIBUTES>() as u32;
            let mut matched = false;
            if HidD_GetAttributes(handle, &mut attrs) != 0
                && attrs.VendorID == VIBE_VID
                && (attrs.ProductID == VIBE_PID_WIRED || attrs.ProductID == VIBE_PID_DONGLE)
            {
                let mut preparsed = 0isize;
                if HidD_GetPreparsedData(handle, &mut preparsed) != 0 {
                    let mut caps: HIDP_CAPS = zeroed();
                    if HidP_GetCaps(preparsed, &mut caps) >= 0 && caps.UsagePage == VIBE_USAGE_PAGE {
                        matched = true;
                    }
                    HidD_FreePreparsedData(preparsed);
                }
            }
            if matched {
                found = Some(handle);
                break;
            } else {
                CloseHandle(handle);
            }
        }
        SetupDiDestroyDeviceInfoList(dev_info);
        found
    }
}

struct OverlappedHidSession {
    handle: HANDLE,
    read_event: HANDLE,
    write_event: HANDLE,
    read_ov: OVERLAPPED,
    read_buf: [u8; VIBE_PACKET_SIZE],
    read_pending: bool,
}

impl OverlappedHidSession {
    fn new(handle: HANDLE) -> Option<Self> {
        unsafe {
            let read_event = CreateEventW(null(), 1, 0, null());
            let write_event = CreateEventW(null(), 1, 0, null());
            if read_event.is_null() || write_event.is_null() {
                if !read_event.is_null() { CloseHandle(read_event); }
                if !write_event.is_null() { CloseHandle(write_event); }
                return None;
            }
            let mut read_ov: OVERLAPPED = zeroed();
            read_ov.hEvent = read_event;
            Some(Self {
                handle,
                read_event,
                write_event,
                read_ov,
                read_buf: [0u8; VIBE_PACKET_SIZE],
                read_pending: false,
            })
        }
    }

    fn write_packet(&mut self, pkt: &VendorPacket) -> bool {
        let Ok(raw) = pkt.encode() else { return false };
        unsafe {
            ResetEvent(self.write_event);
            let mut ov: OVERLAPPED = zeroed();
            ov.hEvent = self.write_event;
            let mut written = 0u32;
            let ok = WriteFile(
                self.handle,
                raw.as_ptr(),
                VIBE_PACKET_SIZE as u32,
                &mut written,
                &mut ov,
            );
            if ok != 0 {
                return true;
            }
            if GetLastError() == ERROR_IO_PENDING_CODE {
                let w = WaitForSingleObject(self.write_event, 250);
                if w == WAIT_OBJECT_0 {
                    let mut done = 0u32;
                    return GetOverlappedResult(self.handle, &ov, &mut done, 0) != 0;
                }
            }
            false
        }
    }

    fn poll_packet(&mut self, timeout_ms: u32) -> Result<Option<VendorPacket>, ()> {
        unsafe {
            if !self.read_pending {
                ResetEvent(self.read_event);
                self.read_ov = zeroed();
                self.read_ov.hEvent = self.read_event;
                let mut n = 0u32;
                let ok = ReadFile(
                    self.handle,
                    self.read_buf.as_mut_ptr(),
                    VIBE_PACKET_SIZE as u32,
                    &mut n,
                    &mut self.read_ov,
                );
                if ok != 0 {
                    if n as usize == VIBE_PACKET_SIZE {
                        return Ok(VendorPacket::decode(&self.read_buf).ok());
                    }
                    return Ok(None);
                }
                let err = GetLastError();
                if err != ERROR_IO_PENDING_CODE {
                    return Err(());
                }
                self.read_pending = true;
            }

            let w = WaitForSingleObject(self.read_event, timeout_ms);
            if w == WAIT_TIMEOUT {
                return Ok(None);
            }
            if w != WAIT_OBJECT_0 {
                return Err(());
            }
            let mut n = 0u32;
            let ok = GetOverlappedResult(self.handle, &self.read_ov, &mut n, 0);
            self.read_pending = false;
            if ok == 0 {
                return Err(());
            }
            if n as usize == VIBE_PACKET_SIZE {
                Ok(VendorPacket::decode(&self.read_buf).ok())
            } else {
                Ok(None)
            }
        }
    }

    fn request(&mut self, cmd: VendorCommand, payload: Vec<u8>, timeout_ms: u64) -> Result<Option<VendorPacket>, ()> {
        let seq = next_seq();
        let pkt = VendorPacket::new(cmd, seq, payload);
        if !self.write_packet(&pkt) {
            return Err(());
        }
        let deadline = Instant::now() + Duration::from_millis(timeout_ms);
        while Instant::now() < deadline {
            let rem = deadline.saturating_duration_since(Instant::now()).as_millis().min(25) as u32;
            if let Some(incoming) = self.poll_packet(rem.max(5))? {
                if incoming.command == cmd && incoming.sequence == seq {
                    return Ok(Some(incoming));
                }
                handle_incoming_packet(incoming);
            }
        }
        Ok(None)
    }
}

impl Drop for OverlappedHidSession {
    fn drop(&mut self) {
        unsafe {
            CancelIo(self.handle);
            CloseHandle(self.read_event);
            CloseHandle(self.write_event);
            CloseHandle(self.handle);
        }
    }
}

fn set_sync_state(busy: bool, msg: impl Into<String>) {
    {
        let mut st = state().lock().unwrap();
        st.sync_busy = busy;
        st.sync_status = msg.into();
    }
    notify_ui();
}

fn execute_hid_command(sess: &mut OverlappedHidSession, cmd: HidCommand) -> Result<(), ()> {
    match cmd {
        HidCommand::RenewCompanionLease(active) => {
            let seq = next_seq();
            if !sess.write_packet(&VendorPacket::new(
                VendorCommand::LiveInputEvent,
                seq,
                vec![u8::from(active)],
            )) {
                return Err(());
            }
        }
        HidCommand::SetProfile(idx) => {
            let seq = next_seq();
            sess.write_packet(&VendorPacket::new(VendorCommand::SetActiveProfile, seq, vec![idx]));
        }
        HidCommand::SyncDsp => {
            let wire = { state().lock().unwrap().settings.audio_dsp.to_wire() };
            set_sync_state(true, "正在同步音频 DSP 参数至硬件 NVS…");
            match sess.request(VendorCommand::AudioDspCfg, wire.encode().to_vec(), 500)? {
                Some(reply) if AudioDspWire::decode(&reply.payload).is_some() => {
                    set_sync_state(false, "已同步 · 音频 DSP 参数写入硬件 NVS");
                }
                _ => set_sync_state(false, "同步超时 · 请确认设备在线"),
            }
        }
        HidCommand::SyncFeedback => {
            let wire = {
                let st = state().lock().unwrap();
                st.settings.feedback.to_wire(st.settings.mirror_left_hand, st.settings.meeting_mic_mode)
            };
            set_sync_state(true, "正在同步握持镜像与触觉灯光反馈…");
            match sess.request(VendorCommand::FeedbackCfg, wire.encode().to_vec(), 500)? {
                Some(reply) if FeedbackWire::decode(&reply.payload).is_some() => {
                    set_sync_state(false, "已同步 · 握持/触觉/LED 反馈已更新");
                }
                _ => set_sync_state(false, "同步超时 · 反馈参数未收到应答"),
            }
        }
        HidCommand::SetMeetingMic(enabled) => {
            let wire = {
                let st = state().lock().unwrap();
                st.settings.feedback.to_wire(st.settings.mirror_left_hand, enabled)
            };
            let _ = sess.request(VendorCommand::FeedbackCfg, wire.encode().to_vec(), 450)?;
            set_sync_state(
                false,
                if enabled { "会议常开麦已开启（仅本次会话生效）" } else { "会议常开麦已关闭" },
            );
        }
        HidCommand::SyncMappings(profile_id) => {
            let (hw_idx, pages) = {
                let st = state().lock().unwrap();
                let idx = st.profile_hw_index(&profile_id);
                let pages = st.settings.mapping_store.build_hardware_pages(&profile_id, idx, &st.settings.macros);
                (idx, pages)
            };
            set_sync_state(true, format!("正在写入 Profile #{} 键位至硬件 NVS…", hw_idx));
            let mut ok_count = 0usize;
            let total = pages.len();
            for page in pages {
                if let Some(reply) = sess.request(VendorCommand::WriteConfig, page.encode().to_vec(), 450)? {
                    if reply.payload == page.encode() {
                        ok_count += 1;
                    }
                }
            }
            if ok_count == total {
                set_sync_state(false, format!("写入成功 · 已校验 {} 页 NVS 键位", ok_count));
                let mut st = state().lock().unwrap();
                st.push_log(format!("[NVS] 已写入并校验 {} 页按键映射（{}）", ok_count, profile_id));
                if st.settings.show_micro_toast {
                    st.trigger_toast("键位已写入硬件 NVS", format!("校验通过 {}/{} 页", ok_count, total));
                }
            } else {
                set_sync_state(false, format!("部分页未确认（{}/{}），请重试", ok_count, total));
            }
        }
        HidCommand::SyncOfflineMacros => {
            let slots: Vec<(u8, String)> = {
                let st = state().lock().unwrap();
                (0..5u8)
                    .map(|slot| {
                        let text = st
                            .settings
                            .macros
                            .iter()
                            .find(|m| m.slot_wire_id == Some(slot))
                            .map(|m| PromptMacroWin::sanitize_ascii(&m.hardware_ascii_fallback))
                            .unwrap_or_default();
                        (slot, text)
                    })
                    .collect()
            };
            set_sync_state(true, "正在同步 5 个脱机 ASCII 宏槽位至硬件 NVS…");
            let mut synced = 0usize;
            for (slot, text) in slots {
                if !is_valid_hardware_ascii(&text) {
                    continue;
                }
                let mut payload = Vec::with_capacity(2 + text.len());
                payload.push(0x10);
                payload.push(slot);
                payload.extend_from_slice(text.as_bytes());
                if sess.request(VendorCommand::WriteConfig, payload, 450)?.is_some() {
                    synced += 1;
                }
            }
            set_sync_state(false, format!("已同步 {}/5 个脱机 ASCII 宏槽位", synced));
        }
        HidCommand::ReadHardwareAll(profile_opt) => {
            set_sync_state(true, "正在从硬件读取 DSP、反馈、键位与脱机宏…");
            if let Some(reply) = sess.request(VendorCommand::AudioDspCfg, vec![], 500)? {
                if let Some(dsp) = AudioDspWire::decode(&reply.payload) {
                    state().lock().unwrap().settings.audio_dsp.apply_wire(dsp);
                }
            }
            if let Some(reply) = sess.request(VendorCommand::FeedbackCfg, vec![], 500)? {
                if let Some(fb) = FeedbackWire::decode(&reply.payload) {
                    let mut st = state().lock().unwrap();
                    st.settings.mirror_left_hand = fb.mirror_left_hand;
                    st.settings.feedback.haptic_level = fb.haptic_level;
                    st.settings.feedback.led_brightness = fb.led_brightness;
                    st.settings.feedback.led_rms_breath = fb.led_rms_breath;
                    st.settings.meeting_mic_mode = fb.meeting_mic_mode;
                }
            }
            for slot in 0..5u8 {
                if let Some(reply) = sess.request(VendorCommand::ReadConfig, vec![0x10, slot], 400)? {
                    if reply.payload.len() >= 2 && reply.payload[0] == 0x10 && reply.payload[1] == slot {
                        if let Ok(s) = std::str::from_utf8(&reply.payload[2..]) {
                            let clean = PromptMacroWin::sanitize_ascii(s);
                            let mut st = state().lock().unwrap();
                            if let Some(m) = st.settings.macros.iter_mut().find(|m| m.slot_wire_id == Some(slot)) {
                                m.hardware_ascii_fallback = clean;
                            }
                        }
                    }
                }
            }
            let mut target_profiles = vec![("global".to_string(), 0u8)];
            if let Some(pid) = profile_opt {
                if pid != "global" {
                    let idx = state().lock().unwrap().profile_hw_index(&pid);
                    target_profiles.push((pid, idx));
                }
            }
            let mut pages_read = 0usize;
            for (pid, hw_idx) in target_profiles {
                let pages = {
                    let st = state().lock().unwrap();
                    st.settings.mapping_store.build_hardware_pages(&pid, hw_idx, &st.settings.macros)
                };
                for page in pages {
                    if let Some(reply) = sess.request(VendorCommand::ReadConfig, page.address().to_vec(), 400)? {
                        if let Some(decoded) = HardwareMappingPage::decode(&reply.payload) {
                            let mut st = state().lock().unwrap();
                            let macros_copy = st.settings.macros.clone();
                            st.settings.mapping_store.apply_hardware_page(decoded, &pid, &macros_copy);
                            pages_read += 1;
                        }
                    }
                }
            }
            {
                let mut st = state().lock().unwrap();
                st.settings.save();
                st.push_log(format!("[NVS] 已从硬件回读完成（{} 页键位 + DSP/反馈/脱机宏）", pages_read));
                if st.settings.show_micro_toast {
                    st.trigger_toast("已从硬件回读配置", format!("成功同步 {} 页映射与参数", pages_read));
                }
            }
            set_sync_state(false, format!("回读完成 · 已同步 {} 页硬件配置", pages_read));
        }
        HidCommand::StartPairing => {
            set_sync_state(true, "正在下发 2.4G 接收器重新配对指令…");
            match sess.request(VendorCommand::PairingCtrl, vec![1], 800)? {
                Some(reply) if reply.payload.len() >= 2 && reply.payload[0] == 1 && reply.payload[1] == 1 => {
                    set_sync_state(false, "2.4G 配对模式已开启 · 请将遥控器靠近接收器");
                    let mut st = state().lock().unwrap();
                    st.push_log("[2.4G] 接收器已进入配对模式");
                    if st.settings.show_micro_toast {
                        st.trigger_toast("2.4G 配对已启动", "请按住遥控器双侧键靠近接收器");
                    }
                }
                _ => set_sync_state(false, "配对请求未获应答 · 请确认使用 2.4G 接收器连接"),
            }
        }
    }
    Ok(())
}

fn spawn_hid_worker() {
    thread::spawn(|| {
        while RUNNING.load(Ordering::Relaxed) {
            FORCE_RECONNECT_HID.store(false, Ordering::Release);
            if let Some(handle) = open_vibe_hid_device() {
                let Some(mut sess) = OverlappedHidSession::new(handle) else {
                    unsafe { CloseHandle(handle) };
                    thread::sleep(Duration::from_millis(800));
                    continue;
                };
                {
                    let mut st = state().lock().unwrap();
                    st.connected = true;
                    st.sync_status = "已连接实机 · 正在同步状态…".into();
                    st.push_log("[HID] 已连接 Vibe Remote 真机，建立 64B Vendor HID 通道");
                }
                notify_ui();
                refresh_audio_devices();

                let _ = sess.write_packet(&VendorPacket::new(VendorCommand::LiveInputEvent, next_seq(), vec![1]));
                let _ = sess.write_packet(&VendorPacket::new(VendorCommand::GetStatus, next_seq(), vec![]));
                let _ = sess.write_packet(&VendorPacket::new(VendorCommand::AudioDspCfg, next_seq(), vec![]));
                let _ = sess.write_packet(&VendorPacket::new(VendorCommand::FeedbackCfg, next_seq(), vec![]));

                let mut last_poll = Instant::now();
                let mut last_lease = Instant::now();
                while RUNNING.load(Ordering::Relaxed) {
                    if FORCE_RECONNECT_HID.swap(false, Ordering::AcqRel) {
                        break;
                    }
                    let sync_idx = PROFILE_SYNC_IDX.swap(0xFF, Ordering::AcqRel);
                    if sync_idx != 0xFF {
                        let _ = sess.write_packet(&VendorPacket::new(
                            VendorCommand::SetActiveProfile,
                            next_seq(),
                            vec![sync_idx],
                        ));
                    }
                    let cmd_opt = { state().lock().unwrap().hid_queue.pop_front() };
                    if let Some(cmd) = cmd_opt {
                        if execute_hid_command(&mut sess, cmd).is_err() {
                            break;
                        }
                    }
                    // Keep firmware `g_hasCompanion = true` continuously renewed (firmware watchdog is 30s).
                    // While renewed every 10s, firmware suppresses its standalone Ctrl+Win+Shift voice fallback
                    // so local GGUF / cloud / custom voice modes stay 100% conflict-free with zero manual changes.
                    if last_lease.elapsed() >= Duration::from_secs(10) {
                        last_lease = Instant::now();
                        if !sess.write_packet(&VendorPacket::new(
                            VendorCommand::LiveInputEvent,
                            next_seq(),
                            vec![1],
                        )) {
                            break;
                        }
                    }
                    if last_poll.elapsed() > Duration::from_secs(6) {
                        last_poll = Instant::now();
                        if !sess.write_packet(&VendorPacket::new(VendorCommand::GetStatus, next_seq(), vec![])) {
                            break;
                        }
                    }
                    match sess.poll_packet(35) {
                        Ok(Some(pkt)) => handle_incoming_packet(pkt),
                        Ok(None) => {}
                        Err(()) => break,
                    }
                }
                // Graceful exit: release companion lease immediately so hardware restores standalone fallback.
                if !RUNNING.load(Ordering::Relaxed) {
                    let _ = sess.write_packet(&VendorPacket::new(
                        VendorCommand::LiveInputEvent,
                        next_seq(),
                        vec![0],
                    ));
                }
                {
                    let mut st = state().lock().unwrap();
                    st.connected = false;
                    st.voice_active = false;
                    st.voice_arming = false;
                    st.sync_busy = false;
                    st.sync_status = "设备已断开 · 等待自动重连".into();
                    st.push_log("[HID] 设备断开连接，等待重新接入…");
                }
                notify_ui();
            } else {
                let mut st = state().lock().unwrap();
                let dropped = st.hid_queue.pop_front();
                if let Some(cmd) = dropped {
                    match cmd {
                        HidCommand::SetProfile(_) | HidCommand::RenewCompanionLease(_) => {}
                        _ => {
                            st.sync_busy = false;
                            st.sync_status = "离线已保存本地 · 接入硬件后可一键写入 NVS".into();
                        }
                    }
                }
                drop(st);
                thread::sleep(Duration::from_millis(650));
            }
        }
    });
}

fn handle_incoming_packet(pkt: VendorPacket) {
    match pkt.command {
        VendorCommand::GetStatus => {
            if let Some(status) = DeviceStatus::decode(&pkt.payload) {
                let mut st = state().lock().unwrap();
                st.status = status;
                st.sync_status = format!("已连接 · {} · 电量 {}%", status.mode_name(), status.battery_percent);
                drop(st);
                notify_ui();
            }
        }
        VendorCommand::AudioDspCfg => {
            if let Some(dsp) = AudioDspWire::decode(&pkt.payload) {
                state().lock().unwrap().settings.audio_dsp.apply_wire(dsp);
                notify_ui();
            }
        }
        VendorCommand::FeedbackCfg => {
            if let Some(fb) = FeedbackWire::decode(&pkt.payload) {
                let mut st = state().lock().unwrap();
                st.settings.mirror_left_hand = fb.mirror_left_hand;
                st.settings.feedback.haptic_level = fb.haptic_level;
                st.settings.feedback.led_brightness = fb.led_brightness;
                st.settings.feedback.led_rms_breath = fb.led_rms_breath;
                st.settings.meeting_mic_mode = fb.meeting_mic_mode;
                drop(st);
                notify_ui();
            }
        }
        VendorCommand::VoiceTelemetry if pkt.payload.len() >= 13 => {
            let voice_state_byte = pkt.payload[0];
            let now_active = voice_state_byte != 0;
            let (delivery_mode, transition) = {
                let mut st = state().lock().unwrap();
                let was = st.voice_active;
                let mode = st.settings.voice_delivery_mode;
                st.voice_active = now_active;
                st.voice_arming = voice_state_byte == 1;
                st.voice_hands_free = voice_state_byte == 3;
                st.voice_state_byte = voice_state_byte;
                st.last_voice_packet = Some(Instant::now());
                for i in 0..11 {
                    st.voice_bands[i] = (pkt.payload[2 + i] as f32 / 255.0_f32).clamp(0.06_f32, 1.0_f32);
                }
                let edge = if was != now_active {
                    if mode == VoiceDeliveryMode::ExternalHotkey {
                        let hk_disp = st.settings.voice_hotkey.shortcut_text();
                        st.push_log(if now_active {
                            format!("[语音] 开始说话 → 安全注入 {}", hk_disp)
                        } else {
                            "[语音] 结束说话".into()
                        });
                    }
                    Some((now_active, st.settings.voice_hotkey.clone(), st.settings.audio_dsp.auto_stop_sec as u64))
                } else {
                    None
                };
                (mode, edge)
            };
            notify_ui();
            if let Some((active, hk, max_secs)) = transition {
                match delivery_mode {
                    VoiceDeliveryMode::LocalOffline | VoiceDeliveryMode::BuiltInDirect => {
                        if active {
                            crate::voice_engine::start_direct_session(max_secs, false);
                        } else {
                            crate::voice_engine::stop_direct_session();
                        }
                    }
                    VoiceDeliveryMode::ExternalHotkey => {
                        if active {
                            focus_active_composer();
                        }
                        if hk.tap_to_toggle {
                            tap_voice_hotkey(hk);
                        } else {
                            send_voice_hotkey(&hk, active);
                        }
                    }
                }
            }
        }
        VendorCommand::LiveInputEvent if pkt.payload.len() >= 2 => {
            if let (Some(ctrl), Some(phase)) = (
                ControlId::from_wire_index(pkt.payload[0]),
                LiveInputPhase::from_u8(pkt.payload[1]),
            ) {
                {
                    let mut st = state().lock().unwrap();
                    let pressed = phase != LiveInputPhase::Released;
                    st.pulse_control(ctrl, pressed);
                }
                notify_ui();
            }
        }
        VendorCommand::MeetingMicEvent if !pkt.payload.is_empty() => {
            let enabled = pkt.payload[0] != 0;
            {
                let mut st = state().lock().unwrap();
                st.settings.meeting_mic_mode = enabled;
                st.push_log(if enabled {
                    "[音频] 遥控器开启 USB-C 会议常开麦模式"
                } else {
                    "[音频] 遥控器关闭会议常开麦模式"
                });
                if st.settings.show_micro_toast {
                    st.trigger_toast(
                        if enabled { "会议常开麦已开启" } else { "会议常开麦已关闭" },
                        "仅本次会话有效，断电自动还原",
                    );
                }
            }
            refresh_audio_devices();
            notify_ui();
        }
        VendorCommand::MacroEvent if pkt.payload.len() >= 2 => {
            let macro_id = pkt.payload[0];
            if let Some(kind) = MacroActionType::from_u8(pkt.payload[1]) {
                match kind {
                    MacroActionType::PastePhrase => trigger_prompt_macro(macro_id),
                    MacroActionType::FocusComposer => focus_active_composer(),
                    MacroActionType::TempVoiceHotkey => {
                        let hk = state().lock().unwrap().settings.voice_hotkey.clone();
                        tap_voice_hotkey(hk);
                    }
                    MacroActionType::SwitchProfile => {
                        let mut st = state().lock().unwrap();
                        let cur_idx = st
                            .profiles
                            .iter()
                            .position(|p| p.id == st.settings.active_profile_id)
                            .unwrap_or(0);
                        let next_id = st.profiles[(cur_idx + 1) % st.profiles.len()].id.clone();
                        st.select_profile_by_id(&next_id, "遥控器快捷键");
                        drop(st);
                        notify_ui();
                    }
                    MacroActionType::HoldLockNotice => {
                        let mut st = state().lock().unwrap();
                        st.status.is_hold_locked = macro_id != 0;
                        if st.settings.show_micro_toast {
                            st.trigger_toast(
                                if macro_id != 0 { "按键已锁定 (HOLD)" } else { "按键已解锁" },
                                "防误触物理锁定状态变更",
                            );
                        }
                        drop(st);
                        notify_ui();
                    }
                }
            }
        }
        _ => {}
    }
}

// MARK: - Foreground Process Watcher & Power Resume Event Loop

fn is_transient_overlay_exe(exe_name: &str) -> bool {
    let lower = exe_name.to_ascii_lowercase();
    matches!(
        lower.as_str(),
        "viberemote.exe"
            | "textinputhost.exe"
            | "ctfmon.exe"
            | "searchhost.exe"
            | "shellexperiencehost.exe"
            | "startmenuexperiencehost.exe"
            | "applicationframehost.exe"
            | "lockapp.exe"
            | "wetype.exe"
            | "wetype_service.exe"
            | "wetype_renderer.exe"
            | "wetypeupdate.exe"
            | "doubao.exe"
            | "iflyime.exe"
            | "sogoucloud.exe"
            | "sgtool.exe"
            | "baiduime.exe"
            | "wisprflow.exe"
            | "utools.exe"
            | "powertoys.powerlauncher.exe"
    ) || lower.contains("wetype")
        || lower.contains("ime")
        || lower.contains("inputhost")
}

unsafe extern "system" fn foreground_hook_proc(
    _hook: HWINEVENTHOOK,
    _event: u32,
    hwnd: HWND,
    _id_obj: i32,
    _id_child: i32,
    _thread_id: u32,
    _time: u32,
) {
    if hwnd.is_null() || IsWindowVisible(hwnd) == 0 {
        return;
    }
    // Ignore transient floating tool/IME overlays (WS_EX_TOOLWINDOW / WS_EX_NOACTIVATE / untitled popups)
    let ex_style = GetWindowLongPtrW(hwnd, GWL_EXSTYLE) as u32;
    if (ex_style & (WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE)) != 0 {
        return;
    }
    if GetWindowTextLengthW(hwnd) == 0 {
        return;
    }
    let mut pid: u32 = 0;
    GetWindowThreadProcessId(hwnd, &mut pid);
    if pid == 0 {
        return;
    }
    let proc_handle = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid);
    if proc_handle.is_null() {
        return;
    }
    let mut name_buf = [0u16; 512];
    let mut len = name_buf.len() as u32;
    let ok = QueryFullProcessImageNameW(proc_handle, 0, name_buf.as_mut_ptr(), &mut len);
    CloseHandle(proc_handle);
    if ok == 0 || len == 0 {
        return;
    }
    let full = OsString::from_wide(&name_buf[..len as usize]).to_string_lossy().into_owned();
    let exe_name = full.rsplit('\\').next().unwrap_or(&full).to_string();
    if is_transient_overlay_exe(&exe_name) {
        return;
    }

    {
        let mut st = state().lock().unwrap();
        st.active_exe = exe_name.clone();
        st.record_recent_exe(&exe_name);
        if st.settings.auto_switch_profile {
            if let Some(app) = st.match_integration_for_process(&exe_name).cloned() {
                if app.auto_switch_profile {
                    st.select_profile_by_id(&app.profile_id, &format!("前台 {}", app.name));
                }
            } else {
                let matched_id = match_profile_for_process(&st.profiles, &exe_name).id.clone();
                st.select_profile_by_id(&matched_id, &format!("前台 {}", exe_name));
            }
        }
    }
    notify_ui();
}

unsafe extern "system" fn power_wnd_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_POWERBROADCAST_MSG => {
            if wparam == PBT_APMRESUMEAUTOMATIC_VAL || wparam == PBT_APMRESUMESUSPEND_VAL {
                FORCE_RECONNECT_HID.store(true, Ordering::Release);
                if let Some(shared) = STATE.get() {
                    let mut st = shared.lock().unwrap();
                    st.push_log("[电源] 检测到系统唤醒，主动重建 HID 通道并刷新音频设备…");
                }
                refresh_audio_devices();
                notify_ui();
            }
            1
        }
        WM_DESTROY => {
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

pub fn start_background_services(shared: SharedState, notify_cb: Arc<dyn Fn() + Send + Sync>) {
    let _ = STATE.set(shared);
    let _ = NOTIFY_CB.set(notify_cb);

    refresh_audio_devices();
    spawn_hid_worker();

    // Hidden message-only host window for SetWinEventHook + WM_POWERBROADCAST sleep/wake recovery
    thread::spawn(|| unsafe {
        let hinst = GetModuleHandleW(null());
        let cls_name = to_wide("VibeRemoteEventHostWnd");
        let wc = WNDCLASSW {
            style: 0,
            lpfnWndProc: Some(power_wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: null_mut(),
            hCursor: null_mut(),
            hbrBackground: null_mut(),
            lpszMenuName: null(),
            lpszClassName: cls_name.as_ptr(),
        };
        RegisterClassW(&wc);

        let title = to_wide("VibeRemoteEventHost");
        let _hwnd = CreateWindowExW(
            0,
            cls_name.as_ptr(),
            title.as_ptr(),
            WS_OVERLAPPEDWINDOW,
            0,
            0,
            0,
            0,
            null_mut(),
            null_mut(),
            hinst,
            null::<CREATESTRUCTW>() as *const _,
        );

        let hook = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            null_mut(),
            Some(foreground_hook_proc),
            0,
            0,
            WINEVENT_OUTOFCONTEXT,
        );
        let fg = GetForegroundWindow();
        if !fg.is_null() {
            foreground_hook_proc(hook, EVENT_SYSTEM_FOREGROUND, fg, 0, 0, 0, 0);
        }

        let mut msg: MSG = zeroed();
        while GetMessageW(&mut msg, null_mut(), 0, 0) > 0 {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        if !hook.is_null() {
            UnhookWinEvent(hook);
        }
        let _ = BOOL::default();
    });
}
