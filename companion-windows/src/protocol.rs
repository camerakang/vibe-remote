//! 64-byte Vendor HID protocol codec (100% byte-for-byte parity with ESP32-S3 firmware,
//! macOS Swift VibeRemoteCore, and WebHID JS configurator).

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

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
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
            1 => "2.4G",
            2 => "USB-C",
            3 => "BLE",
            _ => "Offline",
        }
    }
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
    }

    #[test]
    fn rejects_corrupted_crc() {
        let mut wire = VendorPacket::new(VendorCommand::GetStatus, 1, vec![]).encode().unwrap();
        wire[10] ^= 0xFF;
        assert!(matches!(VendorPacket::decode(&wire), Err(ProtocolError::CrcMismatch { .. })));
    }
}
