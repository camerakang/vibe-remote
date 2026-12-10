//! Native Windows 10/11 system tray, HID transport, foreground app profile switcher,
//! SendInput voice hotkey bridge, lossless Unicode clipboard macro engine, and Win32 settings window.

#![cfg(windows)]

use crate::profiles::{
    built_in_profiles, match_profile_for_process, VoiceHotkeyWin, WinProfile, WinSettings,
};
use crate::protocol::{
    DeviceStatus, VendorCommand, VendorPacket, VIBE_PACKET_SIZE, VIBE_PID_DONGLE, VIBE_PID_WIRED,
    VIBE_USAGE_PAGE, VIBE_VID,
};
use std::ffi::OsString;
use std::mem::{size_of, zeroed};
use std::os::windows::ffi::{OsStrExt, OsStringExt};
use std::ptr::{null, null_mut};
use std::sync::atomic::{AtomicBool, AtomicU8, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::thread;
use std::time::Duration;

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
    INVALID_HANDLE_VALUE, LPARAM, LRESULT, WPARAM,
};
use windows_sys::Win32::Graphics::Gdi::{
    GetStockObject, COLOR_WINDOW, DEFAULT_GUI_FONT, HBRUSH,
};
use windows_sys::Win32::Storage::FileSystem::{
    CreateFileW, ReadFile, WriteFile, FILE_ATTRIBUTE_NORMAL, FILE_SHARE_READ, FILE_SHARE_WRITE,
    OPEN_EXISTING,
};
use windows_sys::Win32::System::DataExchange::{
    CloseClipboard, EmptyClipboard, GetClipboardData, OpenClipboard, SetClipboardData,
};
use windows_sys::Win32::System::LibraryLoader::GetModuleHandleW;
use windows_sys::Win32::System::Memory::{GlobalAlloc, GlobalLock, GlobalUnlock, GMEM_MOVEABLE};
use windows_sys::Win32::System::Registry::{
    RegCloseKey, RegDeleteValueW, RegOpenKeyExW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
    KEY_SET_VALUE, REG_SZ,
};
use windows_sys::Win32::System::Threading::{
    OpenProcess, QueryFullProcessImageNameW, PROCESS_QUERY_LIMITED_INFORMATION,
};
use windows_sys::Win32::UI::Accessibility::{SetWinEventHook, UnhookWinEvent, HWINEVENTHOOK};
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VK_CONTROL,
    VK_LWIN, VK_MENU, VK_RETURN, VK_SHIFT,
};
use windows_sys::Win32::UI::Shell::{
    Shell_NotifyIconW, NIF_ICON, NIF_MESSAGE, NIF_TIP, NIM_ADD, NIM_DELETE, NIM_MODIFY,
    NOTIFYICONDATAW,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    AppendMenuW, CreatePopupMenu, CreateWindowExW, DefWindowProcW, DestroyMenu, DestroyWindow,
    DispatchMessageW, GetCursorPos, GetForegroundWindow, GetMessageW, GetWindowThreadProcessId,
    LoadIconW, PostQuitMessage, RegisterClassW, SendMessageW, SetForegroundWindow, ShowWindow,
    TrackPopupMenu, TranslateMessage, CREATESTRUCTW, CW_USEDEFAULT, ES_MULTILINE, ES_READONLY,
    EVENT_SYSTEM_FOREGROUND, IDI_APPLICATION, MF_CHECKED, MF_GRAYED, MF_POPUP, MF_SEPARATOR,
    MF_STRING, MF_UNCHECKED, MSG, SW_HIDE, SW_SHOW, TPM_BOTTOMALIGN, TPM_LEFTALIGN,
    WINEVENT_OUTOFCONTEXT, WM_APP, WM_CLOSE, WM_COMMAND, WM_DESTROY, WM_RBUTTONUP, WM_SETFONT,
    WM_LBUTTONDBLCLK, WNDCLASSW, WS_CHILD, WS_OVERLAPPEDWINDOW, WS_VISIBLE, WS_VSCROLL,
};

