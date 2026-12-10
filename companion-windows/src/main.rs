#![cfg_attr(all(windows, not(debug_assertions)), windows_subsystem = "windows")]

mod mic_guard;
mod profiles;
mod protocol;
#[cfg(windows)]
mod win_app;

use profiles::{built_in_profiles, match_profile_for_process};
use protocol::{crc16_ccitt, DeviceStatus, VendorCommand, VendorPacket};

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

    let profiles = built_in_profiles();
    check(profiles.len() == 7, "Built-in profiles cover global + 6 apps (T3 Code, Cursor, Claude, Terminal, Chrome, WeChat)");
    check(match_profile_for_process(&profiles, "T3-Code.exe").id == "t3code", "T3-Code.exe -> t3code");
    check(match_profile_for_process(&profiles, "WeChat.exe").id == "wechat", "WeChat.exe -> wechat");

    println!("==> VibeRemote Windows Self-Test: {} passed, {} failed", passed, failed);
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

    #[cfg(windows)]
    {
        let bg = args.iter().any(|a| a == "--background");
        win_app::run_windows_app(bg);
    }

    #[cfg(not(windows))]
    {
        println!("VibeRemote Windows companion core compiled on non-Windows host.");
        println!("Run `--self-test` or `--dump-profiles`, or build on Windows 10/11 for the native Win32 tray app.");
    }
}
