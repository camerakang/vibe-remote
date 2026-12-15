import AVFoundation
import CoreAudio
import Foundation
import VibeRemoteCore

/// Event-driven CoreAudio monitor for zero-driver Vibe Remote UAC 1.0 microphone
/// and anti-hijack system default input protection. Zero background polling.
@MainActor
final class CoreAudioMicService {
    var onSnapshotUpdated: (([AudioInputDeviceSummary], AudioInputDeviceSummary?, String?) -> Void)?
    var onMeterLevel: ((Float) -> Void)?
    var onMicTestStateChanged: ((Bool, String?) -> Void)?

    private var policy = DefaultMicGuardPolicy()
    private var guardEnabled = true
    private var meetingMicMode = false
    private var listenersInstalled = false
    private var devicesListenerBlock: AudioObjectPropertyListenerBlock?
    private var defaultInputListenerBlock: AudioObjectPropertyListenerBlock?

    // Circuit breaker: avoid CoreAudio notification storm if an OS driver repeatedly rejects restore.
    private var recentRestoreTimestamps: [Date] = []

    private let meterQueue = DispatchQueue(label: "dev.vibecoding.remote.meter", qos: .userInitiated)
    private var meterCallback: AudioDeviceIOProcID?
    private var meterDeviceID: AudioDeviceID = 0
    private var meterUID: String?
    private var meterSession: UInt64 = 0
    private var meterStopTask: Task<Void, Never>?
    private var receivedAudio = false