const WM_TRAYICON: u32 = WM_APP + 1;
const IDM_OPEN_SETTINGS: usize = 1001;
const IDM_TOGGLE_MIRROR: usize = 1002;
const IDM_TOGGLE_MEETING: usize = 1003;
const IDM_TOGGLE_AUTO_SWITCH: usize = 1004;
const IDM_TOGGLE_LOGIN: usize = 1005;
const IDM_QUIT: usize = 1099;
const IDM_PROFILE_BASE: usize = 2000;
const IDM_VOICE_BASE: usize = 3000;
const CF_UNICODETEXT_FMT: u32 = 13;

struct AppState {
    settings: WinSettings,
    profiles: Vec<WinProfile>,
    connected: bool,
    status: DeviceStatus,
    active_exe: String,
    voice_active: bool,
    tx_seq: u8,
    pending_profile_idx: Option<u8>,
}

static STATE: OnceLock<Arc<Mutex<AppState>>> = OnceLock::new();
static RUNNING: AtomicBool = AtomicBool::new(true);
static TRAY_HWND: OnceLock<isize> = OnceLock::new();
static EDIT_HWND: OnceLock<Mutex<isize>> = OnceLock::new();
static PROFILE_SYNC_IDX: AtomicU8 = AtomicU8::new(0xFF);

fn to_wide(s: &str) -> Vec<u16> {
    std::ffi::OsStr::new(s).encode_wide().chain(Some(0)).collect()
}

fn state() -> &'static Arc<Mutex<AppState>> {
    STATE.get().expect("AppState initialized")
}

// MARK: - Voice Hotkey & Clipboard Macro Injection (Win32 SendInput + Clipboard)

fn make_key_input(vk: u16, up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: vk,
                wScan: 0,
                dwFlags: if up { KEYEVENTF_KEYUP } else { 0 },
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

fn send_voice_hotkey(hk: &VoiceHotkeyWin, down: bool) {
    let mut inputs = Vec::with_capacity(8);
    if down {
        if hk.win { inputs.push(make_key_input(VK_LWIN, false)); }
        if hk.ctrl { inputs.push(make_key_input(VK_CONTROL, false)); }
        if hk.shift { inputs.push(make_key_input(VK_SHIFT, false)); }
        if hk.alt && hk.vk_code != 0xA5 { inputs.push(make_key_input(VK_MENU, false)); }
        inputs.push(make_key_input(hk.vk_code, false));
    } else {
        inputs.push(make_key_input(hk.vk_code, true));
        if hk.alt && hk.vk_code != 0xA5 { inputs.push(make_key_input(VK_MENU, true)); }
        if hk.shift { inputs.push(make_key_input(VK_SHIFT, true)); }
        if hk.ctrl { inputs.push(make_key_input(VK_CONTROL, true)); }
        if hk.win { inputs.push(make_key_input(VK_LWIN, true)); }
    }
    unsafe {
        SendInput(inputs.len() as u32, inputs.as_ptr(), size_of::<INPUT>() as i32);
    }
}

fn tap_voice_hotkey(hk: VoiceHotkeyWin) {
    send_voice_hotkey(&hk, true);
    thread::spawn(move || {
        thread::sleep(Duration::from_millis(35));
        send_voice_hotkey(&hk, false);
    });
}

fn clipboard_get_text() -> Option<String> {
    unsafe {
        if OpenClipboard(null_mut()) == 0 {
            return None;
        }
        let h = GetClipboardData(CF_UNICODETEXT_FMT);
        let result = if !h.is_null() {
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
        result
    }
}

fn clipboard_set_text(text: &str) -> bool {
    let wide = to_wide(text);
    let bytes = wide.len() * size_of::<u16>();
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
            SetClipboardData(CF_UNICODETEXT_FMT, hmem);
        }
        CloseClipboard();
        true
    }
}

