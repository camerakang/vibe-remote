import AVFoundation
import CoreAudio
import Foundation
import VibeRemoteCore

/// Zero-popup direct 16 kHz mono float32 PCM recorder using CoreAudio HAL IOProc
/// (prefers Vibe Remote Mic directly without altering macOS system default input;
/// smoothly falls back to system default input when hardware is unplugged).
final class DirectVoiceCaptureService: @unchecked Sendable {
    private let queue = DispatchQueue(label: "dev.vibecoding.remote.direct-capture", qos: .userInitiated)
    private let lock = NSLock()
    private var samples16k: [Float] = []
    private var isCapturing = false
    private var deviceID: AudioDeviceID = 0
    private var ioProcID: AudioDeviceIOProcID?
    private var sourceSampleRate: Double = 16000
    private var sourceChannels: Int = 1
    private var resamplePhase: Double = 0
    private var lastSample: Float = 0
    private var lastEmitTime: CFAbsoluteTime = 0

    var onLiveBands: (@Sendable ([UInt8]) -> Void)?

    var active: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isCapturing
    }

    func start(preferredUID: String?) -> String? {
        _ = stopAndDrain()

        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        if status == .denied || status == .restricted {
            return "请在「系统设置 → 隐私与安全性 → 麦克风」允许 Vibe Remote 权限"
        }
        if status == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { _ in }
        }

        guard let targetDev = Self.resolveCaptureDevice(preferredUID: preferredUID) else {
            return "未找到可用麦克风输入设备"
        }

        var fmtAddr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamFormat,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(targetDev, &fmtAddr, 0, nil, &size, &format) == noErr,
              format.mFormatID == kAudioFormatLinearPCM,
              format.mBitsPerChannel == 32,
              (format.mFormatFlags & kAudioFormatFlagIsFloat) != 0 else {
            return "选定麦克风不支持标准 CoreAudio 浮点音频流"
        }

        let sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 16000
        let channels = max(1, Int(format.mChannelsPerFrame))
        let isNonInterleaved = (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0

        lock.lock()
        samples16k.removeAll(keepingCapacity: true)
        samples16k.reserveCapacity(16000 * 8)
        sourceSampleRate = sampleRate
        sourceChannels = channels
        resamplePhase = 0
        lastSample = 0
        lastEmitTime = 0
        isCapturing = true
        lock.unlock()

        var proc: AudioDeviceIOProcID?
        let createErr = AudioDeviceCreateIOProcIDWithBlock(&proc, targetDev, queue) { [weak self] _, input, _, _, _ in
            guard let self else { return }
            let bufList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            guard let first = bufList.first, let rawPtr = first.mData, first.mDataByteSize >= 4 else { return }

            let totalFloats = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            let floatPtr = rawPtr.assumingMemoryBound(to: Float.self)
            let frameCount = isNonInterleaved ? totalFloats : (totalFloats / channels)
            guard frameCount > 0 else { return }

            // Extract mono frames
            var mono = [Float](repeating: 0, count: frameCount)
            if isNonInterleaved || channels == 1 {
                for i in 0..<frameCount {
                    mono[i] = floatPtr[i]
                }
            } else {
                let invCh = 1.0 / Float(channels)
                for i in 0..<frameCount {
                    var sum: Float = 0
                    let base = i * channels
                    for ch in 0..<channels {
                        sum += floatPtr[base + ch]
                    }
                    mono[i] = sum * invCh
                }
            }

            self.ingestMonoChunk(mono)
        }

        guard createErr == noErr, let proc else {
            lock.lock()
            isCapturing = false
            lock.unlock()
            return "无法打开 CoreAudio 录音通道 (\(createErr))"
        }

        let startErr = AudioDeviceStart(targetDev, proc)
        guard startErr == noErr else {
            AudioDeviceDestroyIOProcID(targetDev, proc)
            lock.lock()
            isCapturing = false
            lock.unlock()
            return "启动 CoreAudio 录音流失败 (\(startErr))"
        }

        lock.lock()
        deviceID = targetDev
        ioProcID = proc
        lock.unlock()
        return nil
    }

    @discardableResult
    func stopAndDrain() -> [Float] {
        lock.lock()
        let dev = deviceID
        let proc = ioProcID
        deviceID = 0
        ioProcID = nil
        isCapturing = false
        lock.unlock()

        if let proc, dev != 0 {
            AudioDeviceStop(dev, proc)
            AudioDeviceDestroyIOProcID(dev, proc)
        }

        lock.lock()
        let drained = samples16k
        samples16k.removeAll(keepingCapacity: false)
        lock.unlock()
        return drained
    }

    private func ingestMonoChunk(_ mono: [Float]) {
        lock.lock()
        guard isCapturing else {
            lock.unlock()
            return
        }
        // Cap at 120 seconds (1.92M samples) to keep memory strictly bounded
        let maxSamples = 16000 * 120
        if samples16k.count < maxSamples {
            if abs(sourceSampleRate - 16000.0) < 1.0 {
                samples16k.append(contentsOf: mono)
            } else {
                // Linear resampler from hardware sample rate (e.g., 48kHz / 44.1kHz) to 16kHz
                let step = sourceSampleRate / 16000.0
                var pos = resamplePhase
                let n = Double(mono.count)
                while pos < n {
                    let idx = Int(pos)
                    let frac = Float(pos - Double(idx))
                    let s0 = idx == 0 ? lastSample : mono[idx - 1]
                    let s1 = mono[min(idx, mono.count - 1)]
                    samples16k.append(s0 + (s1 - s0) * frac)
                    pos += step
                }
                resamplePhase = pos - n
                if let tail = mono.last {
                    lastSample = tail
                }
            }
        }
        let now = CFAbsoluteTimeGetCurrent()
        let shouldEmit = (now - lastEmitTime) >= 0.033
        if shouldEmit {
            lastEmitTime = now
        }
        let cb = onLiveBands
        lock.unlock()

        if shouldEmit, let cb {
            let bands = Self.compute11Bands(mono)
            cb(bands)
        }
    }

    private static func compute11Bands(_ samples: [Float]) -> [UInt8] {
        let n = samples.count
        guard n > 0 else { return Array(repeating: 24, count: 11) }
        let step = max(1, n / 11)
        var out = [UInt8](repeating: 24, count: 11)
        for b in 0..<11 {
            let s0 = min(b * step, n)
            let s1 = min((b + 1) * step, n)
            if s1 > s0 {
                var sq: Float = 0
                for i in s0..<s1 {
                    let v = samples[i]
                    sq += v * v
                }
                let rms = sqrt(sq / Float(s1 - s0))
                let db: Float = rms > 1e-5 ? 20.0 * log10(rms) : -80.0
                let norm = max(0, min(1, (db + 54.0) / 36.0))
                let shaped = pow(norm, 0.72) * 0.92 + 0.08
                out[b] = UInt8(max(18, min(255, Int(shaped * 255.0))))
            }
        }
        return out
    }

    private static func resolveCaptureDevice(preferredUID: String?) -> AudioDeviceID? {
        if let uid = preferredUID, let dev = deviceID(forUID: uid), hasInputChannels(dev) {
            return dev
        }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr,
              devID != 0, hasInputChannels(devID) else {
            return nil
        }
        return devID
    }

    private static func deviceID(forUID targetUID: String) -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else { return nil }
        for id in ids {
            var uidAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyDeviceUID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            var cfStr: Unmanaged<CFString>?
            var uidSize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(id, &uidAddr, 0, nil, &uidSize, &cfStr) == noErr,
               let uid = cfStr?.takeRetainedValue() as String?,
               uid == targetUID {
                return id
            }
        }
        return nil
    }

    private static func hasInputChannels(_ deviceID: AudioDeviceID) -> Bool {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: kAudioDevicePropertyScopeInput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(deviceID, &addr, 0, nil, &size) == noErr, size > 0 else { return false }
        let raw = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { raw.deallocate() }
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, raw) == noErr else { return false }
        let listPtr = UnsafeMutableAudioBufferListPointer(raw.assumingMemoryBound(to: AudioBufferList.self))
        return listPtr.reduce(0) { $0 + Int($1.mNumberChannels) } > 0
    }
}
