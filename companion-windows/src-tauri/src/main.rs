#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

use std::sync::{Arc, Mutex};
use vibe_remote_lib::mic_guard::{MicDevice, MicGuardPolicy};
use vibe_remote_lib::profiles::{
    built_in_profiles, match_profile_for_process, ButtonMappingStore, ControlId, KeyAction,
    MappingLayer, PromptMacroWin, TriggerKind,
};
use vibe_remote_lib::protocol::{
    crc16_ccitt, is_valid_hardware_ascii, AudioDspWire, DeviceStatus, FeedbackWire, HardwareAction,
    HardwareMappingPage, PttMode, VendorCommand, VendorPacket,
};
use vibe_remote_lib::state::AppState;
use vibe_remote_lib::voice_engine::{build_asr_multipart, encode_wav_16k_mono, parse_asr_response};
use vibe_remote_lib::local_asr::{
    catalog_by_id, detected_gpu_summary, ensure_backends_initialized, is_gpu_available,
    model_download_url, MODEL_CATALOG,
};

fn run_self_test() -> i32 {
    let mut passed = 0;
    let mut failed = 0;

    let mut check = |cond: bool, msg: &str| {
        if cond {
            passed += 1;
            println!("  [PASS] {}", msg);
        } else {
            failed += 1;
            eprintln!("  [FAIL] {}", msg);
        }
    };

    check(crc16_ccitt(b"123456789") == 0x29B1, "CRC16-CCITT '123456789' == 0x29B1");

    let status_payload = vec![0x01, 0x02, 0x03, 0x01, 0x00, 0x04, 0x57, 0x01, 0x01, 0x02, 0x01, 0x0B, 0xD0, 0x00];
    let wire = VendorPacket::new(VendorCommand::GetStatus, 0x2A, status_payload).encode().unwrap();
    check(((wire[62] as u16) | ((wire[63] as u16) << 8)) == 0x98E9, "64B GET_STATUS golden CRC == 0x98E9");
    let decoded = VendorPacket::decode(&wire).unwrap();
    let st = DeviceStatus::decode(&decoded.payload).unwrap();
    check(st.battery_percent == 87 && st.rssi_dbm == -48, "DeviceStatus decode battery=87 rssi=-48");

    let dsp = AudioDspWire {
        mic_gain_db: 12,
        soft_mute_ms: 25,
        release_declick_ms: 18,
        tail_hold_ms: 160,
        ptt_mode: PttMode::SmartToggle,
        auto_stop_sec: 600,
    };
    let dsp_bytes = dsp.encode();
    let wire_dsp = VendorPacket::new(VendorCommand::AudioDspCfg, 7, dsp_bytes.to_vec()).encode().unwrap();
    check(
        ((wire_dsp[62] as u16) | ((wire_dsp[63] as u16) << 8)) == 0x1EB2
            && AudioDspWire::decode(&dsp_bytes) == Some(dsp),
        "64B AUDIO_DSP_CFG golden CRC == 0x1EB2 & AudioDspWire roundtrip",
    );

    let fb = FeedbackWire {
        mirror_left_hand: true,
        haptic_level: 3,
        led_brightness: 80,
        led_rms_breath: true,
        meeting_mic_mode: true,
    };
    let fb_bytes = fb.encode();
    let wire_fb = VendorPacket::new(VendorCommand::FeedbackCfg, 8, fb_bytes.to_vec()).encode().unwrap();
    check(
        ((wire_fb[62] as u16) | ((wire_fb[63] as u16) << 8)) == 0xF6DD
            && FeedbackWire::decode(&fb_bytes) == Some(fb),
        "64B FEEDBACK_CFG golden CRC == 0xF6DD & FeedbackWire roundtrip",
    );

    let hw_act = HardwareAction::parse_shortcut("Ctrl+Shift+P");
    check(
        hw_act == Some(HardwareAction::new(1, 0x03, 19))
            && hw_act.and_then(|a| a.format_shortcut()).as_deref() == Some("Ctrl+Shift+P"),
        "HardwareAction parse_shortcut/format_shortcut ('Ctrl+Shift+P')",
    );
    let hw_page = HardwareMappingPage {
        profile: 1,
        layer: 0,
        control: 9,
        actions: [
            hw_act.unwrap(),
            HardwareAction::INHERIT,
            HardwareAction::DISABLED,
        ],
    };
    check(
        HardwareMappingPage::decode(&hw_page.encode()) == Some(hw_page),
        "HardwareMappingPage 12B encode/decode roundtrip",
    );

    let mut store = ButtonMappingStore::default();
    let macros = PromptMacroWin::defaults();
    store.set_action(
        "t3code",
        MappingLayer::Layer0,
        ControlId::K4,
        TriggerKind::Single,
        false,
        KeyAction::shortcut("测试命令", "Ctrl+Shift+P"),
    );
    let pages = store.build_hardware_pages("t3code", 1, &macros);
    let mut fresh_store = ButtonMappingStore::default();
    for page in pages {
        fresh_store.apply_hardware_page(page, "t3code", &macros);
    }
    let restored = fresh_store.action(
        "t3code",
        MappingLayer::Layer0,
        ControlId::K4,
        TriggerKind::Single,
        false,
    );
    check(
        store.is_overridden("t3code", MappingLayer::Layer0, ControlId::K4, TriggerKind::Single, false)
            && restored.shortcut_display.as_deref() == Some("Ctrl+Shift+P")
            && ControlId::K3.mirrored().mirrored() == ControlId::K3,
        "ButtonMappingStore override + NVS HardwareMappingPage roundtrip + handedness mirror",
    );

    let mut mic_policy = MicGuardPolicy::default();
    let desk_mic = MicDevice { id: "winmm-0".into(), name: "Realtek Microphone Array".into() };
    let vibe_mic = MicDevice { id: "winmm-1".into(), name: "Vibe Remote Mic".into() };
    let mic_list = vec![desk_mic.clone(), vibe_mic.clone()];
    let r0 = mic_policy.on_default_changed(Some(&desk_mic), &mic_list, true, false);
    let r1 = mic_policy.on_default_changed(Some(&vibe_mic), &mic_list, true, false);
    let r2 = mic_policy.on_default_changed(Some(&vibe_mic), &mic_list, true, true);
    check(
        r0.is_none() && r1.as_deref() == Some("winmm-0") && r2.is_none(),
        "MicGuardPolicy restores preferred non-Vibe mic & permits session meeting mode",
    );

    let valid_macro = PromptMacroWin {
        id: "m-test".into(),
        slot_wire_id: Some(0),
        short_label: "Test".into(),
        full_prompt: "请先给出修改方案".into(),
        hardware_ascii_fallback: "Give me the plan first.".into(),
        auto_send_enter: true,
    };
    let bad_macro_utf8 = "中文不可进固件";
    let bad_macro_long = "a".repeat(49);
    check(
        valid_macro.is_ascii_valid()
            && !is_valid_hardware_ascii(bad_macro_utf8)
            && !is_valid_hardware_ascii(&bad_macro_long),
        "PromptMacroWin hardware ASCII fallback validator (<=48B printable ASCII)",
    );

    let profiles = built_in_profiles();
    check(profiles.len() == 7, "Built-in profiles cover global + 6 apps");
    check(match_profile_for_process(&profiles, "T3-Code.exe").id == "t3code", "T3-Code.exe -> t3code");
    check(match_profile_for_process(&profiles, "WeChat.exe").id == "wechat", "WeChat.exe -> wechat");

    // Built-in zero-popup voice engine WAV + multipart + SenseVoice parser verification
    let wav = encode_wav_16k_mono(&[0i16; 160]);
    let asr_cfg = vibe_remote_lib::profiles::BuiltInAsrSettings::default();
    let mp = build_asr_multipart("TESTB", &wav, &asr_cfg);
    let parsed = parse_asr_response(r#"{"text":"<|zh|><|NEUTRAL|><|Speech|>零弹窗语音测试"}"#);
    check(
        wav.len() == 44 + 320
            && &wav[0..4] == b"RIFF"
            && String::from_utf8_lossy(&mp).contains("SenseVoiceSmall")
            && parsed.as_deref() == Ok("零弹窗语音测试"),
        "Built-in ASR WAV/multipart/SenseVoice parser self-test",
    );

    let sv = catalog_by_id("sensevoice-small-q8");
    ensure_backends_initialized();
    let gpu_summary = detected_gpu_summary();
    check(
        MODEL_CATALOG.len() >= 4
            && sv.is_some()
            && model_download_url(sv.unwrap(), true).contains("hf-mirror.com")
            && !transcribe_cpp::version().is_empty(),
        &format!(
            "Embedded transcribe.cpp {} GGUF engine (GPU={}: {})",
            transcribe_cpp::version(),
            is_gpu_available(),
            gpu_summary
        ),
    );

    println!("==> VibeRemote Tauri 2 Self-Test: {} passed, {} failed", passed, failed);
    if failed == 0 { 0 } else { 1 }
}

fn main() {
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a == "--self-test") {
        std::process::exit(run_self_test());
    }
    if args.iter().any(|a| a == "--dump-profiles") {
        for p in built_in_profiles() {
            println!("=== {} [{}] ===", p.name, p.id);
            for (k, v) in p.bindings {
                println!("  {:<14} {}", k, v);
            }
        }
        return;
    }

    let bg = args.iter().any(|a| a == "--background");
    let shared = Arc::new(Mutex::new(AppState::new()));
    vibe_remote_lib::run_tauri_app(shared, bg);
}
