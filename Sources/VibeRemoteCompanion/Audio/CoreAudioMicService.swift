import CoreAudio
import Foundation
import VibeRemoteCore

/// Event-driven pure-CoreAudio monitor for zero-driver Vibe Remote UAC 1.0 microphone
/// and anti-hijack system default input protection. Zero AVFoundation dependency and zero idle polling.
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

    // Pure CoreAudio HAL IOProc allocated ONLY during the 3-second manual mic test, destroyed immediately after.
    private var activeMeterDeviceID: AudioDeviceID = 0
    private var activeIOProcID: AudioDeviceIOProcID?
    private var meterStopWorkItem: DispatchWorkItem?
    private var meterSawNonZeroSample = false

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
        if listenersInstalled {
            refreshAndGuard()
        }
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

    /// Runs a lightweight 3-second input level test using pure CoreAudio HAL (preferring Vibe Remote Mic
    /// directly even while Default Mic Guard keeps the MacBook/AirPods mic as system default).
    func runShortMicLevelTest() {
        stopMicLevelTest(emitState: false)
        onMicTestStateChanged?(true, nil)
        meterSawNonZeroSample = false

        let inputs = Self.enumerateInputDevices()
        let targetUID = inputs.first(where: \.isVibeRemoteMic)?.uid
            ?? Self.currentDefaultInputDevice(from: inputs)?.uid
        guard let targetUID, let devID = Self.deviceID(forUID: targetUID) else {
            onMeterLevel?(0)
            onMicTestStateChanged?(false, "当前无可用麦克风输入设备")
            return
        }

        let meterQueue = DispatchQueue(label: "dev.vibecoding.mic-meter", qos: .userInteractive)
        var procID: AudioDeviceIOProcID?
        let createStatus = AudioDeviceCreateIOProcIDWithBlock(&procID, devID, meterQueue) { [weak self] _, inInputData, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inInputData))
            var sumSq: Float = 0
            var count = 0
            for buf in buffers {
                guard let mData = buf.mData, buf.mDataByteSize >= 4 else { continue }
                let sampleCount = Int(buf.mDataByteSize) / MemoryLayout<Float>.size
                let ptr = mData.assumingMemoryBound(to: Float.self)
                for i in 0..<sampleCount {
                    let s = ptr[i]
                    sumSq += s * s
                }
                count += sampleCount
            }
            guard count > 0 else { return }
            let rms = sqrt(sumSq / Float(count))
            let hasSignal = rms > 1e-6
            let normalized: Float = hasSignal ? min(1.0, max(0.05, rms * 6.5)) : 0.02
            Task { @MainActor [weak self] in
                guard let self, self.activeIOProcID != nil else { return }
                if hasSignal { self.meterSawNonZeroSample = true }
                self.onMeterLevel?(normalized)
            }
        }

        guard createStatus == noErr, let procID else {
            onMeterLevel?(0)
            onMicTestStateChanged?(false, "无法打开音频输入设备（请检查系统麦克风权限）")
            return
        }

        let startStatus = AudioDeviceStart(devID, procID)
        guard startStatus == noErr else {
            AudioDeviceDestroyIOProcID(devID, procID)
            onMeterLevel?(0)
            onMicTestStateChanged?(false, "启动麦克风采集失败，请在「隐私与安全性 → 麦克风」中允许 Vibe Remote。")
            return
        }

        activeMeterDeviceID = devID
        activeIOProcID = procID

        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            let sawSignal = self.meterSawNonZeroSample
            self.stopMicLevelTest(emitState: false)
            if !sawSignal {
                self.onMicTestStateChanged?(false, "未检测到声音信号；若未弹窗授权，请在「系统设置 → 隐私与安全性 → 麦克风」中开启权限。")
            } else {
                self.onMicTestStateChanged?(false, nil)
            }
        }
        meterStopWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: item)
    }

    func stopMicLevelTest(emitState: Bool = true) {
        meterStopWorkItem?.cancel()
        meterStopWorkItem = nil
        if let procID = activeIOProcID, activeMeterDeviceID != 0 {
            AudioDeviceStop(activeMeterDeviceID, procID)
            AudioDeviceDestroyIOProcID(activeMeterDeviceID, procID)
            activeIOProcID = nil
            activeMeterDeviceID = 0
        }
        onMeterLevel?(0)
        if emitState {
            onMicTestStateChanged?(false, nil)
        }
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
                results.append(AudioInputDeviceSummary(uid: uid, name: name))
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
