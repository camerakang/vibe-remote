import AppKit
import Darwin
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
        } else {
            reclaimIdleHeapPages()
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
        controller.ensureUIEditingStoresLoaded()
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
        // Reclaim SwiftUI view graph, UI-only stores, and libmalloc dirty pages immediately!
        closed.contentViewController = nil
        settingsWindow = nil
        controller.releaseIdleUIState()
        if !controller.settings.showDockIcon {
            NSApp.setActivationPolicy(.accessory)
        }
        reclaimIdleHeapPages()
    }

    private func reclaimIdleHeapPages() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            autoreleasepool {
                _ = malloc_zone_pressure_relief(nil, 0)
            }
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

    private var cachedRemoteIcon: NSImage?
    private var cachedWaveformIcon: NSImage?

    private func menuBarRemoteImage() -> NSImage {
        if let cachedRemoteIcon { return cachedRemoteIcon }
        let img = NSImage(size: NSSize(width: 11, height: 16), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            // Minimalist Vibe Remote silhouette (zero SF Symbol CoreUI catalog load)
            let body = NSBezierPath(roundedRect: NSRect(x: 1.5, y: 1.2, width: 8.0, height: 13.6), xRadius: 2.6, yRadius: 2.6)
            body.lineWidth = 1.25
            body.stroke()
            // 7-in-1 dial ring
            let dial = NSBezierPath(ovalIn: NSRect(x: 3.6, y: 9.0, width: 3.8, height: 3.8))
            dial.lineWidth = 1.15
            dial.stroke()
            // 44-flute scroll wheel pill
            NSBezierPath(roundedRect: NSRect(x: 4.8, y: 5.0, width: 1.4, height: 2.8), xRadius: 0.7, yRadius: 0.7).fill()
            // Bottom twin key dots
            NSBezierPath(ovalIn: NSRect(x: 3.4, y: 2.7, width: 1.3, height: 1.3)).fill()
            NSBezierPath(ovalIn: NSRect(x: 6.3, y: 2.7, width: 1.3, height: 1.3)).fill()
            return true
        }
        img.isTemplate = true
        cachedRemoteIcon = img
        return img
    }

    private func menuBarWaveformImage(active: Bool) -> NSImage {
        if !active, let cachedWaveformIcon { return cachedWaveformIcon }
        let color: NSColor = active ? NSColor(calibratedRed: 0.19, green: 0.82, blue: 0.35, alpha: 1) : .black
        let img = NSImage(size: NSSize(width: 14, height: 14), flipped: false) { _ in
            color.setFill()
            let bars: [(CGFloat, CGFloat)] = [(1.5, 4), (4.5, 8.5), (7.5, 11), (10.5, 6)]
            for (x, h) in bars {
                let y = (14 - h) / 2
                NSBezierPath(roundedRect: NSRect(x: x, y: y, width: 1.6, height: h), xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        img.isTemplate = !active
        if !active { cachedWaveformIcon = img }
        return img
    }

    private func refreshStatusItem() {
        guard let item = statusItem else { return }
        if let button = item.button {
            let active = controller.voiceState.isActive
            switch controller.settings.menuBarStyle {
            case .statusCapsule:
                button.image = active ? menuBarWaveformImage(active: true) : menuBarRemoteImage()
                button.imagePosition = .imageLeading
                button.title = " \(controller.menuBarSummaryText)"
                button.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .medium)
            case .compactRemote:
                button.image = menuBarRemoteImage()
                button.imagePosition = .imageOnly
                button.title = ""
            case .waveform:
                button.image = menuBarWaveformImage(active: active)
                button.imagePosition = .imageOnly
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
        menu.addItem(.separator())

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
            title: "会议常开麦模式",
            action: #selector(toggleMeetingMicFromMenu),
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
        controller.settings.feedback.meetingMicMode.toggle()
        controller.syncFeedbackToDevice()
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
