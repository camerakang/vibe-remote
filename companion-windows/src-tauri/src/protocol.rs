//! 64-byte Vendor HID protocol codec (100% byte-for-byte parity with ESP32-S3 firmware,
//! macOS Swift VibeRemoteCore, and WebHID JS configurator).

use serde::{Deserialize, Serialize};

pub const VIBE_VID: u16 = 0x303A;
pub const VIBE_PID_WIRED: u16 = 0x8201;
pub const VIBE_PID_DONGLE: u16 = 0x8202;
pub const VIBE_USAGE_PAGE: u16 = 0xFF00;
pub const VIBE_REPORT_ID: u8 = 0x56;
pub const VIBE_PACKET_SIZE: usize = 64;
pub const VIBE_MAX_PAYLOAD: usize = 58;
pub const VIBE_MIC_MARKER: &str = "Vibe Remote";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum VendorCommand {
    GetStatus = 0x01,
    SetActiveProfile = 0x02,
    ReadConfig = 0x03,
    WriteConfig = 0x04,
    AudioDspCfg = 0x05,
    FeedbackCfg = 0x06,
    PairingCtrl = 0x07,
    MacroEvent = 0x10,
    VoiceTelemetry = 0x11,
    LiveInputEvent = 0x12,
    MeetingMicEvent = 0x13,
}

