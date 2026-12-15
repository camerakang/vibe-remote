import AppKit
import Observation
import SwiftUI
import VibeRemoteCore

@Observable
@MainActor
final class VoiceCapsuleModel {
    var voiceState: VoiceState = .idle
    var isTranscribing: Bool = false
    var transcribingLabel: String = "正在本地极速转写…"
    var bands11: [CGFloat] = Array(repeating: 0.25, count: 11)
    var profileName: String = "T3 Code"
    var modeName: String = "2.4G"
    var engineBadge: String = "Metal"
    var elapsedSeconds: Int = 0
}

private struct FloatingVoiceCapsuleView: View {
    let model: VoiceCapsuleModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isHandsFree: Bool { model.voiceState == .handsFreeLock }
    private var accentColor: Color {
        if model.isTranscribing { return Color(red: 0.22, green: 0.74, blue: 0.97) }
        return isHandsFree ? Color.orange : Color(red: 0.19, green: 0.82, blue: 0.35)
    }

    private var statusText: String {
        switch model.voiceState {
        case .preWarm: return "预热拾音"
        case .handsFreeLock: return "免提锁定 · 再按结束"
        case .tailHold: return "尾音收束中"
        default: return "正在聆听"
        }
    }

    private var formattedElapsed: String {
        let mins = model.elapsedSeconds / 60
        let secs = model.elapsedSeconds % 60
        return String(format: "%d:%02d", mins, secs)
    }

    var body: some View {
        Group {
            if model.isTranscribing {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                        .tint(accentColor)

                    Text(model.transcribingLabel)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(model.engineBadge)
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(accentColor.opacity(0.16), in: Capsule())
                }
            } else {
                HStack(spacing: 10) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(accentColor)
                            .frame(width: 8, height: 8)
                            .shadow(color: accentColor.opacity(0.75), radius: 5)

                        Image(systemName: isHandsFree ? "lock.fill" : "mic.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(accentColor)

                        Text(statusText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    HStack(spacing: 2.5) {
                        ForEach(0..<11, id: \.self) { idx in
                            let level = idx < model.bands11.count ? model.bands11[idx] : 0.2
                            let h = reduceMotion ? 10.0 : max(4.0, min(19.0, level * 19.0))
                            Capsule()
                                .fill(accentColor)
                                .frame(width: 2.5, height: h)
                                .animation(reduceMotion ? nil : .easeOut(duration: 0.06), value: level)
                        }
                    }
                    .frame(height: 19)

                    HStack(spacing: 5) {
                        Text(formattedElapsed)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)

                        Text(model.engineBadge)
                            .font(.system(size: 10, weight: .semibold, design: .monospaced))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.primary.opacity(0.09), in: Capsule())

                        Text(model.profileName)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(accentColor.opacity(0.36), lineWidth: 1.1))
        .shadow(color: Color.black.opacity(0.24), radius: 14, y: 6)
        .padding(16)
    }
}

/// Non-activating frosted-glass Voice Capsule HUD.
/// Lazily created ONLY while recording or transcribing and fully deallocated on hide (0 KB idle GPU/RAM footprint).
/// Uses a monotonic `generation` token to prevent fade-out completion races during rapid PTT presses.
@MainActor
final class FloatingVoiceCapsuleController {
    private let model = VoiceCapsuleModel()
    private var panel: NSPanel?
    private var hideWorkItem: DispatchWorkItem?
    private var elapsedTimer: Timer?
    private var recordingStart: Date?
    private var generation: UInt64 = 0

    func update(
        telemetry: VoiceTelemetryPayload,
        profileName: String,
        modeName: String,
        engineBadge: String = "Metal",
        enabled: Bool
    ) {
        guard enabled else {
            dismissImmediately()
            return
        }

        if telemetry.voiceState.isActive {
            generation &+= 1
            hideWorkItem?.cancel()
            hideWorkItem = nil
            if !model.voiceState.isActive || model.isTranscribing {
                startElapsedTimer()
            }
            model.isTranscribing = false
            model.voiceState = telemetry.voiceState
            model.bands11 = telemetry.bands11.map { CGFloat($0) / 255.0 }
            model.profileName = profileName
            model.modeName = modeName
            model.engineBadge = engineBadge
            showPanelIfNeeded()
        } else if !model.isTranscribing {
            stopElapsedTimer()
            scheduleDismiss()
        }
    }

    func updateLiveBands(_ bands11: [UInt8]) {
        guard panel != nil, !model.isTranscribing else { return }
        model.bands11 = bands11.map { CGFloat($0) / 255.0 }
    }

