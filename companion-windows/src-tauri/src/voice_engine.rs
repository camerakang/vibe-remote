//! Built-in zero-popup voice dictation engine (inspired by Handy & VoiceInk):
//! - Direct 16kHz / 16-bit mono PCM capture via WinMM (`waveIn*`), preferring Vibe Remote Mic
//! - Minimal pure-Rust WAV encoder + multipart/form-data builder
//! - Zero-dependency native Windows WinHTTP client for OpenAI-compatible ASR endpoints
//!   (SiliconFlow SenseVoiceSmall, Groq Whisper, OpenAI Whisper, local whisper.cpp/Faster-Whisper server)
//! - Handy-style delayed-render clipboard paste (`WM_RENDERFORMAT` receipt-sequenced restore)

use crate::profiles::{BuiltInAsrSettings, VoiceDeliveryMode};
use crate::protocol::VIBE_MIC_MARKER;
use crate::state::{SharedState, RUNNING};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};
use std::time::Instant;

static SESSION_RECORDING: AtomicBool = AtomicBool::new(false);
static SESSION_CANCEL: AtomicBool = AtomicBool::new(false);
static ENGINE_STATE: OnceLock<SharedState> = OnceLock::new();
static ENGINE_NOTIFY: OnceLock<Arc<dyn Fn() + Send + Sync>> = OnceLock::new();

/// Encode 16kHz / 16-bit mono PCM samples into a standard RIFF WAVE byte buffer.
pub fn encode_wav_16k_mono(samples: &[i16]) -> Vec<u8> {
    let data_bytes = (samples.len() * 2) as u32;
    let riff_size = 36 + data_bytes;
    let mut out = Vec::with_capacity(44 + data_bytes as usize);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&riff_size.to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // PCM chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM format
    out.extend_from_slice(&1u16.to_le_bytes()); // 1 channel
    out.extend_from_slice(&16000u32.to_le_bytes()); // 16kHz
    out.extend_from_slice(&32000u32.to_le_bytes()); // byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // block align
    out.extend_from_slice(&16u16.to_le_bytes()); // bits per sample
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_bytes.to_le_bytes());
    for &s in samples {
        out.extend_from_slice(&s.to_le_bytes());
    }
    out
}

/// Build an RFC 7578 `multipart/form-data` payload for OpenAI-compatible `/audio/transcriptions`.
pub fn build_asr_multipart(
    boundary: &str,
    wav_bytes: &[u8],
    cfg: &BuiltInAsrSettings,
) -> Vec<u8> {
    let mut body = Vec::with_capacity(wav_bytes.len() + 1024);
    let mut push_field = |name: &str, val: &str| {
        body.extend_from_slice(format!("--{}\r\n", boundary).as_bytes());
        body.extend_from_slice(
            format!("Content-Disposition: form-data; name=\"{}\"\r\n\r\n", name).as_bytes(),
        );
        body.extend_from_slice(val.as_bytes());
        body.extend_from_slice(b"\r\n");
    };

    if !cfg.model.trim().is_empty() {
        push_field("model", cfg.model.trim());
    }
    if !cfg.language.trim().is_empty() {
        push_field("language", cfg.language.trim());
    }
    if !cfg.prompt.trim().is_empty() {
        push_field("prompt", cfg.prompt.trim());
    }
    push_field("response_format", "json");

    body.extend_from_slice(format!("--{}\r\n", boundary).as_bytes());
    body.extend_from_slice(
        b"Content-Disposition: form-data; name=\"file\"; filename=\"speech.wav\"\r\n",
    );
    body.extend_from_slice(b"Content-Type: audio/wav\r\n\r\n");
    body.extend_from_slice(wav_bytes);
    body.extend_from_slice(format!("\r\n--{}--\r\n", boundary).as_bytes());
    body
}

/// Parse OpenAI / SenseVoice / Whisper JSON or plain-text response and strip SenseVoice emotion tags.
pub fn parse_asr_response(raw: &str) -> Result<String, String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(String::new());
    }
    if let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) {
        if let Some(err) = val.get("error") {
            let msg = err
                .get("message")
                .and_then(|m| m.as_str())
                .or_else(|| err.as_str())
                .unwrap_or("ASR 服务返回错误");
            return Err(msg.to_string());
        }
        if let Some(msg) = val.get("message").and_then(|m| m.as_str()) {
            if val.get("text").is_none() {
                return Err(msg.to_string());
            }
        }
        if let Some(text) = val.get("text").and_then(|t| t.as_str()) {
            return Ok(clean_transcript(text));
        }
    }
    Ok(clean_transcript(trimmed))
}

