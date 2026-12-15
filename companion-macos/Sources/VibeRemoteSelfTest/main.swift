import Foundation
import VibeRemoteCore

private final class Suite {
    var passed = 0
    var failed = 0

    func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        if condition() {
            passed += 1
            print("  [PASS] \(name)")
        } else {
            failed += 1
            fputs("  [FAIL] \(name)\n", stderr)
        }
    }
}

private func runAll() {
let suite = Suite()
func check(_ condition: @autoclosure () -> Bool, _ name: String) {
    suite.check(condition(), name)
}

print("==> Running VibeRemoteCore Comprehensive Self-Test Suite")

// 1. CRC16-CCITT Standard Vector & VendorHIDPacket 64B framing
do {
    let stdBytes = Array("123456789".utf8)
    check(CRC16CCITT.compute(stdBytes) == 0x29B1, "CRC16-CCITT standard test vector '123456789' == 0x29B1")

    let status = DeviceStatusPayload(
        remoteFirmware: FirmwareVersion(1, 2, 3),
        dongleFirmware: FirmwareVersion(1, 0, 4),
        batteryPercent: 87,
        isCharging: true,
        connectionMode: .wireless24G,
        activeProfileIndex: 2,
        mirrorLeftHand: true,
        wirelessChannel: 11,
        rssiDBm: -48,
        isHoldLocked: false
    )
    let pkt = VendorHIDPacket(command: .getStatus, sequence: 42, payload: status.encode())
    let wire = try pkt.encode()
    check(wire.count == 64, "VendorHIDPacket wire size == 64 bytes")
    check(wire[0] == 0x56 && wire[1] == 0x01 && wire[2] == 42 && wire[3] == 14, "VendorHIDPacket header bytes match firmware C++ exact layout")

    let decoded = try VendorHIDPacket.decode(wire)
    check(decoded == pkt, "VendorHIDPacket decode matches original")

    let decodedStatus = DeviceStatusPayload.decode(decoded.payload)
    check(decodedStatus == status, "DeviceStatusPayload roundtrip exact match (incl. signed RSSI -48)")

    // Cross-language 3-way golden byte vectors (100% identical across Swift, Firmware C++, and WebHID JS)
    let toHex: (Data) -> String = { $0.map { String(format: "%02x", $0) }.joined() }
    check(
        toHex(wire) == "56012a0e01020301000457010102010bd0000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000e998",
        "64B GET_STATUS frame matches Firmware C++ & WebHID JS byte-for-byte (CRC 0x98E9)"
    )
    let goldenDSP = try VendorHIDPacket(
        command: .audioDSPCfg,
        sequence: 7,
        payload: AudioDSPConfig(micGainDB: 12, softMuteMs: 25, releaseDeclickMs: 18, tailHoldMs: 160, pttMode: .smartToggle, autoStopSec: 600).encode()
    ).encode()
    check(
        toHex(goldenDSP) == "560507080c1912a0000158020000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000b21e",
        "64B AUDIO_DSP_CFG frame matches Firmware C++ & WebHID JS byte-for-byte (CRC 0x1EB2)"
    )
    let goldenFB = try VendorHIDPacket(
        command: .feedbackCfg,
        sequence: 8,
        payload: FeedbackConfig(mirrorLeftHand: true, hapticLevel: .crisp, ledBrightness: 80, ledRMSBreath: true, meetingMicMode: true).encode()
    ).encode()
    check(
        toHex(goldenFB) == "5606080501035001010000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000000ddf6",
        "64B FEEDBACK_CFG frame matches Firmware C++ & WebHID JS byte-for-byte (CRC 0xF6DD)"
    )

    // Negative / corruption tests
    var corrupted = wire
    corrupted[10] ^= 0xFF
    var errKind = ""
    do { _ = try VendorHIDPacket.decode(corrupted) } catch VendorHIDError.crcMismatch { errKind = "crc" }
    check(errKind == "crc", "Corrupted packet rejected with .crcMismatch")

    errKind = ""
    do { _ = try VendorHIDPacket.decode(Data(repeating: 0, count: 63)) } catch VendorHIDError.invalidPacketLength(63) { errKind = "len" }
    check(errKind == "len", "63-byte truncated frame rejected with .invalidPacketLength")

    var badReportID = wire
    badReportID[0] = 0x00
    errKind = ""
    do { _ = try VendorHIDPacket.decode(badReportID) } catch VendorHIDError.invalidReportID(0x00) { errKind = "rid" }
    check(errKind == "rid", "Wrong ReportID rejected with .invalidReportID")

    var badCmd = wire
    badCmd[1] = 0xFE
    errKind = ""
    do { _ = try VendorHIDPacket.decode(badCmd) } catch VendorHIDError.unknownCommand(0xFE) { errKind = "cmd" }
    check(errKind == "cmd", "Unknown command opcode rejected with .unknownCommand")

    var badPlen = wire
    badPlen[3] = 59
    errKind = ""
    do { _ = try VendorHIDPacket.decode(badPlen) } catch VendorHIDError.invalidPayloadLength(59) { errKind = "plen" }
    check(errKind == "plen", "Payload length > 58 rejected with .invalidPayloadLength")

    errKind = ""
    do {
        _ = try VendorHIDPacket(command: .writeConfig, payload: Data(repeating: 1, count: 59)).encode()
    } catch VendorHIDError.payloadTooLarge(59) { errKind = "large" }
    check(errKind == "large", "Encoding >58B payload rejected with .payloadTooLarge")
} catch {
    check(false, "VendorHIDPacket threw unexpected error: \(error)")
}

// 2. Sub-payloads + Post-init mutation clamping on encode()
do {
    var dsp = AudioDSPConfig(micGainDB: 12, softMuteMs: 25, releaseDeclickMs: 18, tailHoldMs: 160, pttMode: .smartToggle, autoStopSec: 600)
    let dspWire = try VendorHIDPacket(command: .audioDSPCfg, sequence: 1, payload: dsp.encode()).encode()
    let dspDec = AudioDSPConfig.decode(try VendorHIDPacket.decode(dspWire).payload)
    check(dspDec == dsp, "AudioDSPConfig 64B roundtrip")

    // Mutate fields out of bounds after init -> encode() must clamp defensively!
    dsp.micGainDB = 99
    dsp.softMuteMs = 200
    dsp.releaseDeclickMs = 200
    dsp.tailHoldMs = 999
    dsp.autoStopSec = 10
    let clampedDSP = AudioDSPConfig.decode(dsp.encode())
    check(
        clampedDSP?.micGainDB == 18 &&
        clampedDSP?.softMuteMs == 60 &&
        clampedDSP?.releaseDeclickMs == 40 &&
        clampedDSP?.tailHoldMs == 300 &&
        clampedDSP?.autoStopSec == 60,
        "AudioDSPConfig.encode() defensively clamps out-of-range mutated properties"
    )

    var fb = FeedbackConfig(mirrorLeftHand: true, hapticLevel: .crisp, ledBrightness: 80, ledRMSBreath: true, meetingMicMode: true)
    let fbWire = try VendorHIDPacket(command: .feedbackCfg, sequence: 2, payload: fb.encode()).encode()
    let fbDec = FeedbackConfig.decode(try VendorHIDPacket.decode(fbWire).payload)
    check(fbDec == fb, "FeedbackConfig 64B roundtrip")
    let meeting = try VendorHIDPacket(command: .meetingMicEvent, sequence: 9, payload: Data([1])).encode()
    let meetingEvent = try VendorHIDPacket.decode(meeting)
    check(meeting[1] == 0x13 && meetingEvent.payload == Data([1]), "USB meeting switch event is distinct from settings replies")

    fb.ledBrightness = 250
    check(FeedbackConfig.decode(fb.encode())?.ledBrightness == 100, "FeedbackConfig.encode() clamps ledBrightness <= 100")

    let bands: [UInt8] = [10, 40, 80, 120, 180, 240, 190, 130, 90, 45, 15]
    let tel = VoiceTelemetryPayload(voiceState: .handsFreeLock, rmsLevel: 210, bands11: bands)
    let telWire = try VendorHIDPacket(command: .voiceTelemetry, sequence: 3, payload: tel.encode()).encode()
    let telDec = VoiceTelemetryPayload.decode(try VendorHIDPacket.decode(telWire).payload)
    check(telDec == tel, "VoiceTelemetryPayload (11 bands + handsFreeLock) 64B roundtrip")

    // Short bands padded cleanly to 11
    let shortTel = VoiceTelemetryPayload(voiceState: .streaming, rmsLevel: 77, bands11: [1, 2, 3])
    check(shortTel.bands11.count == 11 && shortTel.bands11[10] == 77, "VoiceTelemetryPayload pads short band arrays to 11")

    let live = LiveInputEventPayload(control: .wheel, phase: .rotatedCW)
    let liveWire = try VendorHIDPacket(command: .liveInputEvent, sequence: 4, payload: live.encode()).encode()
    let liveDec = LiveInputEventPayload.decode(try VendorHIDPacket.decode(liveWire).payload)
    check(liveDec == live, "LiveInputEventPayload 64B roundtrip")

    let macro = MacroEventPayload(macroID: 2, actionType: .pastePhrase)
    let macroWire = try VendorHIDPacket(command: .macroEvent, sequence: 5, payload: macro.encode()).encode()
    let macroDec = MacroEventPayload.decode(try VendorHIDPacket.decode(macroWire).payload)
    check(macroDec == macro, "MacroEventPayload 64B roundtrip")
} catch {
    check(false, "Sub-payload test threw: \(error)")
}

// 3. HardwareModel, VoiceState alignment with firmware PTTStateMachine, VoiceHotkey modifier detection
do {
    check(VibeControlID.leftColumn.count == 7 && VibeControlID.rightColumn.count == 7, "14 controls cleanly split 7 left / 7 right")
    check(Set(VibeControlID.leftColumn + VibeControlID.rightColumn).count == 14, "No duplicate controls across columns")
    check(Set(VibeControlID.allCases.map(\.wireIndex)) == Set(0..<14), "All 14 controls have unique contiguous wire indices 0..13")
    let allInvolution = VibeControlID.allCases.allSatisfy { $0.mirroredPartner.mirroredPartner == $0 }
    check(allInvolution, "Left/Right mirror transform is a mathematical involution")
    check(Handedness.rightDefault.voiceControl == .sideRight && Handedness.leftMirrored.voiceControl == .sideLeft, "Handedness swaps PTT/Fn side keys")

    // Critical regression check: TailHold MUST remain active so dictation isn't cut off 150ms early!
    check(!VoiceState.idle.isActive, "VoiceState.idle.isActive == false")
    check(VoiceState.preWarm.isActive, "VoiceState.preWarm.isActive == true")
    check(VoiceState.streaming.isActive, "VoiceState.streaming.isActive == true")
    check(VoiceState.handsFreeLock.isActive, "VoiceState.handsFreeLock.isActive == true")
    check(VoiceState.tailHold.isActive, "VoiceState.tailHold.isActive == true (matches firmware PTTStateMachine)")

    // VoiceHotkey modifier-only classification & zero-conflict F19/F20 presets
    let f19 = VoiceHotkey.presets.first(where: { $0.keyCode == 80 })!
    let combo = VoiceHotkey.presets.first(where: { $0.keyCode == 15 && $0.useControl && $0.useShift })!
    let fnOnly = VoiceHotkey.presets.first(where: { $0.useFnOnly })!
    let rightOpt = VoiceHotkey.presets.first(where: { $0.keyCode == 61 })!
    check(!f19.isModifierOnly, "Zero-conflict F19 preset is NOT modifier-only")
    check(!combo.isModifierOnly, "Ctrl+Shift+R is NOT modifier-only")
    check(fnOnly.isModifierOnly, "Fn preset IS modifier-only (.flagsChanged)")
    check(rightOpt.isModifierOnly, "Right Option preset IS modifier-only (.flagsChanged)")
}

// 4. ButtonMappingStore: Per-App Override + Mirror + Global Pruning + JSON Persistence Roundtrip
do {
    var store = ButtonMappingStore()
    let t3Dial = store.action(profileID: "t3code", layer: .layer0Primary, physicalControl: .dial, trigger: .cw, handedness: .rightDefault)
    check(t3Dial.label == "下一线程", "T3 Code default override resolves dial CW -> 下一线程")
    check(store.isOverridden(profileID: "t3code", layer: .layer0Primary, physicalControl: .dial, trigger: .cw, handedness: .rightDefault), "T3 Code dial CW marked overridden")

    // Left-hand mirror swaps physical k1 <-> logical k2
    let k1Right = store.action(profileID: "t3code", layer: .layer0Primary, physicalControl: .k1, trigger: .single, handedness: .rightDefault)
    let k2Left = store.action(profileID: "t3code", layer: .layer0Primary, physicalControl: .k2, trigger: .single, handedness: .leftMirrored)
    check(k1Right == k2Left, "Left-hand mirror maps physical K2 to logical K1 seamlessly")

    // Edit & clear override
    let custom = KeyAction(label: "测试自定义", category: .shortcut, shortcutDisplay: "⌘T")
    store.setAction(custom, profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault)
    check(store.isOverridden(profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault), "Edited per-app key becomes overridden")

    // Editing global to match the override must prune redundant override automatically
    store.setAction(custom, profileID: "global", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault)
    check(!store.isOverridden(profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault), "Updating global to match override prunes redundant override")

    // Clear override
    store.setAction(KeyAction(label: "临时", category: .shortcut), profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault)
    store.clearOverride(profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault)
    check(!store.isOverridden(profileID: "t3code", layer: .layer0Primary, physicalControl: .k7, trigger: .single, handedness: .rightDefault), "Cleared override falls back to global")

    // Full JSON persistence roundtrip for dictionary with MappingKey struct keys
    let encoded = try JSONEncoder().encode(store)
    let decoded = try JSONDecoder().decode(ButtonMappingStore.self, from: encoded)
    check(decoded == store, "ButtonMappingStore JSON Codable roundtrip preserves all bindings and overrides")
} catch {
    check(false, "ButtonMappingStore Codable test threw: \(error)")
}

// 5. VibeAppSettings Resilient Forward-Compatible Decoding (legacy settings.json without new keys)
do {
    let legacyJSON = """
    {
      "handedness": "leftMirrored",
      "protectDefaultMic": false,
      "appIntegrations": [
        {
          "id": "t3code",
          "name": "T3 Code",
          "bundleIDs": ["com.t3.code"],
          "profileID": "t3code",
          "description": "legacy entry",
          "autoSwitchProfile": true,
          "autoFocusComposer": true
        }
      ]
    }
    """.data(using: .utf8)!
    let decoded = try JSONDecoder().decode(VibeAppSettings.self, from: legacyJSON)
    check(decoded.handedness == .leftMirrored, "Legacy settings.json preserves handedness")
    check(decoded.protectDefaultMic == false, "Legacy settings.json preserves protectDefaultMic")
    check(decoded.appearance == .system, "Legacy settings.json defaults missing appearance to .system")
    check(decoded.voiceDeliveryMode == .localOffline, "Legacy settings.json upgrades missing voiceDeliveryMode to .localOffline")
    check(decoded.localASR.activeModelID == "sensevoice-small-q8" && decoded.localASR.accelerator == .auto, "Legacy settings.json initializes LocalASRSettings defaults")
    check(decoded.experimentalAutoFocus == false, "Legacy settings.json defaults experimentalAutoFocus to false")
    check(decoded.appIntegrations.count == 1 && decoded.appIntegrations[0].isCustom == false, "Legacy AppIntegrationEntry defaults missing isCustom to false")
} catch {
    check(false, "VibeAppSettings legacy JSON decode failed: \(error)")
}

// 6. PromptMacroStore: ASCII sanitization, slot exclusivity, 4000-char cap, invalid JSON rejection
do {
    var prompts = PromptMacroStore()
    check(prompts.macro(forSlot: .k8Long)?.shortLabel == "继续执行", "Default K8 long macro loaded")
    check(prompts.macro(forWireID: 0)?.id == "continue" && prompts.macro(forWireID: 4)?.id == "summary", "Wire macro IDs 0..4 resolve exact default slots")
    check(prompts.macro(forWireID: 99) == nil, "Out-of-range wire macro ID returns nil")

    let hugeText = String(repeating: "测", count: 4500)
    let dirty = PromptMacro(shortLabel: "测试", fullPrompt: hugeText, hardwareASCIIFallback: "run tests 中文测试\n\t " + String(repeating: "a", count: 80), assignedSlot: .fnK7)
    check(dirty.fullPrompt.count == PromptMacro.maxFullPromptChars, "Full prompt capped at 4000 characters")
    check(PromptMacro.isValidHardwareASCII(dirty.hardwareASCIIFallback), "Hardware ASCII fallback strips non-ASCII/control chars and caps <= 48B")
    check(dirty.hardwareASCIIFallback.utf8.count <= 48, "Hardware ASCII byte length <= 48")

    prompts.upsert(dirty)
    let fnK7BoundCount = prompts.macros.filter { $0.assignedSlot == .fnK7 }.count
    check(fnK7BoundCount == 1 && prompts.macro(forSlot: .fnK7)?.shortLabel == "测试", "Slot assignment enforces 1:1 exclusivity")

    let json = try prompts.exportJSON()
    let restored = try PromptMacroStore.importJSON(json)
    check(restored.macro(forSlot: .fnK7)?.shortLabel == "测试", "PromptMacroStore JSON export/import preserves slot binding")

    var rejectedBadJSON = false
    do { _ = try PromptMacroStore.importJSON(Data("{bad json".utf8)) } catch { rejectedBadJSON = true }
    check(rejectedBadJSON, "Malformed JSON cleanly throws error on import")
} catch {
    check(false, "PromptMacroStore test threw: \(error)")
}

// 7. DefaultMicGuardPolicy state machine (full transition coverage)
do {
    let macMic = AudioInputDeviceSummary(uid: "BuiltInMic", name: "MacBook Pro 麦克风")
    let airPods = AudioInputDeviceSummary(uid: "AirPodsPro", name: "AirPods Pro")
    let studioMic = AudioInputDeviceSummary(uid: "ShureMV7", name: "Shure MV7")
    let vibeMic = AudioInputDeviceSummary(uid: "VibeUAC1", name: "Vibe Remote Mic")
    let all = [macMic, airPods, studioMic, vibeMic]

    var guardPolicy = DefaultMicGuardPolicy()
    check(guardPolicy.handleDefaultInputChanged(currentDefault: nil, availableInputs: all, guardEnabled: true, meetingMicMode: false) == .none, "Nil default device returns .none safely")

    let step1 = guardPolicy.handleDefaultInputChanged(currentDefault: airPods, availableInputs: all, guardEnabled: true, meetingMicMode: false)
    check(step1 == .none && guardPolicy.preferredNonVibeUID == "AirPodsPro", "Remembers user's active AirPods mic")

    // User switches to Studio Mic
    _ = guardPolicy.handleDefaultInputChanged(currentDefault: studioMic, availableInputs: all, guardEnabled: true, meetingMicMode: false)
    let step2 = guardPolicy.handleDefaultInputChanged(currentDefault: vibeMic, availableInputs: all, guardEnabled: true, meetingMicMode: false)
    if case let .restore(uid, _) = step2 {
        check(uid == "ShureMV7", "Restores latest preferred mic (Shure MV7) when Vibe Remote Mic hijacks default input")
    } else {
        check(false, "Expected .restore when Vibe Remote Mic hijacks default input")
    }

    // Guard disabled -> allows Vibe Remote Mic
    check(guardPolicy.handleDefaultInputChanged(currentDefault: vibeMic, availableInputs: all, guardEnabled: false, meetingMicMode: false) == .none, "Guard disabled allows Vibe Remote Mic")

    // Meeting mic mode -> allows Vibe Remote Mic
    check(guardPolicy.handleDefaultInputChanged(currentDefault: vibeMic, availableInputs: all, guardEnabled: true, meetingMicMode: true) == .none, "Meeting mic mode allows Vibe Remote Mic as system default")

    // If preferred mic unplugged -> falls back to MacBook Built-in mic
    let step4 = guardPolicy.handleDefaultInputChanged(currentDefault: vibeMic, availableInputs: [macMic, vibeMic], guardEnabled: true, meetingMicMode: false)
    if case let .restore(uid, _) = step4 {
        check(uid == "BuiltInMic", "Falls back to MacBook Pro mic when prior preferred mic is unavailable")
    } else {
        check(false, "Expected fallback restore to BuiltInMic")
    }

    // If Vibe Remote Mic is the ONLY input -> gracefully returns .none
    check(guardPolicy.handleDefaultInputChanged(currentDefault: vibeMic, availableInputs: [vibeMic], guardEnabled: true, meetingMicMode: false) == .none, "Returns .none gracefully when Vibe Remote Mic is the sole input device")
}

// 8. Hardware mapping pages. Editing one slot must not clobber adjacent hardware actions.
do {
    let prompts = PromptMacroStore()
    let key = MappingKey(layer: .layer1Fn, control: .k1, trigger: .double)
    let source = Data([1,1,6, 2,233,0, 0,0,0, 6,4,0])
    var page = try HardwareMappingPage.decode(source)
    let custom = KeyAction(label: "命令面板", shortcutDisplay: "⌘⇧P")
    var store = ButtonMappingStore()
    store.setAction(custom, profileID: "t3code", layer: key.layer, physicalControl: .k2,
                    trigger: key.trigger, handedness: .leftMirrored)
    try page.apply(store: store, profileID: "t3code", prompts: prompts, only: key)
    check(page.payload == Data([1,1,6, 2,233,0, 1,10,19, 6,4,0]), "Mirrored Fn K2 double-click encodes as logical K1 GUI+Shift+P")
    var restored = ButtonMappingStore()
    page.read(into: &restored, profileID: "t3code", prompts: prompts)
    var copy = HardwareMappingPage(profile: 1, layer: key.layer, control: key.control)
    try copy.apply(store: restored, profileID: "t3code", prompts: prompts)
    check(copy == page, "Read/write roundtrip preserves keyboard, media and ASCII macro slots")
    check(HardwareAction.shortcut("Ctrl+Shift+R") == HardwareAction(1, 3, 21), "Text modifiers and HID usages")
    check(HardwareAction.shortcut("⌘A ⌫") == nil, "Reject non-encodable shortcut sequences")
    check(HardwareAction.encode(.disabled, prompts: prompts) == HardwareAction(5, 0, 0), "Disabled differs from inherited action")
    check(HardwareAction.encode(KeyAction(label: "测试", category: .promptMacro, promptMacroID: "tests"), prompts: prompts) == HardwareAction(3,2,0), "Prompt macro resolves assigned slot")
    check(HardwareMappingPage.all(profile: 1).count == 26, "Two layers, side key mappings only on layer 0")
    check((try? HardwareMappingPage.decode(Data(source.dropLast()))) == nil, "Reject truncated mapping page")
    for profile in AppProfileDescriptor.builtIn {
        for var mapping in HardwareMappingPage.all(profile: profile.hardwareProfileIndex) {
            try mapping.apply(store: ButtonMappingStore(), profileID: profile.id, prompts: prompts)
        }
    }
    check(true, "All factory profiles encodable")
} catch {
    check(false, "Hardware mapping threw: \(error)")
}

// 9. Manual input selection must never measure an unrelated system microphone.
do {
    let builtIn = AudioInputDeviceSummary(uid: "Mic", name: "MacBook Mic")
    let wired = AudioInputDeviceSummary(uid: "AppleUSBAudioEngine:VC-ABC:1", name: "Vibe Remote Mic", modelUID: "USB:303A:8201")
    let dongle = AudioInputDeviceSummary(uid: "AppleUSBAudioEngine:VC-DEF:1", name: "Vibe Remote Mic", modelUID: "USB:303A:8202")
    let inputs = [builtIn, wired, dongle]
    check(VibeMicSelection.preferred(in: [builtIn], selectedUID: "Mic", serial: nil, productID: nil) == nil,
          "Never fall back to system microphone")
    check(VibeMicSelection.preferred(in: inputs, selectedUID: nil, serial: nil, productID: nil) == nil,
          "Ambiguous microphone selection requires a user choice")
    check(VibeMicSelection.preferred(in: inputs, selectedUID: nil, serial: "VC-DEF", productID: 0x8201) == dongle,
          "HID serial identifies same-name UAC input before PID")
    check(VibeMicSelection.preferred(in: inputs, selectedUID: nil, serial: nil, productID: 0x8201) == wired,
          "USB product ID selects matching UAC input")
    check(VibeMicSelection.preferred(in: inputs, selectedUID: wired.uid, serial: "VC-DEF", productID: 0x8202) == wired,
          "Explicit microphone UID takes precedence")
    let silence: [Float] = [0, 0, 0]
    let tone: [Float] = [0.25, -0.25, 0.25, -0.25]
    check(silence.withUnsafeBufferPointer { VibeMicSelection.rms(samples: $0) } == 0, "Silence displays exactly zero")
    check(tone.withUnsafeBufferPointer { VibeMicSelection.rms(samples: $0) } == 0.25, "RMS uses the actual sample level")
}

// 10. Local Metal GPU & Cloud ASR Codec, Model Catalog, and Transcript Sanitizer (v2.0.0)
do {
    check(LocalASRModelSpec.catalog.count == 4, "Local ASR catalog ships 4 curated GGUF models")
    if let sv = LocalASRModelSpec.find("sensevoice-small-q8") {
        check(sv.downloadURL(useChinaMirror: true).absoluteString == "https://hf-mirror.com/handy-computer/SenseVoiceSmall-gguf/resolve/main/SenseVoiceSmall-Q8_0.gguf",
              "China mirror URL points to hf-mirror.com")
        check(sv.downloadURL(useChinaMirror: false).absoluteString == "https://huggingface.co/handy-computer/SenseVoiceSmall-gguf/resolve/main/SenseVoiceSmall-Q8_0.gguf",
              "Official URL points to huggingface.co")
    } else {
        check(false, "Expected default sensevoice-small-q8 model in catalog")
    }

    let wav = VibeASRCodec.encodeWav16kMono(samples: [0, 16384, -16384, 32767])
    check(wav.count == 44 + 8, "16kHz mono PCM WAV header is 44 bytes + 2B/sample")
    check(String(data: wav.subdata(in: 0..<4), encoding: .ascii) == "RIFF", "WAV starts with RIFF")
    check(String(data: wav.subdata(in: 8..<12), encoding: .ascii) == "WAVE", "WAV format tag is WAVE")

    let cleaned = VibeASRCodec.cleanTranscript("<|zh|><|NEUTRAL|><|Speech|><|woitn|>  请帮我运行单元测试。  ")
    check(cleaned == "请帮我运行单元测试。", "SenseVoice inline tags cleanly stripped")

    let okResp = Data(#"{"text":"<|zh|><|HAPPY|>编译通过了"}"#.utf8)
    if case let .success(txt) = VibeASRCodec.parseASRResponse(okResp) {
        check(txt == "编译通过了", "JSON ASR response parses and strips tags")
    } else {
        check(false, "Expected .success for valid ASR JSON")
    }

    let errResp = Data(#"{"error":{"message":"invalid api key"}}"#.utf8)
    if case let .failure(msg) = VibeASRCodec.parseASRResponse(errResp) {
        check(msg == "invalid api key", "JSON ASR error surfaces message cleanly")
    } else {
        check(false, "Expected .failure for error ASR JSON")
    }
}

print("==> Summary: \(suite.passed) passed, \(suite.failed) failed")
exit(suite.failed == 0 ? 0 : 1)
}

runAll()