    func showTranscribing(label: String, engineBadge: String, enabled: Bool) {
        guard enabled else {
            dismissImmediately()
            return
        }
        generation &+= 1
        hideWorkItem?.cancel()
        hideWorkItem = nil
        stopElapsedTimer()
        model.voiceState = .idle
        model.isTranscribing = true
        model.transcribingLabel = label
        model.engineBadge = engineBadge
        showPanelIfNeeded()
    }

    func finishTranscribing() {
        model.isTranscribing = false
        stopElapsedTimer()
        scheduleDismiss()
    }

    func dismissImmediately() {
        generation &+= 1
        hideWorkItem?.cancel()
        hideWorkItem = nil
        stopElapsedTimer()
        model.isTranscribing = false
        model.voiceState = .idle
        panel?.orderOut(nil)
        panel = nil
    }

    private func startElapsedTimer() {
        recordingStart = Date()
        model.elapsedSeconds = 0
        elapsedTimer?.invalidate()
        elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let start = self.recordingStart else { return }
                self.model.elapsedSeconds = max(0, Int(Date().timeIntervalSince(start)))
            }
        }
    }

    private func stopElapsedTimer() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        recordingStart = nil
    }

    private func showPanelIfNeeded() {
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 460, height: 68),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: true
            )
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.level = .floating
            p.hidesOnDeactivate = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

            let hosting = NSHostingView(rootView: FloatingVoiceCapsuleView(model: model))
            hosting.frame = p.contentView?.bounds ?? .zero
            hosting.autoresizingMask = [.width, .height]
            p.contentView = hosting
            panel = p
        }

        guard let panel else { return }
        positionBottomCenter(panel)
        if !panel.isVisible {
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.16
                panel.animator().alphaValue = 1
            }
        } else if panel.alphaValue < 1 {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.10
                panel.animator().alphaValue = 1
            }
        }
    }

    private func scheduleDismiss() {
        guard panel != nil else { return }
        hideWorkItem?.cancel()
        let expectedGen = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == expectedGen, let current = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.15
                current.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor [weak self] in
                    guard let self, self.generation == expectedGen else { return }
                    self.panel?.orderOut(nil)
                    self.panel = nil
                }
            })
        }
        hideWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: item)
    }

    private func positionBottomCenter(_ panel: NSPanel) {
        let mouseLoc = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouseLoc) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let size = panel.contentView?.fittingSize ?? NSSize(width: 440, height: 68)
        let w = min(max(size.width, 280), 540)
        let h = max(size.height, 64)
        let x = visible.midX - w / 2
        let y = visible.minY + 26
        panel.setFrame(NSRect(x: x, y: y, width: w, height: h), display: false)
    }
}

/// Top-right non-activating micro toast for Fn Layer 1 / Profile Switch / Hold Lock / ASR Status.
/// Lazily created and completely released after 1.6s auto-fade, with generation guard against overlap races.
@MainActor
final class MicroToastController {
    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var generation: UInt64 = 0

    func dismissImmediately() {
        generation &+= 1
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        panel?.orderOut(nil)
        panel = nil
    }

    func show(title: String, detail: String, tint: Color = .accentColor, enabled: Bool) {
        guard enabled else { return }
        generation &+= 1
        let expectedGen = generation
        dismissWorkItem?.cancel()

        let content = HStack(spacing: 7) {
            Circle().fill(tint).frame(width: 7, height: 7)
            Text(title).font(.system(size: 11.5, weight: .semibold))
            if !detail.isEmpty {
                Text(detail)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: Color.black.opacity(0.18), radius: 10, y: 4)
        .padding(10)

        let hosting = NSHostingView(rootView: content)
        let fit = hosting.fittingSize

        let p = panel ?? NSPanel(
            contentRect: NSRect(origin: .zero, size: fit),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        p.level = .floating
        p.hidesOnDeactivate = false
        p.ignoresMouseEvents = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = hosting
        panel = p

        if let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame {
            p.setFrame(NSRect(x: visible.maxX - fit.width - 14, y: visible.maxY - fit.height - 14, width: fit.width, height: fit.height), display: false)
        }
        p.alphaValue = 1
        p.orderFrontRegardless()

        let item = DispatchWorkItem { [weak self] in
            guard let self, self.generation == expectedGen, let current = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.18
                current.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor [weak self] in
                    guard let self, self.generation == expectedGen else { return }
                    self.panel?.orderOut(nil)
                    self.panel = nil
                }
            })
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: item)
    }
}