fn trigger_prompt_macro(slot_id: u8) {
    let macro_opt = {
        let st = state().lock().unwrap();
        st.settings.macros.iter().find(|m| m.slot_wire_id == slot_id).cloned()
    };
    let Some(m) = macro_opt else { return };
    thread::spawn(move || {
        let saved = clipboard_get_text();
        if !clipboard_set_text(&m.full_prompt) {
            return;
        }
        // Ctrl + V
        let paste = [
            make_key_input(VK_CONTROL, false),
            make_key_input(0x56, false),
            make_key_input(0x56, true),
            make_key_input(VK_CONTROL, true),
        ];
        unsafe {
            SendInput(paste.len() as u32, paste.as_ptr(), size_of::<INPUT>() as i32);
        }
        if m.auto_send_enter {
            thread::sleep(Duration::from_millis(45));
            let enter = [make_key_input(VK_RETURN, false), make_key_input(VK_RETURN, true)];
            unsafe {
                SendInput(enter.len() as u32, enter.as_ptr(), size_of::<INPUT>() as i32);
            }
        }
        thread::sleep(Duration::from_millis(180));
        if let Some(orig) = saved {
            clipboard_set_text(&orig);
        }
    });
}

// MARK: - Launch at Login (HKCU Run Registry Key)

fn set_launch_at_login(enabled: bool) {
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
                        (wide.len() * size_of::<u16>()) as u32,
                    );
                }
            } else {
                RegDeleteValueW(hkey, val_name.as_ptr());
            }
            RegCloseKey(hkey);
        }
    }
}

// MARK: - Native Win32 HID Transport Thread (hid.dll + setupapi.dll)

