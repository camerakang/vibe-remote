import AppKit
import SwiftUI
import VibeRemoteCore

/// Lean AppKit delegate engineered for minimal idle RAM:
/// - Keeps only an NSStatusItem + event-driven services resident when settings are closed.
/// - Fully tears down the Settings NSWindow & SwiftUI hosting hierarchy on close (`settingsWindow = nil`).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let controller = CompanionController()
    private var statusItem: NSStatusItem?
    private var statusMenu: NSMenu?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        applyActivationPolicy(showDock: controller.settings.showDockIcon)

        controller.onMenuBarNeedsRefresh = { [weak self] in
            self?.refreshStatusItem()
        }
        controller.onDockVisibilityChanged = { [weak self] show in
            self?.applyActivationPolicy(showDock: show)
        }
        controller.onMenuBarVisibilityChanged = { [weak self] show in
            if show {
                self?.installStatusItem()
            } else {
                self?.removeStatusItem()
            }
        }

        controller.startServices()

        if controller.settings.showMenuBarItem {
            installStatusItem()
        }

        // Support headless `--background` launch for ultra-low-RAM startup or automated checks.
        if !CommandLine.arguments.contains("--background") {
            openSettingsWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { openSettingsWindow() }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        controller.stopServices()
    }

    // MARK: - Lazy Settings Window (Destroyed on Close to Reclaim SwiftUI/Metal RAM)

    @objc func openSettingsWindow() {
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = MainSettingsView(controller: controller)
        let hosting = NSHostingController(rootView: rootView)
        // Prevent NSHostingController from shrinking NSWindow down to minSize or fighting layout
        hosting.sizingOptions = []

        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let targetW = min(980, visible.width - 40)
        let targetH = min(756, visible.height - 40)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: targetW, height: targetH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: true
        )
        window.title = "Vibe Remote"
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.minSize = NSSize(width: min(860, visible.width - 40), height: min(640, visible.height - 40))
        window.contentViewController = hosting
        window.setContentSize(NSSize(width: targetW, height: targetH))
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow, closed === settingsWindow else { return }
        // Reclaim SwiftUI view graph and Metal/CALayer backing stores immediately!
        closed.contentViewController = nil
        settingsWindow = nil
        if !controller.settings.showDockIcon {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    // MARK: - NSStatusItem (Ultra-Light Menu Bar Capsule)

    private func installStatusItem() {
        guard statusItem == nil else {
            refreshStatusItem()
            return
        }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusMenu = menu
        statusItem = item
        refreshStatusItem()
    }

    private func removeStatusItem() {
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
            statusMenu = nil
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        populateStatusMenu(menu)
    }

    private func refreshStatusItem() {
        guard let item = statusItem else { return }
        if let button = item.button {
            let symbolName: String
            switch controller.settings.menuBarStyle {
            case .statusCapsule:
                symbolName = controller.voiceState.isActive ? "waveform.circle.fill" : "av.remote.fill"
            case .compactRemote:
                symbolName = "av.remote"
            case .waveform:
                symbolName = "waveform"
            }

            if let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Vibe Remote") {
                img.isTemplate = !controller.voiceState.isActive
                button.image = img
                button.imagePosition = controller.settings.menuBarStyle == .statusCapsule ? .imageLeading : .imageOnly
            }

            if controller.settings.menuBarStyle == .statusCapsule {
                button.title = " \(controller.menuBarSummaryText)"
                button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            } else {
                button.title = ""
            }
        }
    }

    private func populateStatusMenu(_ menu: NSMenu) {
        menu.removeAllItems()

        let simTag = controller.isSimulatedDevice ? "（模拟演示）" : ""
        let header = NSMenuItem(
            title: "Vibe Remote · \(controller.deviceStatus.connectionMode.displayName) · \(controller.deviceStatus.batteryPercent)%\(simTag)",
            action: nil,
            keyEquivalent: ""
        )
        header.isEnabled = false
        menu.addItem(header)

        let profLine = NSMenuItem(title: "当前 Profile：\(controller.activeProfileDescriptor.name)", action: nil, keyEquivalent: "")
        profLine.isEnabled = false
        menu.addItem(profLine)

        let voiceLine = NSMenuItem(title: "语音引擎：\(controller.voiceEngineSummaryText)", action: nil, keyEquivalent: "")
        voiceLine.isEnabled = false
        menu.addItem(voiceLine)
        menu.addItem(.separator())

        // Quick Voice Delivery Mode Submenu
        let voiceModeItem = NSMenuItem(title: "切换语音模式", action: nil, keyEquivalent: "")
        let voiceSub = NSMenu()
        for mode in VoiceDeliveryMode.allCases {
            let mi = NSMenuItem(title: mode.displayName, action: #selector(selectVoiceModeFromMenu(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = mode.rawValue
            mi.state = (mode == controller.settings.voiceDeliveryMode) ? .on : .off
            voiceSub.addItem(mi)
        }
        voiceModeItem.submenu = voiceSub
        menu.addItem(voiceModeItem)

        // Quick Profile Submenu
        let profileMenuItem = NSMenuItem(title: "切换应用 Profile", action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for prof in AppProfileDescriptor.builtIn {
            let mi = NSMenuItem(title: prof.name, action: #selector(selectProfileFromMenu(_:)), keyEquivalent: "")
            mi.target = self
            mi.representedObject = prof.id
            mi.state = (prof.id == controller.activeProfileID) ? .on : .off
            sub.addItem(mi)
        }
        profileMenuItem.submenu = sub
        menu.addItem(profileMenuItem)

        let mirrorItem = NSMenuItem(
            title: "左手镜像模式",
            action: #selector(toggleHandednessFromMenu),
            keyEquivalent: ""
        )
        mirrorItem.target = self
        mirrorItem.state = controller.settings.handedness == .leftMirrored ? .on : .off
        menu.addItem(mirrorItem)

        let meetingItem = NSMenuItem(
            title: "USB 会议常开麦模式",
            action: controller.canUseMeetingMic ? #selector(toggleMeetingMicFromMenu) : nil,
            keyEquivalent: ""
        )
        meetingItem.target = self
        meetingItem.state = controller.settings.feedback.meetingMicMode ? .on : .off
        menu.addItem(meetingItem)

        let hudItem = NSMenuItem(
            title: controller.isSimulatingVoiceHUD ? "停止语音 HUD 演示" : "预览毛玻璃语音 HUD",
            action: #selector(toggleHUDPreviewFromMenu),
            keyEquivalent: ""
        )
        hudItem.target = self
        menu.addItem(hudItem)

        if controller.clipboardEngine.canRestoreClipboard {
            let restoreItem = NSMenuItem(title: "恢复原剪贴板", action: #selector(restoreClipboardFromMenu), keyEquivalent: "")
            restoreItem.target = self
            menu.addItem(restoreItem)
        }

        menu.addItem(.separator())

        let openItem = NSMenuItem(title: "打开 Vibe Remote 设置…", action: #selector(openSettingsWindow), keyEquivalent: ",")
        openItem.target = self
        menu.addItem(openItem)

        let quitItem = NSMenuItem(title: "退出 Vibe Remote", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)
    }

    @objc private func selectVoiceModeFromMenu(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let mode = VoiceDeliveryMode(rawValue: raw) {
            controller.settings.voiceDeliveryMode = mode
            controller.saveSettings()
            controller.microToast.show(title: "语音模式", detail: mode.displayName, tint: .blue, enabled: controller.settings.showMicroToastHUD)
        }
    }

    @objc private func selectProfileFromMenu(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            controller.switchProfileManually(id)
        }
    }

    @objc private func toggleHandednessFromMenu() {
        let next: Handedness = controller.settings.handedness == .rightDefault ? .leftMirrored : .rightDefault
        controller.setHandedness(next)
    }

    @objc private func toggleMeetingMicFromMenu() {
        controller.setMeetingMic(!controller.settings.feedback.meetingMicMode)
    }

    @objc private func toggleHUDPreviewFromMenu() {
        controller.toggleSimulatedVoiceHUD()
    }

    @objc private func restoreClipboardFromMenu() {
        controller.clipboardEngine.restoreOriginalClipboardNow()
        refreshStatusItem()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    private func applyActivationPolicy(showDock: Bool) {
        NSApp.setActivationPolicy(showDock ? .regular : .accessory)
    }
}