/// Strip SenseVoice/Whisper inline metadata tags like `<|zh|>`, `<|NEUTRAL|>`, `<|Speech|>` etc.
pub fn clean_transcript(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let bytes = input.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if i + 1 < bytes.len() && bytes[i] == b'<' && bytes[i + 1] == b'|' {
            if let Some(end_rel) = input[i + 2..].find("|>") {
                i += 2 + end_rel + 2;
                continue;
            }
        }
        if let Some(ch) = input[i..].chars().next() {
            out.push(ch);
            i += ch.len_utf8();
        } else {
            break;
        }
    }
    out.trim().to_string()
}

pub fn init_voice_engine(shared: SharedState, notify: Arc<dyn Fn() + Send + Sync>) {
    let _ = ENGINE_STATE.set(shared);
    let _ = ENGINE_NOTIFY.set(notify);
}

fn notify() {
    if let Some(cb) = ENGINE_NOTIFY.get() {
        cb();
    }
}

pub fn is_session_recording() -> bool {
    SESSION_RECORDING.load(Ordering::Acquire)
}

/// Stop an active built-in capture session and trigger transcription + silent paste.
pub fn stop_direct_session() {
    SESSION_RECORDING.store(false, Ordering::Release);
}

/// Cancel an active built-in capture session without transcribing or pasting.
pub fn cancel_direct_session() {
    SESSION_CANCEL.store(true, Ordering::Release);
    SESSION_RECORDING.store(false, Ordering::Release);
}

/// Begin capturing 16kHz PCM audio from Vibe Remote Mic (or default mic) until `stop_direct_session()`.
/// Supports both 100% local in-process GGUF inference (`LocalOffline`) and cloud OpenAI-compatible API (`BuiltInDirect`).
#[cfg(windows)]
pub fn start_direct_session(max_duration_secs: u64, simulated_demo_only: bool) {
    let Some(shared) = ENGINE_STATE.get() else {
        return;
    };
    if SESSION_RECORDING.swap(true, Ordering::AcqRel) {
        return;
    }
    SESSION_CANCEL.store(false, Ordering::Release);

    let (mode, local_cfg, cloud_cfg) = {
        let mut st = shared.lock().unwrap();
        let mode = st.settings.voice_delivery_mode;
        st.voice_active = true;
        st.voice_arming = true;
        st.voice_transcribing = false;
        st.last_asr_error = None;
        st.push_log(if mode == VoiceDeliveryMode::LocalOffline {
            "[本地离线 ASR] 开始直采 16kHz PCM（零联网 · 零第三方热键）…"
        } else {
            "[云端直出 ASR] 开始直采 16kHz PCM（零第三方热键）…"
        });
        (mode, st.settings.local_asr.clone(), st.settings.built_in_asr.clone())
    };
    notify();

    let prefer_vibe = if mode == VoiceDeliveryMode::LocalOffline {
        local_cfg.prefer_vibe_mic
    } else {
        cloud_cfg.prefer_vibe_mic
    };
    let auto_enter = if mode == VoiceDeliveryMode::LocalOffline {
        local_cfg.auto_send_enter
    } else {
        cloud_cfg.auto_send_enter
    };

    let shared_arc = Arc::clone(shared);
    std::thread::spawn(move || {
        let samples = capture_pcm_until_stopped(&shared_arc, prefer_vibe, max_duration_secs);
        let cancelled = SESSION_CANCEL.swap(false, Ordering::AcqRel);
        SESSION_RECORDING.store(false, Ordering::Release);

        if cancelled || samples.len() < 2400 {
            // <150ms accidental tap: silently abort without calling ASR
            {
                let mut st = shared_arc.lock().unwrap();
                st.voice_active = false;
                st.voice_arming = false;
                st.voice_transcribing = false;
                if !cancelled && samples.len() < 2400 {
                    st.push_log("[直出语音] 录音不足 0.15 秒，已忽略防误触");
                }
            }
            notify();
            return;
        }

        // Enter transcribing morph state on the single floating capsule HUD
        {
            let mut st = shared_arc.lock().unwrap();
            st.voice_active = false;
            st.voice_arming = false;
            st.voice_transcribing = true;
        }
        notify();

        let t0 = Instant::now();
        let result = if mode == VoiceDeliveryMode::LocalOffline {
            crate::local_asr::transcribe_local_i16(&samples, &local_cfg)
        } else {
            let wav = encode_wav_16k_mono(&samples);
            post_asr_winhttp(&wav, &cloud_cfg)
        };
        let latency_ms = t0.elapsed().as_millis() as u32;

        match result {
            Ok(text) if !text.is_empty() => {
                {
                    let mut st = shared_arc.lock().unwrap();
                    st.voice_transcribing = false;
                    st.last_transcript = text.clone();
                    st.last_asr_error = None;
                    st.last_asr_latency_ms = Some(latency_ms);
                    st.push_log(format!(
                        "[{}] 转写完成 ({}ms)：{}",
                        if mode == VoiceDeliveryMode::LocalOffline { "本地 GGUF" } else { "云端直出" },
                        latency_ms,
                        text.chars().take(48).collect::<String>()
                    ));
                }
                notify();
                if !simulated_demo_only {
                    crate::win_app::reliable_paste_text(&text, auto_enter);
                }
            }
            Ok(_) => {
                let mut st = shared_arc.lock().unwrap();
                st.voice_transcribing = false;
                st.last_asr_latency_ms = Some(latency_ms);
                st.push_log("[直出语音] 未检测到有效人声内容");
                drop(st);
                notify();
            }
            Err(err) => {
                let mut st = shared_arc.lock().unwrap();
                st.voice_transcribing = false;
                st.last_asr_error = Some(err.clone());
                st.push_log(format!("[直出语音] 识别失败：{}", err));
                if st.settings.show_micro_toast {
                    st.trigger_toast("语音转写失败", err);
                }
                drop(st);
                notify();
            }
        }
    });
}

