import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

struct SystemPermissionSnapshot: Equatable {
    var accessibilityGranted: Bool
    var inputMonitoringGranted: Bool

    var coreReady: Bool { accessibilityGranted && inputMonitoringGranted }
}

enum PermissionService {
    static func currentSnapshot() -> SystemPermissionSnapshot {
        SystemPermissionSnapshot(
            accessibilityGranted: AXIsProcessTrusted(),
            inputMonitoringGranted: CGPreflightListenEventAccess()
        )
    }

    static func promptAccessibility() {
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        openPrivacyPane("Privacy_Accessibility")
    }

    static func promptInputMonitoring() {
        _ = CGRequestListenEventAccess()
        openPrivacyPane("Privacy_ListenEvent")
    }

    static func openBluetoothSettings() {
        openPrivacyPane("Privacy_Bluetooth")
    }

    static func openMicrophoneSettings() {
        openPrivacyPane("Privacy_Microphone")
    }

    private static func openPrivacyPane(_ anchor: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(anchor)") {
            NSWorkspace.shared.open(url)
        }
    }
}
