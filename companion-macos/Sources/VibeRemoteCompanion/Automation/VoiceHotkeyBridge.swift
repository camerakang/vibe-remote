import ApplicationServices
import CoreGraphics
import Foundation
import VibeRemoteCore

/// Safe CGEvent voice shortcut injector supporting Hold, Tap-Toggle,
/// and standalone modifier hotkeys (Fn / Right Option via `.flagsChanged`).
enum VoiceHotkeyBridge {
    @discardableResult
    static func triggerVoiceStart(hotkey: VoiceHotkey, tapToToggle: Bool) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        if tapToToggle {
            tapHotkey(hotkey)
        } else {
            postHotkey(hotkey, keyDown: true)
        }
        return true
    }

    static func triggerVoiceStop(hotkey: VoiceHotkey, tapToToggle: Bool) {
        guard AXIsProcessTrusted() else { return }
        if tapToToggle {
            tapHotkey(hotkey)
        } else {
            postHotkey(hotkey, keyDown: false)
        }
    }

    static func tapHotkey(_ hotkey: VoiceHotkey) {
        guard AXIsProcessTrusted() else { return }
        postHotkey(hotkey, keyDown: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) {
            postHotkey(hotkey, keyDown: false)
        }
    }

    private static func postHotkey(_ hotkey: VoiceHotkey, keyDown: Bool) {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(hotkey.keyCode), keyDown: keyDown) else {
            return
        }

        var activeFlags: CGEventFlags = []
        if hotkey.useControl { activeFlags.insert(.maskControl) }
        if hotkey.useShift { activeFlags.insert(.maskShift) }
        if hotkey.useOption { activeFlags.insert(.maskAlternate) }
        if hotkey.useCommand { activeFlags.insert(.maskCommand) }
        if hotkey.useFnOnly { activeFlags.insert(.maskSecondaryFn) }

        if hotkey.isModifierOnly {
            // Standalone modifier keys (Fn, Right Option, etc.) must emit flagsChanged
            // with the modifier bit set on press and cleared on release.
            event.type = .flagsChanged
            event.flags = keyDown ? activeFlags : []
        } else {
            event.flags = activeFlags
        }
        event.post(tap: .cghidEventTap)
    }
}
