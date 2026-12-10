// Vibe Remote 64-Byte Vendor HID v1.0 Protocol (1:1 synchronized with Swift & ESP32-S3 C++)

export const VIBE_IDS = {
  vendorId: 0x303A,
  wiredRemotePid: 0x8201,
  dongle24GPid: 0x8202,
  usagePage: 0xFF00,
  usage: 0x01,
  reportId: 0x56, // 'V'
  packetSize: 64,
  maxPayload: 58,
};

export const VENDOR_CMD = {
  GET_STATUS: 0x01,
  SET_ACTIVE_PROFILE: 0x02,
  READ_CONFIG: 0x03,
  WRITE_CONFIG: 0x04,
  AUDIO_DSP_CFG: 0x05,
  FEEDBACK_CFG: 0x06,
  PAIRING_CTRL: 0x07,
  MACRO_EVENT: 0x10,
  VOICE_TELEMETRY: 0x11,
  LIVE_INPUT_EVENT: 0x12,
};

export function crc16Ccitt(bytes, length = 62) {
  let crc = 0xFFFF;
  for (let i = 0; i < length; i++) {
    crc ^= (bytes[i] << 8) & 0xFFFF;
    for (let b = 0; b < 8; b++) {
      if (crc & 0x8000) crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
      else crc = (crc << 1) & 0xFFFF;
    }
  }
  return crc;
}

export function encodePacket(cmd, seq, payload = []) {
  if (payload.length > VIBE_IDS.maxPayload) {
    throw new Error(`Payload exceeds ${VIBE_IDS.maxPayload} bytes`);
  }
  const buf = new Uint8Array(VIBE_IDS.packetSize);
  buf[0] = VIBE_IDS.reportId;
  buf[1] = cmd & 0xFF;
  buf[2] = seq & 0xFF;
  buf[3] = payload.length & 0xFF;
  for (let i = 0; i < payload.length; i++) buf[4 + i] = payload[i] & 0xFF;
  const crc = crc16Ccitt(buf, 62);
  buf[62] = crc & 0xFF;
  buf[63] = (crc >> 8) & 0xFF;
  return buf;
}

export function decodePacket(buf) {
  if (!buf || buf.length !== VIBE_IDS.packetSize) return null;
  if (buf[0] !== VIBE_IDS.reportId) return null;
  const len = buf[3];
  if (len > VIBE_IDS.maxPayload) return null;
  const expected = crc16Ccitt(buf, 62);
  const actual = buf[62] | (buf[63] << 8);
  if (expected !== actual) return null;
  return {
    cmd: buf[1],
    seq: buf[2],
    len,
    payload: buf.slice(4, 4 + len),
  };
}

export function serializeAudioDSP(cfg) {
  const th = Math.max(0, Math.min(300, cfg.tailHoldMs | 0));
  const as = Math.max(60, Math.min(1800, cfg.autoStopSec | 0));
  return new Uint8Array([
    Math.max(0, Math.min(18, cfg.micGainDB | 0)),
    Math.max(0, Math.min(60, cfg.softMuteMs | 0)),
    Math.max(0, Math.min(40, cfg.releaseDeclickMs | 0)),
    th & 0xFF,
    (th >> 8) & 0xFF,
    cfg.pttMode & 0xFF,
    as & 0xFF,
    (as >> 8) & 0xFF,
  ]);
}

export function serializeFeedback(cfg) {
  return new Uint8Array([
    cfg.mirrorLeftHand ? 1 : 0,
    cfg.hapticLevel & 0xFF,
    Math.max(0, Math.min(100, cfg.ledBrightness | 0)),
    cfg.ledRMSBreath ? 1 : 0,
    cfg.meetingMicMode ? 1 : 0,
  ]);
}

export function parseStatusPayload(p) {
  if (!p || p.length < 14) return null;
  const rssi = p[12] > 127 ? p[12] - 256 : p[12];
  return {
    remoteFw: `v${p[0]}.${p[1]}.${p[2]}`,
    dongleFw: `v${p[3]}.${p[4]}.${p[5]}`,
    batteryPercent: Math.min(100, p[6]),
    isCharging: p[7] !== 0,
    mode: p[8] === 0 ? 'USB-C' : p[8] === 1 ? '2.4G' : p[8] === 2 ? 'BLE' : 'Offline',
    activeProfileIndex: p[9],
    mirrorLeftHand: p[10] !== 0,
    wirelessChannel: p[11],
    rssiDBm: rssi,
    isHoldLocked: p[13] !== 0,
  };
}