#[cfg(not(windows))]
pub fn start_direct_session(_max_duration_secs: u64, _simulated_demo_only: bool) {}

#[cfg(windows)]
fn find_preferred_wavein_device(prefer_vibe_mic: bool) -> u32 {
    use std::ffi::OsString;
    use std::mem::{size_of, zeroed};
    use std::os::windows::ffi::OsStringExt;
    use windows_sys::Win32::Media::Audio::{waveInGetDevCapsW, waveInGetNumDevs, WAVEINCAPSW, WAVE_MAPPER};

    if !prefer_vibe_mic {
        return WAVE_MAPPER;
    }
    let marker = VIBE_MIC_MARKER.to_ascii_lowercase();
    unsafe {
        let count = waveInGetNumDevs();
        for i in 0..count {
            let mut caps: WAVEINCAPSW = zeroed();
            if waveInGetDevCapsW(i as usize, &mut caps, size_of::<WAVEINCAPSW>() as u32) == 0 {
                let pname = caps.szPname;
                let end = pname.iter().position(|&c| c == 0).unwrap_or(pname.len());
                let name = OsString::from_wide(&pname[..end]).to_string_lossy().into_owned();
                if name.to_ascii_lowercase().contains(&marker) {
                    return i;
                }
            }
        }
    }
    WAVE_MAPPER
}