impl VendorCommand {
    pub fn from_u8(v: u8) -> Option<Self> {
        match v {
            0x01 => Some(Self::GetStatus),
            0x02 => Some(Self::SetActiveProfile),
            0x03 => Some(Self::ReadConfig),
            0x04 => Some(Self::WriteConfig),
            0x05 => Some(Self::AudioDspCfg),
            0x06 => Some(Self::FeedbackCfg),
            0x07 => Some(Self::PairingCtrl),
            0x10 => Some(Self::MacroEvent),
            0x11 => Some(Self::VoiceTelemetry),
            0x12 => Some(Self::LiveInputEvent),
            0x13 => Some(Self::MeetingMicEvent),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ProtocolError {
    InvalidLength(usize),
    InvalidReportId(u8),
    UnknownCommand(u8),
    PayloadTooLarge(usize),
    CrcMismatch { expected: u16, actual: u16 },
}

/// CRC16-CCITT (polynomial 0x1021, initial value 0xFFFF).
pub fn crc16_ccitt(bytes: &[u8]) -> u16 {
    let mut crc: u16 = 0xFFFF;
    for &b in bytes {
        crc ^= (b as u16) << 8;
        for _ in 0..8 {
            if (crc & 0x8000) != 0 {
                crc = (crc << 1) ^ 0x1021;
            } else {
                crc <<= 1;
            }
        }
    }
    crc
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct VendorPacket {
    pub command: VendorCommand,
    pub sequence: u8,
    pub payload: Vec<u8>,
}

impl VendorPacket {
    pub fn new(command: VendorCommand, sequence: u8, payload: Vec<u8>) -> Self {
        Self { command, sequence, payload }
    }

    pub fn encode(&self) -> Result<[u8; VIBE_PACKET_SIZE], ProtocolError> {
        if self.payload.len() > VIBE_MAX_PAYLOAD {
            return Err(ProtocolError::PayloadTooLarge(self.payload.len()));
        }
        let mut buf = [0u8; VIBE_PACKET_SIZE];
        buf[0] = VIBE_REPORT_ID;
        buf[1] = self.command as u8;
        buf[2] = self.sequence;
        buf[3] = self.payload.len() as u8;
        buf[4..4 + self.payload.len()].copy_from_slice(&self.payload);
        let crc = crc16_ccitt(&buf[0..62]);
        buf[62] = (crc & 0xFF) as u8;
        buf[63] = ((crc >> 8) & 0xFF) as u8;
        Ok(buf)
    }

    pub fn decode(raw: &[u8]) -> Result<Self, ProtocolError> {
        if raw.len() != VIBE_PACKET_SIZE {
            return Err(ProtocolError::InvalidLength(raw.len()));
        }
        if raw[0] != VIBE_REPORT_ID {
            return Err(ProtocolError::InvalidReportId(raw[0]));
        }
        let cmd = VendorCommand::from_u8(raw[1]).ok_or(ProtocolError::UnknownCommand(raw[1]))?;
        let plen = raw[3] as usize;
        if plen > VIBE_MAX_PAYLOAD {
            return Err(ProtocolError::PayloadTooLarge(plen));
        }
        let expected = crc16_ccitt(&raw[0..62]);
        let actual = (raw[62] as u16) | ((raw[63] as u16) << 8);
        if expected != actual {
            return Err(ProtocolError::CrcMismatch { expected, actual });
        }
        Ok(Self {
            command: cmd,
            sequence: raw[2],
            payload: raw[4..4 + plen].to_vec(),
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeviceStatus {
    pub remote_fw: (u8, u8, u8),
    pub dongle_fw: (u8, u8, u8),
    pub battery_percent: u8,
    pub is_charging: bool,
    pub connection_mode: u8,
    pub active_profile_index: u8,
    pub mirror_left_hand: bool,
    pub wireless_channel: u8,
    pub rssi_dbm: i8,
    pub is_hold_locked: bool,
}

impl DeviceStatus {
    pub fn decode(b: &[u8]) -> Option<Self> {
        if b.len() < 14 {
            return None;
        }
        Some(Self {
            remote_fw: (b[0], b[1], b[2]),
            dongle_fw: (b[3], b[4], b[5]),
            battery_percent: b[6].min(100),
            is_charging: b[7] != 0,
            connection_mode: b[8],
            active_profile_index: b[9],
            mirror_left_hand: b[10] != 0,
            wireless_channel: b[11],
            rssi_dbm: b[12] as i8,
            is_hold_locked: b[13] != 0,
        })
    }

    pub fn mode_name(&self) -> &'static str {
        match self.connection_mode {
            0 => "USB-C",
            1 => "2.4G",
            2 => "BLE",
            _ => "离线",
        }
    }

    pub fn fw_string(&self) -> String {
        format!("v{}.{}.{}", self.remote_fw.0, self.remote_fw.1, self.remote_fw.2)
    }

    pub fn dongle_fw_string(&self) -> String {
        format!("v{}.{}.{}", self.dongle_fw.0, self.dongle_fw.1, self.dongle_fw.2)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[repr(u8)]
pub enum PttMode {
    PushToTalk = 0,
    SmartToggle = 1,
    HandsFreeTap = 2,
}

impl PttMode {
    pub fn from_u8(v: u8) -> Self {
        match v {
            0 => Self::PushToTalk,
            1 => Self::SmartToggle,
            2 => Self::HandsFreeTap,
            _ => Self::PushToTalk,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioDspWire {
    pub mic_gain_db: u8,         // 0..=18
    pub soft_mute_ms: u8,        // 0..=60
    pub release_declick_ms: u8,  // 0..=40
    pub tail_hold_ms: u16,       // 0..=300
    pub ptt_mode: PttMode,
    pub auto_stop_sec: u16,      // 60..=1800
}

impl AudioDspWire {
    pub fn encode(&self) -> [u8; 8] {
        let th = self.tail_hold_ms.min(300);
        let as_sec = self.auto_stop_sec.clamp(60, 1800);
        [
            self.mic_gain_db.min(18),
            self.soft_mute_ms.min(60),
            self.release_declick_ms.min(40),
            (th & 0xFF) as u8,
            ((th >> 8) & 0xFF) as u8,
            self.ptt_mode as u8,
            (as_sec & 0xFF) as u8,
            ((as_sec >> 8) & 0xFF) as u8,
        ]
    }

    pub fn decode(b: &[u8]) -> Option<Self> {
        if b.len() < 8 {
            return None;
        }
        let th = (b[3] as u16) | ((b[4] as u16) << 8);
        let as_sec = (b[6] as u16) | ((b[7] as u16) << 8);
        Some(Self {
            mic_gain_db: b[0].min(18),
            soft_mute_ms: b[1].min(60),
            release_declick_ms: b[2].min(40),
            tail_hold_ms: th.min(300),
            ptt_mode: PttMode::from_u8(b[5]),
            auto_stop_sec: as_sec.clamp(60, 1800),
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct FeedbackWire {
    pub mirror_left_hand: bool,
    pub haptic_level: u8,     // 0..=3
    pub led_brightness: u8,   // 0..=100
    pub led_rms_breath: bool,
    pub meeting_mic_mode: bool,
}

impl FeedbackWire {
    pub fn encode(&self) -> [u8; 5] {
        [
            u8::from(self.mirror_left_hand),
            self.haptic_level.min(3),
            self.led_brightness.min(100),
            u8::from(self.led_rms_breath),
            u8::from(self.meeting_mic_mode),
        ]
    }

    pub fn decode(b: &[u8]) -> Option<Self> {
        if b.len() < 5 {
            return None;
        }
        Some(Self {
            mirror_left_hand: b[0] != 0,
            haptic_level: b[1].min(3),
            led_brightness: b[2].min(100),
            led_rms_breath: b[3] != 0,
            meeting_mic_mode: b[4] != 0,
        })
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum LiveInputPhase {
    Released = 0,
    Pressed = 1,
    RotatedCw = 2,
    RotatedCcw = 3,
}

impl LiveInputPhase {
    pub fn from_u8(v: u8) -> Option<Self> {
        match v {
            0 => Some(Self::Released),
            1 => Some(Self::Pressed),
            2 => Some(Self::RotatedCw),
            3 => Some(Self::RotatedCcw),
            _ => None,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(u8)]
pub enum MacroActionType {
    PastePhrase = 0,
    FocusComposer = 1,
    TempVoiceHotkey = 2,
    SwitchProfile = 3,
    HoldLockNotice = 4,
}

impl MacroActionType {
    pub fn from_u8(v: u8) -> Option<Self> {
        match v {
            0 => Some(Self::PastePhrase),
            1 => Some(Self::FocusComposer),
            2 => Some(Self::TempVoiceHotkey),
            3 => Some(Self::SwitchProfile),
            4 => Some(Self::HoldLockNotice),
            _ => None,
        }
    }
}

/// Firmware 3-byte hardware action triple matching `vibe::Action` in `vibe_config.h`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct HardwareAction {
    pub kind: u8,
    pub a: u8,
    pub b: u8,
}

impl HardwareAction {
    pub const INHERIT: Self = Self { kind: 0, a: 0, b: 0 };
    pub const DISABLED: Self = Self { kind: 5, a: 0, b: 0 };

    pub const fn new(kind: u8, a: u8, b: u8) -> Self {
        Self { kind, a, b }
    }

    pub fn is_valid(&self) -> bool {
        match self.kind {
            0 | 5 => self.a == 0 && self.b == 0,
            1 => self.b >= 4 && self.b <= 0xE7,
            2 => self.a != 0 || self.b != 0,
            3 => self.b <= 4,
            4 => self.a != 0 && self.a < 32 && (self.b == 1 || self.b == 2),
            6 => self.a < 5 && self.b == 0,
            _ => false,
        }
    }

    pub fn parse_shortcut(display: &str) -> Option<Self> {
        let cleaned = display.trim();
        if cleaned.is_empty() {
            return None;
        }
        let mut mods: u8 = 0;
        let mut tokens: Vec<String> = cleaned
            .split('+')
            .map(|t| t.trim().to_ascii_uppercase())
            .filter(|t| !t.is_empty())
            .collect();
        if cleaned.ends_with("++") || cleaned == "+" {
            tokens.push("=".to_string());
        }
        if tokens.is_empty() {
            return None;
        }
        let key_tok = tokens.pop()?;
        for m in tokens {
            match m.as_str() {
                "CTRL" | "CONTROL" | "⌃" => mods |= 0x01,
                "SHIFT" | "⇧" => mods |= 0x02,
                "ALT" | "OPTION" | "OPT" | "⌥" => mods |= 0x04,
                "WIN" | "META" | "CMD" | "SUPER" | "GUI" | "⌘" => mods |= 0x08,
                _ => return None,
            }
        }
        let usage = hid_usage_from_token(&key_tok)?;
        Some(Self::new(1, mods, usage))
    }

    pub fn format_shortcut(&self) -> Option<String> {
        if self.kind != 1 {
            return None;
        }
        let mut parts: Vec<&str> = Vec::new();
        if self.a & 0x01 != 0 { parts.push("Ctrl"); }
        if self.a & 0x02 != 0 { parts.push("Shift"); }
        if self.a & 0x04 != 0 { parts.push("Alt"); }
        if self.a & 0x08 != 0 { parts.push("Win"); }
        let key = hid_token_from_usage(self.b)?;
        parts.push(key);
        Some(parts.join("+"))
    }
}

pub fn hid_usage_from_token(tok: &str) -> Option<u8> {
    let t = tok.trim().to_ascii_uppercase();
    if t.len() == 1 {
        let b = t.as_bytes()[0];
        if (b'A'..=b'Z').contains(&b) {
            return Some(4 + (b - b'A'));
        }
        if (b'1'..=b'9').contains(&b) {
            return Some(30 + (b - b'1'));
        }
        if b == b'0' {
            return Some(39);
        }
    }
    match t.as_str() {
        "ENTER" | "RETURN" | "↵" => Some(40),
        "ESC" | "ESCAPE" | "⎋" => Some(41),
        "BACKSPACE" | "BKSP" | "BS" | "⌫" => Some(42),
        "TAB" | "⇥" => Some(43),
        "SPACE" => Some(44),
        "-" | "MINUS" => Some(45),
        "=" | "PLUS" | "EQUALS" => Some(46),
        "[" | "LBRACKET" => Some(47),
        "]" | "RBRACKET" => Some(48),
        "\\" | "BACKSLASH" => Some(49),
        ";" | "SEMICOLON" => Some(51),
        "'" | "QUOTE" => Some(52),
        "`" | "BACKTICK" | "GRAVE" => Some(53),
        "," | "COMMA" => Some(54),
        "." | "PERIOD" | "DOT" => Some(55),
        "/" | "SLASH" => Some(56),
        "F1" => Some(58),
        "F2" => Some(59),
        "F3" => Some(60),
        "F4" => Some(61),
        "F5" => Some(62),
        "F6" => Some(63),
        "F7" => Some(64),
        "F8" => Some(65),
        "F9" => Some(66),
        "F10" => Some(67),
        "F11" => Some(68),
        "F12" => Some(69),
        "HOME" => Some(74),
        "PGUP" | "PAGEUP" => Some(75),
        "DEL" | "DELETE" => Some(76),
        "END" => Some(77),
        "PGDN" | "PAGEDOWN" => Some(78),
        "RIGHT" | "→" => Some(79),
        "LEFT" | "←" => Some(80),
        "DOWN" | "↓" => Some(81),
        "UP" | "↑" => Some(82),
        _ => None,
    }
}

pub fn hid_token_from_usage(u: u8) -> Option<&'static str> {
    match u {
        4 => Some("A"), 5 => Some("B"), 6 => Some("C"), 7 => Some("D"),
        8 => Some("E"), 9 => Some("F"), 10 => Some("G"), 11 => Some("H"),
        12 => Some("I"), 13 => Some("J"), 14 => Some("K"), 15 => Some("L"),
        16 => Some("M"), 17 => Some("N"), 18 => Some("O"), 19 => Some("P"),
        20 => Some("Q"), 21 => Some("R"), 22 => Some("S"), 23 => Some("T"),
        24 => Some("U"), 25 => Some("V"), 26 => Some("W"), 27 => Some("X"),
        28 => Some("Y"), 29 => Some("Z"),
        30 => Some("1"), 31 => Some("2"), 32 => Some("3"), 33 => Some("4"),
        34 => Some("5"), 35 => Some("6"), 36 => Some("7"), 37 => Some("8"),
        38 => Some("9"), 39 => Some("0"),
        40 => Some("Enter"), 41 => Some("Esc"), 42 => Some("Backspace"), 43 => Some("Tab"),
        44 => Some("Space"), 45 => Some("-"), 46 => Some("="), 47 => Some("["),
        48 => Some("]"), 49 => Some("\\"), 51 => Some(";"), 52 => Some("'"),
        53 => Some("`"), 54 => Some(","), 55 => Some("."), 56 => Some("/"),
        58 => Some("F1"), 59 => Some("F2"), 60 => Some("F3"), 61 => Some("F4"),
        62 => Some("F5"), 63 => Some("F6"), 64 => Some("F7"), 65 => Some("F8"),
        66 => Some("F9"), 67 => Some("F10"), 68 => Some("F11"), 69 => Some("F12"),
        74 => Some("Home"), 75 => Some("PgUp"), 76 => Some("Del"), 77 => Some("End"),
        78 => Some("PgDn"), 79 => Some("Right"), 80 => Some("Left"), 81 => Some("Down"),
        82 => Some("Up"),
        _ => None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct HardwareMappingPage {
    pub profile: u8,
    pub layer: u8,
    pub control: u8,
    pub actions: [HardwareAction; 3],
}

impl HardwareMappingPage {
    pub fn address(&self) -> [u8; 3] {
        [self.profile, self.layer, self.control]
    }

    pub fn encode(&self) -> [u8; 12] {
        [
            self.profile,
            self.layer,
            self.control,
            self.actions[0].kind, self.actions[0].a, self.actions[0].b,
            self.actions[1].kind, self.actions[1].a, self.actions[1].b,
            self.actions[2].kind, self.actions[2].a, self.actions[2].b,
        ]
    }

    pub fn decode(b: &[u8]) -> Option<Self> {
        if b.len() != 12 || b[0] >= 8 || b[1] >= 2 || b[2] >= 14 {
            return None;
        }
        let actions = [
            HardwareAction::new(b[3], b[4], b[5]),
            HardwareAction::new(b[6], b[7], b[8]),
            HardwareAction::new(b[9], b[10], b[11]),
        ];
        if !actions.iter().all(|a| a.is_valid()) {
            return None;
        }
        Some(Self {
            profile: b[0],
            layer: b[1],
            control: b[2],
            actions,
        })
    }
}

pub fn is_valid_hardware_ascii(s: &str) -> bool {
    s.len() <= 48 && s.bytes().all(|b| (32..=126).contains(&b))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn crc16_standard_vector() {
        assert_eq!(crc16_ccitt(b"123456789"), 0x29B1);
    }

    #[test]
    fn golden_vectors_match_firmware_and_macos() {
        // 1. GET_STATUS golden frame -> CRC 0x98E9
        let status_payload = vec![0x01, 0x02, 0x03, 0x01, 0x00, 0x04, 0x57, 0x01, 0x01, 0x02, 0x01, 0x0B, 0xD0, 0x00];
        let wire = VendorPacket::new(VendorCommand::GetStatus, 0x2A, status_payload).encode().unwrap();
        assert_eq!((wire[62] as u16) | ((wire[63] as u16) << 8), 0x98E9);
        let decoded = VendorPacket::decode(&wire).unwrap();
        let st = DeviceStatus::decode(&decoded.payload).unwrap();
        assert_eq!(st.battery_percent, 87);
        assert_eq!(st.rssi_dbm, -48);

        // 2. AUDIO_DSP_CFG golden frame -> CRC 0x1EB2
        let dsp_payload = vec![12, 25, 18, 160, 0, 1, 0x58, 0x02];
        let wire_dsp = VendorPacket::new(VendorCommand::AudioDspCfg, 7, dsp_payload).encode().unwrap();
        assert_eq!((wire_dsp[62] as u16) | ((wire_dsp[63] as u16) << 8), 0x1EB2);

        // 3. FEEDBACK_CFG golden frame -> CRC 0xF6DD
        let fb_payload = vec![1, 3, 80, 1, 1];
        let wire_fb = VendorPacket::new(VendorCommand::FeedbackCfg, 8, fb_payload).encode().unwrap();
        assert_eq!((wire_fb[62] as u16) | ((wire_fb[63] as u16) << 8), 0xF6DD);

        let dsp = AudioDspWire {
            mic_gain_db: 12,
            soft_mute_ms: 25,
            release_declick_ms: 18,
            tail_hold_ms: 160,
            ptt_mode: PttMode::SmartToggle,
            auto_stop_sec: 600,
        };
        assert_eq!(dsp.encode(), [12, 25, 18, 160, 0, 1, 0x58, 0x02]);
        assert_eq!(AudioDspWire::decode(&dsp.encode()), Some(dsp));

        let fb = FeedbackWire {
            mirror_left_hand: true,
            haptic_level: 3,
            led_brightness: 80,
            led_rms_breath: true,
            meeting_mic_mode: true,
        };
        assert_eq!(fb.encode(), [1, 3, 80, 1, 1]);
        assert_eq!(FeedbackWire::decode(&fb.encode()), Some(fb));
    }

    #[test]
    fn hardware_action_and_mapping_page_roundtrip() {
        let act = HardwareAction::parse_shortcut("Ctrl+Shift+P").unwrap();
        assert_eq!(act, HardwareAction::new(1, 0x03, 19));
        assert_eq!(act.format_shortcut().as_deref(), Some("Ctrl+Shift+P"));
        let page = HardwareMappingPage {
            profile: 1,
            layer: 0,
            control: 9,
            actions: [act, HardwareAction::INHERIT, HardwareAction::DISABLED],
        };
        let enc = page.encode();
        assert_eq!(HardwareMappingPage::decode(&enc), Some(page));
        assert!(is_valid_hardware_ascii("plan first"));
        assert!(!is_valid_hardware_ascii("先给计划"));
    }

    #[test]
    fn rejects_corrupted_crc() {
        let mut wire = VendorPacket::new(VendorCommand::GetStatus, 1, vec![]).encode().unwrap();
        wire[10] ^= 0xFF;
        assert!(matches!(VendorPacket::decode(&wire), Err(ProtocolError::CrcMismatch { .. })));
    }
}