fn open_vibe_hid_device() -> Option<HANDLE> {
    unsafe {
        let mut hid_guid: GUID = zeroed();
        HidD_GetHidGuid(&mut hid_guid);
        let devs = SetupDiGetClassDevsW(
            &hid_guid,
            null(),
            null_mut(),
            DIGCF_PRESENT | DIGCF_DEVICEINTERFACE,
        );
        if devs == INVALID_HANDLE_VALUE as isize {
            return None;
        }

        let mut idx: u32 = 0;
        let mut found: Option<HANDLE> = None;
        loop {
            let mut iface: SP_DEVICE_INTERFACE_DATA = zeroed();
            iface.cbSize = size_of::<SP_DEVICE_INTERFACE_DATA>() as u32;
            if SetupDiEnumDeviceInterfaces(devs, null(), &hid_guid, idx, &mut iface) == 0 {
                break;
            }
            idx += 1;

            let mut req_size: u32 = 0;
            SetupDiGetDeviceInterfaceDetailW(devs, &iface, null_mut(), 0, &mut req_size, null_mut());
            if req_size == 0 {
                continue;
            }

            let mut detail_buf = vec![0u8; req_size as usize];
            let detail = detail_buf.as_mut_ptr() as *mut SP_DEVICE_INTERFACE_DETAIL_DATA_W;
            (*detail).cbSize = size_of::<SP_DEVICE_INTERFACE_DETAIL_DATA_W>() as u32;
            if SetupDiGetDeviceInterfaceDetailW(devs, &iface, detail, req_size, null_mut(), null_mut()) == 0 {
                continue;
            }

            let path_ptr = (*detail).DevicePath.as_ptr();
            let handle = CreateFileW(
                path_ptr,
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                null(),
                OPEN_EXISTING,
                FILE_ATTRIBUTE_NORMAL,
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
        SetupDiDestroyDeviceInfoList(devs);
        found
    }
}

fn write_hid_packet(handle: HANDLE, pkt: &VendorPacket) {
    if let Ok(frame) = pkt.encode() {
        let mut written: u32 = 0;
        unsafe {
            WriteFile(handle, frame.as_ptr(), frame.len() as u32, &mut written, null_mut());
        }
    }
}

fn spawn_hid_worker() {
    thread::spawn(|| {
        while RUNNING.load(Ordering::Relaxed) {
            if let Some(handle) = open_vibe_hid_device() {
                {
                    let mut st = state().lock().unwrap();
                    st.connected = true;
                    st.tx_seq = st.tx_seq.wrapping_add(1);
                    let seq = st.tx_seq;
                    write_hid_packet(handle, &VendorPacket::new(VendorCommand::GetStatus, seq, vec![]));
                }
                refresh_settings_text();

                let mut buf = [0u8; VIBE_PACKET_SIZE + 1];
                while RUNNING.load(Ordering::Relaxed) {
                    let pending_idx = PROFILE_SYNC_IDX.swap(0xFF, Ordering::AcqRel);
                    if pending_idx != 0xFF {
                        let seq = {
                            let mut st = state().lock().unwrap();
                            st.tx_seq = st.tx_seq.wrapping_add(1);
                            st.tx_seq
                        };
                        write_hid_packet(
                            handle,
                            &VendorPacket::new(VendorCommand::SetActiveProfile, seq, vec![pending_idx]),
                        );
                    }

                    let mut read_bytes: u32 = 0;
                    let ok = unsafe {
                        ReadFile(handle, buf.as_mut_ptr(), VIBE_PACKET_SIZE as u32, &mut read_bytes, null_mut())
                    };
                    if ok == 0 {
                        let _ = unsafe { GetLastError() };
                        break;
                    }
                    if read_bytes as usize == VIBE_PACKET_SIZE {
                        if let Ok(pkt) = VendorPacket::decode(&buf[..VIBE_PACKET_SIZE]) {
                            handle_incoming_packet(pkt);
                        }
                    }
                }

                unsafe { CloseHandle(handle) };
                {
                    let mut st = state().lock().unwrap();
                    st.connected = false;
                    if st.voice_active {
                        let hk = st.settings.voice_hotkey.clone();
                        st.voice_active = false;
                        if !hk.tap_to_toggle {
                            send_voice_hotkey(&hk, false);
                        }
                    }
                }
                refresh_settings_text();
            } else {
                thread::sleep(Duration::from_millis(1200));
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
                drop(st);
                refresh_settings_text();
            }
        }
        VendorCommand::VoiceTelemetry if pkt.payload.len() >= 13 => {
            let now_active = pkt.payload[0] != 0;
            let action = {
                let mut st = state().lock().unwrap();
                let was = st.voice_active;
                st.voice_active = now_active;
                if was != now_active {
                    Some((now_active, st.settings.voice_hotkey.clone()))
                } else {
                    None
                }
            };
            if let Some((active, hk)) = action {
                if hk.tap_to_toggle {
                    tap_voice_hotkey(hk);
                } else {
                    send_voice_hotkey(&hk, active);
                }
            }
        }
        VendorCommand::MacroEvent if pkt.payload.len() >= 2 => {
            let macro_id = pkt.payload[0];
            let action_type = pkt.payload[1];
            if action_type == 0 {
                trigger_prompt_macro(macro_id);
            }
        }
        _ => {}
    }
}

// MARK: - Foreground Process Watcher (Auto Profile Switching <5ms)

unsafe extern "system" fn foreground_hook_proc(
    _hook: HWINEVENTHOOK,
    _event: u32,
    hwnd: HWND,
    _id_obj: i32,
    _id_child: i32,
    _thread_id: u32,
    _time: u32,
) {
    if hwnd.is_null() {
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
    if exe_name.eq_ignore_ascii_case("VibeRemote.exe") {
        return;
    }

    let mut changed = false;
    {
        let mut st = state().lock().unwrap();
        st.active_exe = exe_name.clone();
        if st.settings.auto_switch_profile {
            let matched_id = match_profile_for_process(&st.profiles, &exe_name).id.clone();
            let hw_idx = match_profile_for_process(&st.profiles, &exe_name).hardware_index;
            if st.settings.active_profile_id != matched_id {
                st.settings.active_profile_id = matched_id;
                st.pending_profile_idx = Some(hw_idx);
                PROFILE_SYNC_IDX.store(hw_idx, Ordering::Release);
                changed = true;
            }
        }
    }
    if changed {
        refresh_settings_text();
    }
}

// MARK: - Settings Summary Text & Native Win32 Window + System Tray

fn build_overview_text() -> String {
    let st = state().lock().unwrap();
    let prof = st
        .profiles
        .iter()
        .find(|p| p.id == st.settings.active_profile_id)
        .unwrap_or(&st.profiles[0]);
    let conn = if st.connected {
        format!("已连接 ({} · 电量 {}%)", st.status.mode_name(), st.status.battery_percent)
    } else {
        "未检测到真机（待机/模拟状态，插上 2.4G 接收器或 Type-C 线即自动连接）".to_string()
    };

    let mut out = String::new();
    out.push_str("Vibe Remote Companion for Windows v1.0.0\r\n");
    out.push_str("============================================================\r\n");
    out.push_str(&format!("设备状态：{}\r\n", conn));
    out.push_str(&format!("当前键位 Profile：{}  (前台进程：{})\r\n", prof.name, st.active_exe));
    out.push_str(&format!("语音听写热键：{}\r\n", st.settings.voice_hotkey.display));
    out.push_str(&format!(
        "左手镜像：{}  |  会议常开麦：{}  |  自动切层：{}  |  开机自启：{}\r\n\r\n",
        if st.settings.mirror_left_hand { "开" } else { "关" },
        if st.settings.meeting_mic_mode { "开" } else { "关" },
        if st.settings.auto_switch_profile { "开" } else { "关" },
        if st.settings.launch_at_login { "开" } else { "关" },
    ));
    out.push_str("【当前 Profile 按键映射（Layer 0 + Fn）】\r\n");
    for (k, v) in &prof.bindings {
        out.push_str(&format!("  • {:<14} {}\r\n", k, v));
    }
    out.push_str("\r\n提示：右键点击任务栏右下角托盘图标可快速切换 6 大软件 Profile、语音热键、左手镜像与开机自启。\r\n");
    out.push_str(&format!("配置文件位置：{}\r\n", WinSettings::config_path().display()));
    out
}

fn refresh_settings_text() {
    if let Some(lock) = EDIT_HWND.get() {
        let hwnd = *lock.lock().unwrap() as HWND;
        if !hwnd.is_null() {
            let wide = to_wide(&build_overview_text());
            unsafe {
                windows_sys::Win32::UI::WindowsAndMessaging::SetWindowTextW(hwnd, wide.as_ptr());
            }
        }
    }
}

fn show_tray_menu(hwnd: HWND) {
    unsafe {
        let menu = CreatePopupMenu();
        let st = state().lock().unwrap();
        let header = to_wide(&format!(
            "Vibe Remote · {}",
            if st.connected { format!("已连接 {}%", st.status.battery_percent) } else { "待机中".into() }
        ));
        AppendMenuW(menu, MF_STRING | MF_GRAYED, 0, header.as_ptr());
        AppendMenuW(menu, MF_SEPARATOR, 0, null());

        // Profile submenu
        let prof_sub = CreatePopupMenu();
        for (i, p) in st.profiles.iter().enumerate() {
            let flag = if p.id == st.settings.active_profile_id { MF_CHECKED } else { MF_UNCHECKED };
            let title = to_wide(&p.name);
            AppendMenuW(prof_sub, MF_STRING | flag, IDM_PROFILE_BASE + i, title.as_ptr());
        }
        let prof_lbl = to_wide("切换应用 Profile");
        AppendMenuW(menu, MF_POPUP, prof_sub as usize, prof_lbl.as_ptr());

        // Voice hotkey submenu
        let voice_sub = CreatePopupMenu();
        for (i, v) in VoiceHotkeyWin::presets().iter().enumerate() {
            let flag = if v.vk_code == st.settings.voice_hotkey.vk_code && v.win == st.settings.voice_hotkey.win {
                MF_CHECKED
            } else {
                MF_UNCHECKED
            };
            let title = to_wide(&v.display);
            AppendMenuW(voice_sub, MF_STRING | flag, IDM_VOICE_BASE + i, title.as_ptr());
        }
        let voice_lbl = to_wide("语音听写热键");
        AppendMenuW(menu, MF_POPUP, voice_sub as usize, voice_lbl.as_ptr());

        let auto_lbl = to_wide("按前台软件自动切层");
        AppendMenuW(menu, MF_STRING | if st.settings.auto_switch_profile { MF_CHECKED } else { MF_UNCHECKED }, IDM_TOGGLE_AUTO_SWITCH, auto_lbl.as_ptr());

        let mir_lbl = to_wide("左手镜像模式");
        AppendMenuW(menu, MF_STRING | if st.settings.mirror_left_hand { MF_CHECKED } else { MF_UNCHECKED }, IDM_TOGGLE_MIRROR, mir_lbl.as_ptr());

        let meet_lbl = to_wide("会议常开麦模式");
        AppendMenuW(menu, MF_STRING | if st.settings.meeting_mic_mode { MF_CHECKED } else { MF_UNCHECKED }, IDM_TOGGLE_MEETING, meet_lbl.as_ptr());

        let login_lbl = to_wide("开机自动启动");
        AppendMenuW(menu, MF_STRING | if st.settings.launch_at_login { MF_CHECKED } else { MF_UNCHECKED }, IDM_TOGGLE_LOGIN, login_lbl.as_ptr());

        drop(st);

        AppendMenuW(menu, MF_SEPARATOR, 0, null());
        let open_lbl = to_wide("打开 Vibe Remote 键位与状态窗口");
        AppendMenuW(menu, MF_STRING, IDM_OPEN_SETTINGS, open_lbl.as_ptr());
        let quit_lbl = to_wide("退出 Vibe Remote");
        AppendMenuW(menu, MF_STRING, IDM_QUIT, quit_lbl.as_ptr());

        let mut pt = zeroed();
        GetCursorPos(&mut pt);
        SetForegroundWindow(hwnd);
        TrackPopupMenu(menu, TPM_LEFTALIGN | TPM_BOTTOMALIGN, pt.x, pt.y, 0, hwnd, null());
        DestroyMenu(menu);
    }
}

unsafe extern "system" fn wnd_proc(hwnd: HWND, msg: u32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
    match msg {
        WM_TRAYICON => {
            let ev = (lparam & 0xFFFF) as u32;
            if ev == WM_RBUTTONUP {
                show_tray_menu(hwnd);
            } else if ev == WM_LBUTTONDBLCLK {
                ShowWindow(hwnd, SW_SHOW);
                SetForegroundWindow(hwnd);
                refresh_settings_text();
            }
            0
        }
        WM_COMMAND => {
            let cmd = wparam & 0xFFFF;
            if cmd == IDM_OPEN_SETTINGS {
                ShowWindow(hwnd, SW_SHOW);
                SetForegroundWindow(hwnd);
                refresh_settings_text();
            } else if cmd == IDM_TOGGLE_MIRROR {
                let mut st = state().lock().unwrap();
                st.settings.mirror_left_hand = !st.settings.mirror_left_hand;
                st.settings.save();
                drop(st);
                refresh_settings_text();
            } else if cmd == IDM_TOGGLE_MEETING {
                let mut st = state().lock().unwrap();
                st.settings.meeting_mic_mode = !st.settings.meeting_mic_mode;
                st.settings.save();
                drop(st);
                refresh_settings_text();
            } else if cmd == IDM_TOGGLE_AUTO_SWITCH {
                let mut st = state().lock().unwrap();
                st.settings.auto_switch_profile = !st.settings.auto_switch_profile;
                st.settings.save();
                drop(st);
                refresh_settings_text();
            } else if cmd == IDM_TOGGLE_LOGIN {
                let enabled = {
                    let mut st = state().lock().unwrap();
                    st.settings.launch_at_login = !st.settings.launch_at_login;
                    st.settings.save();
                    st.settings.launch_at_login
                };
                set_launch_at_login(enabled);
                refresh_settings_text();
            } else if cmd >= IDM_PROFILE_BASE && cmd < IDM_PROFILE_BASE + 32 {
                let idx = cmd - IDM_PROFILE_BASE;
                let mut st = state().lock().unwrap();
                if let Some((pid, hw_idx)) = st.profiles.get(idx).map(|p| (p.id.clone(), p.hardware_index)) {
                    st.settings.active_profile_id = pid;
                    PROFILE_SYNC_IDX.store(hw_idx, Ordering::Release);
                    st.settings.save();
                }
                drop(st);
                refresh_settings_text();
            } else if cmd >= IDM_VOICE_BASE && cmd < IDM_VOICE_BASE + 16 {
                let idx = cmd - IDM_VOICE_BASE;
                let presets = VoiceHotkeyWin::presets();
                if let Some(hk) = presets.get(idx) {
                    let mut st = state().lock().unwrap();
                    st.settings.voice_hotkey = hk.clone();
                    st.settings.save();
                    drop(st);
                    refresh_settings_text();
                }
            } else if cmd == IDM_QUIT {
                RUNNING.store(false, Ordering::Relaxed);
                DestroyWindow(hwnd);
            }
            0
        }
        WM_CLOSE => {
            // Minimize to system tray instead of exiting
            ShowWindow(hwnd, SW_HIDE);
            0
        }
        WM_DESTROY => {
            let mut nid: NOTIFYICONDATAW = zeroed();
            nid.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
            nid.hWnd = hwnd;
            nid.uID = 1;
            Shell_NotifyIconW(NIM_DELETE, &nid);
            PostQuitMessage(0);
            0
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

pub fn run_windows_app(start_background: bool) {
    let settings = WinSettings::load();
    let profiles = built_in_profiles();
    let _ = STATE.set(Arc::new(Mutex::new(AppState {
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
        active_exe: "T3-Code.exe".into(),
        voice_active: false,
        tx_seq: 0,
        pending_profile_idx: None,
    })));
    let _ = EDIT_HWND.set(Mutex::new(0));

    unsafe {
        let hinst = GetModuleHandleW(null());
        let cls_name = to_wide("VibeRemoteCompanionWnd");
        let wc = WNDCLASSW {
            style: 0,
            lpfnWndProc: Some(wnd_proc),
            cbClsExtra: 0,
            cbWndExtra: 0,
            hInstance: hinst,
            hIcon: LoadIconW(null_mut(), IDI_APPLICATION),
            hCursor: null_mut(),
            hbrBackground: (COLOR_WINDOW + 1) as HBRUSH,
            lpszMenuName: null(),
            lpszClassName: cls_name.as_ptr(),
        };
        RegisterClassW(&wc);

        let title = to_wide("Vibe Remote Companion (Windows)");
        let hwnd = CreateWindowExW(
            0,
            cls_name.as_ptr(),
            title.as_ptr(),
            WS_OVERLAPPEDWINDOW,
            CW_USEDEFAULT,
            CW_USEDEFAULT,
            760,
            560,
            null_mut(),
            null_mut(),
            hinst,
            null::<CREATESTRUCTW>() as *const _,
        );
        let _ = TRAY_HWND.set(hwnd as isize);

        // Read-only multiline status & keymap overview control
        let edit_cls = to_wide("EDIT");
        let edit_hwnd = CreateWindowExW(
            0,
            edit_cls.as_ptr(),
            null(),
            WS_CHILD | WS_VISIBLE | WS_VSCROLL | ES_MULTILINE as u32 | ES_READONLY as u32,
            16,
            16,
            710,
            488,
            hwnd,
            null_mut(),
            hinst,
            null(),
        );
        let font = GetStockObject(DEFAULT_GUI_FONT);
        SendMessageW(edit_hwnd, WM_SETFONT, font as WPARAM, 1);
        *EDIT_HWND.get().unwrap().lock().unwrap() = edit_hwnd as isize;
        refresh_settings_text();

        // Install system tray icon
        let mut nid: NOTIFYICONDATAW = zeroed();
        nid.cbSize = size_of::<NOTIFYICONDATAW>() as u32;
        nid.hWnd = hwnd;
        nid.uID = 1;
        nid.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP;
        nid.uCallbackMessage = WM_TRAYICON;
        nid.hIcon = LoadIconW(null_mut(), IDI_APPLICATION);
        let tip = to_wide("Vibe Remote Companion");
        for (i, &c) in tip.iter().take(nid.szTip.len() - 1).enumerate() {
            nid.szTip[i] = c;
        }
        Shell_NotifyIconW(NIM_ADD, &nid);
        let _ = Shell_NotifyIconW(NIM_MODIFY, &nid);

        // Hook foreground window changes for <5ms auto-profile switching
        let hook = SetWinEventHook(
            EVENT_SYSTEM_FOREGROUND,
            EVENT_SYSTEM_FOREGROUND,
            null_mut(),
            Some(foreground_hook_proc),
            0,
            0,
            WINEVENT_OUTOFCONTEXT,
        );
        // Seed initial foreground window
        let fg = GetForegroundWindow();
        if !fg.is_null() {
            foreground_hook_proc(hook, EVENT_SYSTEM_FOREGROUND, fg, 0, 0, 0, 0);
        }

        spawn_hid_worker();

        if !start_background {
            ShowWindow(hwnd, SW_SHOW);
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
    }
}