    private var devicesAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDevices,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    private var defaultInputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultInputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )

    func updateGuardConfig(enabled: Bool, meetingMicMode: Bool) {
        self.guardEnabled = enabled
        self.meetingMicMode = meetingMicMode
        refreshAndGuard()
    }

    func start() {
        guard !listenersInstalled else { return }
        listenersInstalled = true

        let queue = DispatchQueue.main
        let devBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshAndGuard() }
        }
        let defBlock: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshAndGuard() }
        }
        devicesListenerBlock = devBlock
        defaultInputListenerBlock = defBlock

        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, queue, devBlock)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, queue, defBlock)
        refreshAndGuard()
    }

    func stop() {
        stopMicLevelTest(emitState: false)
        guard listenersInstalled else { return }
        listenersInstalled = false
        let queue = DispatchQueue.main
        if let devBlock = devicesListenerBlock {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &devicesAddress, queue, devBlock)
            devicesListenerBlock = nil
        }
        if let defBlock = defaultInputListenerBlock {
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, queue, defBlock)
            defaultInputListenerBlock = nil
        }
    }

    func refreshAndGuard() {
        let inputs = Self.enumerateInputDevices()
        if let uid = meterUID, !inputs.contains(where: { $0.uid == uid }) {
            stopMicLevelTest(error: "测试中的 Vibe Remote Mic 已断开。")
        }
        let currentDefault = Self.currentDefaultInputDevice(from: inputs)
        let action = policy.handleDefaultInputChanged(
            currentDefault: currentDefault,
            availableInputs: inputs,
            guardEnabled: guardEnabled,
            meetingMicMode: meetingMicMode
        )

        var notice: String?
        if case let .restore(targetUID, reason) = action {
            let now = Date()
            recentRestoreTimestamps.removeAll { now.timeIntervalSince($0) > 2.0 }
            if recentRestoreTimestamps.count < 3 {
                recentRestoreTimestamps.append(now)
                if Self.setSystemDefaultInput(uid: targetUID) {
                    notice = reason
                }
            }
        }
        let refreshedDefault = Self.currentDefaultInputDevice(from: inputs)
        onSnapshotUpdated?(inputs, refreshedDefault, notice)
    }

    /// Resolve the selected device again after authorization. Never open the default input.
    func runShortMicLevelTest(uid: String) {
        stopMicLevelTest(emitState: false)
        guard Self.enumerateInputDevices().contains(where: { $0.uid == uid && $0.isVibeRemoteMic }) else {
            onMicTestStateChanged?(false, "未检测到选定的 Vibe Remote Mic，请检查 USB 连接。")
            return
        }
        meterUID = uid
        let session = meterSession
        onMicTestStateChanged?(true, nil)
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            startHALMeter(uid: uid)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self, self.meterSession == session else { return }
                    if granted { self.startHALMeter(uid: uid) }
                    else { self.stopMicLevelTest(error: "请在系统设置中允许麦克风访问。") }
                }
            }
        default:
            stopMicLevelTest(error: "请在系统设置中允许麦克风访问。")
        }
    }

    private func startHALMeter(uid: String) {
        guard let device = Self.deviceID(forUID: uid), Self.hasInputChannels(deviceID: device) else {
            stopMicLevelTest(error: "选定的 Vibe Remote Mic 已断开。")
            return
        }
        // The HAL virtual stream format describes the IOProc buffers, not the 16-bit USB wire.
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreamFormat,
                                                 mScope: kAudioDevicePropertyScopeInput,
                                                 mElement: kAudioObjectPropertyElementMain)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &format) == noErr,
              format.mFormatID == kAudioFormatLinearPCM, format.mBitsPerChannel == 32,
              format.mFormatFlags & kAudioFormatFlagIsFloat != 0 else {
            stopMicLevelTest(error: "设备没有可读的 CoreAudio 浮点输入流。")
            return
        }
        let session = meterSession
        var callback: AudioDeviceIOProcID?
        let result = AudioDeviceCreateIOProcIDWithBlock(&callback, device, meterQueue) { [weak self] _, input, _, _, _ in
            guard input.pointee.mNumberBuffers > 0 else { return }
            let first = input.pointee.mBuffers
            guard let samples = first.mData, first.mDataByteSize >= 4 else { return }
            let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            let level = VibeMicSelection.rms(samples: UnsafeBufferPointer(start: samples.assumingMemoryBound(to: Float.self), count: count))
            // Only a scalar leaves the audio callback. No samples are stored.
            Task { @MainActor [weak self] in
                guard let self, self.meterSession == session else { return }
                self.receivedAudio = true
                self.onMeterLevel?(level)
            }
        }
        guard result == noErr, let callback else {
            stopMicLevelTest(error: "无法打开选定的 Vibe Remote Mic（\(result)）。")
            return
        }
        meterDeviceID = device
        meterCallback = callback
        let started = AudioDeviceStart(device, callback)
        guard started == noErr else {
            stopMicLevelTest(error: "启动 Vibe Remote Mic 失败（\(started)）。")
            return
        }
        meterStopTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            guard let self, self.meterSession == session else { return }
            self.stopMicLevelTest(error: self.receivedAudio ? nil : "未收到音频帧，请检查设备和麦克风权限。")
        }
    }

    func stopMicLevelTest(emitState: Bool = true, error: String? = nil) {
        meterSession &+= 1
        meterStopTask?.cancel()
        meterStopTask = nil
        meterUID = nil
        receivedAudio = false
        if let callback = meterCallback {
            AudioDeviceStop(meterDeviceID, callback)
            AudioDeviceDestroyIOProcID(meterDeviceID, callback)
            meterCallback = nil
        }
        meterDeviceID = 0
        onMeterLevel?(0)
        if emitState { onMicTestStateChanged?(false, error) }
    }

    // MARK: - CoreAudio HAL helpers

    private static func enumerateInputDevices() -> [AudioInputDeviceSummary] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize) == noErr,
              dataSize > 0 else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &dataSize, &deviceIDs) == noErr else {
            return []
        }

        var results: [AudioInputDeviceSummary] = []
        results.reserveCapacity(count)
        for id in deviceIDs where hasInputChannels(deviceID: id) {
            if let uid = stringProperty(deviceID: id, selector: kAudioDevicePropertyDeviceUID),
               let name = stringProperty(deviceID: id, selector: kAudioObjectPropertyName) {
                let model = stringProperty(deviceID: id, selector: kAudioDevicePropertyModelUID) ?? ""
                results.append(AudioInputDeviceSummary(uid: uid, name: name, modelUID: model))
            }
        }
        return results
    }

    private static func currentDefaultInputDevice(from inputs: [AudioInputDeviceSummary]) -> AudioInputDeviceSummary? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID) == noErr,
              devID != 0,
              let uid = stringProperty(deviceID: devID, selector: kAudioDevicePropertyDeviceUID) else {
            return nil
        }
        return inputs.first(where: { $0.uid == uid })
    }

    @discardableResult
    private static func setSystemDefaultInput(uid: String) -> Bool {
        guard let devID = deviceID(forUID: uid) else { return false }
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var mutableID = devID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, size, &mutableID) == noErr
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
        return ids.first { stringProperty(deviceID: $0, selector: kAudioDevicePropertyDeviceUID) == targetUID }
    }

    private static func hasInputChannels(deviceID: AudioDeviceID) -> Bool {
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

    private static func stringProperty(deviceID: AudioDeviceID, selector: AudioObjectPropertySelector) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var cfStr: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &cfStr) == noErr else { return nil }
        return cfStr?.takeRetainedValue() as String?
    }
}