export function formatHexLine(bytes) {
  return Array.from(bytes.slice(0, 16), b => b.toString(16).padStart(2, '0')).join(' ') +
    ` ... ${bytes[62].toString(16).padStart(2, '0')} ${bytes[63].toString(16).padStart(2, '0')}`;
}

/**
 * Dual-mode WebHID transport: real Chrome/Edge WebHID when connected,
 * seamless 64B protocol simulator otherwise.
 */
export class VibeWebHIDClient {
  constructor({ onStatus, onLiveInput, onFrameLog }) {
    this.device = null;
    this.seq = 0;
    this.simulated = true;
    this.onStatus = onStatus;
    this.onLiveInput = onLiveInput;
    this.onFrameLog = onFrameLog;
    this.simStatus = {
      remoteFw: 'v1.0.0',
      dongleFw: 'v1.0.0',
      batteryPercent: 88,
      isCharging: false,
      mode: '2.4G',
      activeProfileIndex: 1,
      mirrorLeftHand: false,
      wirelessChannel: 6,
      rssiDBm: -42,
      isHoldLocked: false,
    };
  }

  get webHidSupported() {
    return typeof navigator !== 'undefined' && 'hid' in navigator;
  }

  async connect() {
    if (!this.webHidSupported) {
      throw new Error('当前浏览器不支持 WebHID，请使用 Chrome / Edge 桌面版，或继续使用模拟联调模式。');
    }
    const devices = await navigator.hid.requestDevice({
      filters: [
        { vendorId: VIBE_IDS.vendorId, productId: VIBE_IDS.wiredRemotePid, usagePage: VIBE_IDS.usagePage },
        { vendorId: VIBE_IDS.vendorId, productId: VIBE_IDS.dongle24GPid, usagePage: VIBE_IDS.usagePage },
      ],
    });
    if (!devices.length) return false;

    this.device = devices[0];
    if (!this.device.opened) await this.device.open();
    this.simulated = false;

    this.device.addEventListener('inputreport', (ev) => {
      if (ev.reportId !== VIBE_IDS.reportId) return;
      const full64 = new Uint8Array(64);
      full64[0] = VIBE_IDS.reportId;
      full64.set(new Uint8Array(ev.data.buffer, ev.data.byteOffset, Math.min(63, ev.data.byteLength)), 1);
      this.onFrameLog?.('RX', full64);
      const pkt = decodePacket(full64);
      if (!pkt) return;
      if (pkt.cmd === VENDOR_CMD.GET_STATUS) {
        const st = parseStatusPayload(pkt.payload);
        if (st) this.onStatus?.(st, false);
      } else if (pkt.cmd === VENDOR_CMD.LIVE_INPUT_EVENT && pkt.len >= 2) {
        this.onLiveInput?.(pkt.payload[0], pkt.payload[1]);
      }
    });

    await this.sendCommand(VENDOR_CMD.GET_STATUS);
    return true;
  }

  async disconnect() {
    if (this.device && this.device.opened) {
      await this.device.close();
    }
    this.device = null;
    this.simulated = true;
    this.onStatus?.(this.simStatus, true);
  }

  async sendCommand(cmd, payload = []) {
    this.seq = (this.seq + 1) & 0xFF;
    const wire = encodePacket(cmd, this.seq, payload);
    this.onFrameLog?.('TX', wire);

    if (!this.simulated && this.device && this.device.opened) {
      await this.device.sendReport(VIBE_IDS.reportId, wire.slice(1));
      return true;
    }

    // Simulator path still validates exact 64B encode -> decode + CRC16 roundtrip
    const roundtrip = decodePacket(wire);
    if (!roundtrip) return false;
    if (cmd === VENDOR_CMD.FEEDBACK_CFG && payload.length >= 1) {
      this.simStatus.mirrorLeftHand = payload[0] !== 0;
      this.onStatus?.(this.simStatus, true);
    } else if (cmd === VENDOR_CMD.SET_ACTIVE_PROFILE && payload.length >= 1) {
      this.simStatus.activeProfileIndex = payload[0];
      this.onStatus?.(this.simStatus, true);
    }
    return true;
  }
}