#[cfg(windows)]
fn capture_pcm_until_stopped(shared: &SharedState, prefer_vibe_mic: bool, max_secs: u64) -> Vec<i16> {
    use std::mem::{size_of, zeroed};
    use std::ptr::null_mut;
    use std::time::Duration;
    use windows_sys::Win32::Media::Audio::{
        waveInAddBuffer, waveInClose, waveInOpen, waveInPrepareHeader, waveInReset, waveInStart,
        waveInStop, waveInUnprepareHeader, CALLBACK_NULL, HWAVEIN, WAVEFORMATEX, WAVEHDR,
        WAVE_FORMAT_PCM, WAVE_MAPPER, WHDR_DONE,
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

    let dev_id = find_preferred_wavein_device(prefer_vibe_mic);
    let mut hwi: HWAVEIN = null_mut();
    let mut open_res = unsafe { waveInOpen(&mut hwi, dev_id, &fmt, 0, 0, CALLBACK_NULL) };
    if (open_res != 0 || hwi.is_null()) && dev_id != WAVE_MAPPER {
        open_res = unsafe { waveInOpen(&mut hwi, WAVE_MAPPER, &fmt, 0, 0, CALLBACK_NULL) };
    }
    if open_res != 0 || hwi.is_null() {
        let mut st = shared.lock().unwrap();
        st.last_asr_error = Some("无法打开麦克风设备，请检查 Windows 麦克风隐私权限".into());
        st.push_log("[直出语音] waveInOpen 打开录音通道失败");
        return Vec::new();
    }

    // 3 rotating 60ms buffers (960 samples @ 16kHz) for low-latency waveform & zero drop
    const CHUNK: usize = 960;
    let mut bufs = [vec![0i16; CHUNK], vec![0i16; CHUNK], vec![0i16; CHUNK]];
    let mut hdrs: [WAVEHDR; 3] = unsafe { [zeroed(), zeroed(), zeroed()] };
    for i in 0..3 {
        hdrs[i].lpData = bufs[i].as_mut_ptr() as *mut _;
        hdrs[i].dwBufferLength = (CHUNK * 2) as u32;
        unsafe {
            waveInPrepareHeader(hwi, &mut hdrs[i], size_of::<WAVEHDR>() as u32);
            waveInAddBuffer(hwi, &mut hdrs[i], size_of::<WAVEHDR>() as u32);
        }
    }
    unsafe {
        waveInStart(hwi);
    }

    let mut recorded: Vec<i16> = Vec::with_capacity(16000 * 6);
    let started = Instant::now();
    let max_dur = Duration::from_secs(max_secs.clamp(3, 180));
    let mut first_sample_seen = false;
    let mut last_ui_emit = Instant::now();

    while SESSION_RECORDING.load(Ordering::Acquire)
        && RUNNING.load(Ordering::Relaxed)
        && started.elapsed() < max_dur
    {
        let mut chunk_rms = None;
        for i in 0..3 {
            if (hdrs[i].dwFlags & WHDR_DONE) != 0 {
                let n = (hdrs[i].dwBytesRecorded / 2) as usize;
                if n > 0 {
                    let slice = &bufs[i][..n];
                    recorded.extend_from_slice(slice);
                    // Compute 11-slice perceptual envelope for smooth HUD waveform
                    let mut bands = [0.12f32; 11];
                    let step = (n / 11).max(1);
                    let mut sum_sq_all = 0.0f64;
                    for b in 0..11 {
                        let s0 = (b * step).min(n);
                        let s1 = ((b + 1) * step).min(n);
                        if s1 > s0 {
                            let sq: f64 = slice[s0..s1]
                                .iter()
                                .map(|&v| {
                                    let f = v as f64 / 32768.0;
                                    f * f
                                })
                                .sum();
                            sum_sq_all += sq;
                            let rms = (sq / (s1 - s0) as f64).sqrt() as f32;
                            // Calibrated speech perceptual curve (inspired by Handy visualizer.rs)
                            let db = if rms > 1e-5 { 20.0 * rms.log10() } else { -80.0 };
                            let norm = ((db + 54.0) / 36.0).clamp(0.0, 1.0);
                            bands[b] = (norm.powf(0.72) * 0.92 + 0.08).clamp(0.08, 1.0);
                        }
                    }
                    let overall = ((sum_sq_all / n as f64).sqrt() as f32 * 3.6).clamp(0.0, 1.0);
                    chunk_rms = Some((overall, bands));
                    first_sample_seen = true;
                }
                hdrs[i].dwFlags &= !WHDR_DONE;
                unsafe {
                    waveInAddBuffer(hwi, &mut hdrs[i], size_of::<WAVEHDR>() as u32);
                }
            }
        }
        if let Some((_overall, bands)) = chunk_rms {
            if last_ui_emit.elapsed() >= Duration::from_millis(33) {
                last_ui_emit = Instant::now();
                {
                    let mut st = shared.lock().unwrap();
                    if first_sample_seen {
                        st.voice_arming = false;
                    }
                    // Only overwrite bands if hardware telemetry isn't actively driving them
                    if !st.connected {
                        st.voice_bands = bands;
                    }
                }
                notify();
            }
        }
        std::thread::sleep(Duration::from_millis(12));
    }

    // Tail hold capture (matches hardware anti-clipping tail)
    std::thread::sleep(Duration::from_millis(90));
    unsafe {
        waveInStop(hwi);
        waveInReset(hwi);
    }
    for i in 0..3 {
        let n = (hdrs[i].dwBytesRecorded / 2) as usize;
        if (hdrs[i].dwFlags & WHDR_DONE) != 0 && n > 0 {
            recorded.extend_from_slice(&bufs[i][..n]);
        }
        unsafe {
            waveInUnprepareHeader(hwi, &mut hdrs[i], size_of::<WAVEHDR>() as u32);
        }
    }
    unsafe {
        waveInClose(hwi);
    }
    recorded
}

#[cfg(windows)]
pub fn post_asr_winhttp(wav_bytes: &[u8], cfg: &BuiltInAsrSettings) -> Result<String, String> {
    use std::ffi::OsStr;
    use std::mem::{size_of, zeroed};
    use std::os::windows::ffi::OsStrExt;
    use std::ptr::{null, null_mut};
    use windows_sys::Win32::Networking::WinHttp::{
        WinHttpAddRequestHeaders, WinHttpCloseHandle, WinHttpConnect, WinHttpCrackUrl, WinHttpOpen,
        WinHttpOpenRequest, WinHttpQueryDataAvailable, WinHttpQueryHeaders, WinHttpReadData,
        WinHttpReceiveResponse, WinHttpSendRequest, WinHttpSetTimeouts,
        URL_COMPONENTS, WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_ADDREQ_FLAG_ADD,
        WINHTTP_ADDREQ_FLAG_REPLACE, WINHTTP_FLAG_SECURE, WINHTTP_QUERY_FLAG_NUMBER,
        WINHTTP_QUERY_STATUS_CODE,
    };
    const INTERNET_SCHEME_HTTPS_VAL: i32 = 2;

    let endpoint = cfg.endpoint.trim();
    if endpoint.is_empty() {
        return Err("请先在「语音集成」页面填写 ASR API 地址".into());
    }
    if cfg.provider != "local" && cfg.api_key.trim().is_empty() {
        return Err("请先填写云端语音 API Key（或切换为本地 Whisper 服务）".into());
    }

    let to_wide = |s: &str| -> Vec<u16> {
        OsStr::new(s).encode_wide().chain(std::iter::once(0)).collect()
    };

    let url_wide = to_wide(endpoint);
    let mut host_buf = [0u16; 256];
    let mut path_buf = [0u16; 512];
    let mut extra_buf = [0u16; 256];
    let mut comps: URL_COMPONENTS = unsafe { zeroed() };
    comps.dwStructSize = size_of::<URL_COMPONENTS>() as u32;
    comps.lpszHostName = host_buf.as_mut_ptr();
    comps.dwHostNameLength = host_buf.len() as u32;
    comps.lpszUrlPath = path_buf.as_mut_ptr();
    comps.dwUrlPathLength = path_buf.len() as u32;
    comps.lpszExtraInfo = extra_buf.as_mut_ptr();
    comps.dwExtraInfoLength = extra_buf.len() as u32;

    let cracked = unsafe {
        WinHttpCrackUrl(url_wide.as_ptr(), (url_wide.len() - 1) as u32, 0, &mut comps)
    };
    if cracked == 0 {
        return Err(format!("无效的 API 地址：{}", endpoint));
    }

    let host_w = &host_buf[..comps.dwHostNameLength as usize];
    let mut host_z = host_w.to_vec();
    host_z.push(0);

    let mut path_z = path_buf[..comps.dwUrlPathLength as usize].to_vec();
    path_z.extend_from_slice(&extra_buf[..comps.dwExtraInfoLength as usize]);
    if path_z.is_empty() {
        path_z.push(b'/' as u16);
    }
    path_z.push(0);

    let is_https = comps.nScheme == INTERNET_SCHEME_HTTPS_VAL;
    let port = comps.nPort;

    let boundary = "----VibeRemoteAsrBoundary90210";
    let body = build_asr_multipart(boundary, wav_bytes, cfg);

    let ua = to_wide("VibeRemote/2.0");
    let verb = to_wide("POST");
    let mut headers_str = format!(
        "Content-Type: multipart/form-data; boundary={}\r\nAccept: application/json\r\n",
        boundary
    );
    if !cfg.api_key.trim().is_empty() {
        headers_str.push_str(&format!("Authorization: Bearer {}\r\n", cfg.api_key.trim()));
    }
    let headers_w = to_wide(&headers_str);

    unsafe {
        let h_session = WinHttpOpen(
            ua.as_ptr(),
            WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
            null(),
            null(),
            0,
        );
        if h_session.is_null() {
            return Err("无法初始化 Windows WinHTTP 会话".into());
        }
        let _ = WinHttpSetTimeouts(h_session, 6000, 6000, 15000, 20000);

        let h_connect = WinHttpConnect(h_session, host_z.as_ptr(), port, 0);
        if h_connect.is_null() {
            WinHttpCloseHandle(h_session);
            return Err("连接语音识别服务器失败，请检查网络或代理".into());
        }

        let flags = if is_https { WINHTTP_FLAG_SECURE } else { 0 };
        let h_req = WinHttpOpenRequest(
            h_connect,
            verb.as_ptr(),
            path_z.as_ptr(),
            null(),
            null(),
            null(),
            flags,
        );
        if h_req.is_null() {
            WinHttpCloseHandle(h_connect);
            WinHttpCloseHandle(h_session);
            return Err("创建 HTTP 请求失败".into());
        }

        let _ = WinHttpAddRequestHeaders(
            h_req,
            headers_w.as_ptr(),
            (headers_w.len() - 1) as u32,
            WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE,
        );

        let sent = WinHttpSendRequest(
            h_req,
            null(),
            0,
            body.as_ptr() as *const _,
            body.len() as u32,
            body.len() as u32,
            0,
        );
        if sent == 0 || WinHttpReceiveResponse(h_req, null_mut()) == 0 {
            WinHttpCloseHandle(h_req);
            WinHttpCloseHandle(h_connect);
            WinHttpCloseHandle(h_session);
            return Err("发送音频或等待 ASR 响应超时，请检查接口地址与网络".into());
        }

        let mut status_code: u32 = 0;
        let mut status_len = size_of::<u32>() as u32;
        let _ = WinHttpQueryHeaders(
            h_req,
            WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
            null(),
            &mut status_code as *mut u32 as *mut _,
            &mut status_len,
            null_mut(),
        );

        let mut resp_bytes = Vec::new();
        loop {
            let mut avail: u32 = 0;
            if WinHttpQueryDataAvailable(h_req, &mut avail) == 0 || avail == 0 {
                break;
            }
            let mut chunk = vec![0u8; avail as usize];
            let mut read: u32 = 0;
            if WinHttpReadData(h_req, chunk.as_mut_ptr() as *mut _, avail, &mut read) == 0
                || read == 0
            {
                break;
            }
            resp_bytes.extend_from_slice(&chunk[..read as usize]);
        }

        WinHttpCloseHandle(h_req);
        WinHttpCloseHandle(h_connect);
        WinHttpCloseHandle(h_session);

        let text_raw = String::from_utf8_lossy(&resp_bytes).into_owned();
        if status_code >= 400 {
            let detail = parse_asr_response(&text_raw)
                .err()
                .unwrap_or_else(|| text_raw.chars().take(120).collect());
            return Err(format!("HTTP {} · {}", status_code, detail));
        }
        parse_asr_response(&text_raw)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn wav_encoder_has_valid_riff_header() {
        let pcm = vec![0i16; 160];
        let wav = encode_wav_16k_mono(&pcm);
        assert_eq!(&wav[0..4], b"RIFF");
        assert_eq!(&wav[8..12], b"WAVE");
        assert_eq!(wav.len(), 44 + 320);
    }

    #[test]
    fn asr_parser_strips_sensevoice_tags() {
        let raw = r#"{"text":"<|zh|><|NEUTRAL|><|Speech|>帮我跑一遍单元测试"}"#;
        assert_eq!(parse_asr_response(raw).unwrap(), "帮我跑一遍单元测试");
    }

    #[test]
    fn multipart_payload_contains_model_and_wav() {
        let cfg = BuiltInAsrSettings::default();
        let wav = encode_wav_16k_mono(&[1, -1, 2, -2]);
        let body = build_asr_multipart("BOUND", &wav, &cfg);
        let as_str = String::from_utf8_lossy(&body);
        assert!(as_str.contains("FunAudioLLM/SenseVoiceSmall"));
        assert!(as_str.contains("filename=\"speech.wav\""));
    }
}
