import SwiftUI
import VibeRemoteCore

// MARK: - Shared Native macOS Design Primitives (DESIGN.md)

struct SettingsPageHeader: View {
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil

    init(title: String, subtitle: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = nil
    }

    init<V: View>(title: String, subtitle: String? = nil, @ViewBuilder trailing: () -> V) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = AnyView(trailing())
    }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 18, weight: .bold))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.bottom, 10)
        .overlay(alignment: .bottom) {
            Divider()
        }
    }
}

struct GroupedCard<Content: View>: View {
    var padding: CGFloat = 12
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

struct StatusBadge: View {
    let text: String
    var tint: Color = .green

    var body: some View {
        Text(text)
            .font(.system(size: 10.5, weight: .semibold))
            .monospacedDigit()
            .foregroundStyle(tint)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

struct BrandGlyphView: View {
    var size: CGFloat = 38

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.19), Color(white: 0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
                )

            // Crisp miniature Vibe Remote silhouette
            VStack(spacing: size * 0.06) {
                Circle()
                    .fill(Color(red: 0.19, green: 0.82, blue: 0.35))
                    .frame(width: size * 0.10, height: size * 0.10)
                Circle()
                    .strokeBorder(Color.white.opacity(0.88), lineWidth: max(1.2, size * 0.045))
                    .frame(width: size * 0.28, height: size * 0.28)
                Capsule()
                    .fill(Color(red: 0.19, green: 0.82, blue: 0.35))
                    .frame(width: size * 0.09, height: size * 0.18)
            }
            .padding(.vertical, size * 0.10)
            .padding(.horizontal, size * 0.14)
            .overlay(
                RoundedRectangle(cornerRadius: size * 0.14, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.82), lineWidth: max(1.2, size * 0.042))
            )
        }
        .frame(width: size, height: size)
        .shadow(color: Color.black.opacity(0.16), radius: 4, y: 2)
    }
}

// MARK: - CAD v6.5 Exact Vector Silhouette of Vibe Remote

/// Single unified anchor container so both hardware targets and side-card anchors
/// propagate cleanly to one `.overlayPreferenceValue` on the mapping canvas HStack.
struct MappingAnchors {
    var hardware: [VibeControlID: Anchor<CGPoint>] = [:]
    var cards: [VibeControlID: Anchor<CGPoint>] = [:]
}

struct MappingAnchorKey: PreferenceKey {
    static let defaultValue = MappingAnchors()
    static func reduce(value: inout MappingAnchors, nextValue: () -> MappingAnchors) {
        let next = nextValue()
        value.hardware.merge(next.hardware, uniquingKeysWith: { _, new in new })
        value.cards.merge(next.cards, uniquingKeysWith: { _, new in new })
    }
}

/// Pure SwiftUI vector render of Vibe Remote (CAD v6.5 proportions 41.7 x 127.4 mm).
/// Zero PNG bytes, scales cleanly to any Retina DPI.
struct VibeRemoteHardwareView: View {
    var width: CGFloat = 116
    var handedness: Handedness = .rightDefault
    var connectionMode: ConnectionMode = .wireless24G
    var selectedControl: VibeControlID? = nil
    var livePressedControl: VibeControlID? = nil
    var voiceActive: Bool = false
    var voiceState: VoiceState = .idle
    var publishAnchors: Bool = false
    var onSelectControl: ((VibeControlID) -> Void)? = nil

    private var height: CGFloat { width * 3.05 }

    private func glyph(for physical: VibeControlID) -> String {
        let logical = ButtonMappingStore.logicalControl(for: physical, handedness: handedness)
        return logical.keycapGlyph ?? ""
    }

    private func highlightStroke(for id: VibeControlID) -> Color {
        if livePressedControl == id { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        if selectedControl == id { return Color.accentColor }
        return Color(white: 0.24)
    }

    private func highlightWidth(for id: VibeControlID) -> CGFloat {
        (selectedControl == id || livePressedControl == id) ? 2.0 : 0.9
    }

    private var opalLEDColor: Color {
        if voiceState == .handsFreeLock {
            return Color.orange
        }
        if voiceActive || voiceState.isActive {
            return Color(red: 0.19, green: 0.82, blue: 0.35)
        }
        return connectionMode == .disconnected
            ? Color(white: 0.55).opacity(0.4)
            : Color(red: 0.20, green: 0.78, blue: 0.36).opacity(0.85)
    }

    private var modeSliderColor: Color {
        switch connectionMode {
        case .wireless24G: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .wiredUSBC: return Color.accentColor
        case .bluetoothLE: return Color.orange
        case .disconnected: return Color(white: 0.45)
        }
    }

    private var modeSliderOffsetY: CGFloat {
        switch connectionMode {
        case .wireless24G: return -3.0
        case .wiredUSBC: return 0.0
        case .bluetoothLE: return 3.0
        case .disconnected: return 3.5
        }
    }

    var body: some View {
        let shellW = width * 0.84
        let shellH = height * 0.96
        let sideKeyW = width * 0.062
        let sideKeyH = shellH * 0.132

        ZStack {
            // Left 16.5mm Silver Side Key (BTN_SIDE_L) — aligned with CAD v6.5 upper-mid chassis
            RoundedRectangle(cornerRadius: sideKeyW / 2)
                .fill(LinearGradient(colors: [Color(white: 0.72), Color(white: 0.86), Color(white: 0.72)], startPoint: .leading, endPoint: .trailing))
                .overlay(RoundedRectangle(cornerRadius: sideKeyW / 2).strokeBorder(highlightStroke(for: .sideLeft), lineWidth: highlightWidth(for: .sideLeft)))
                .frame(width: sideKeyW, height: sideKeyH)
                .anchorPreference(key: MappingAnchorKey.self, value: .leading) { anchor in
                    publishAnchors ? MappingAnchors(hardware: [.sideLeft: anchor]) : MappingAnchors()
                }
                .offset(x: -(shellW / 2 + sideKeyW * 0.36), y: -shellH * 0.145)
                .onTapGesture { onSelectControl?(.sideLeft) }

            // Right Mute-Style 3-Position Mode Slider (SW_MODE) — aligned beside top of 7-in-1 dial
            RoundedRectangle(cornerRadius: 2.2)
                .fill(Color(white: 0.16))
                .overlay(
                    Capsule()
                        .fill(modeSliderColor)
                        .frame(width: 1.8, height: 5)
                        .offset(y: modeSliderOffsetY)
                )
                .frame(width: sideKeyW * 0.9, height: shellH * 0.058)
                .offset(x: shellW / 2 + sideKeyW * 0.32, y: -shellH * 0.295)

            // Right 16.5mm Silver Side Key (BTN_SIDE_R) — aligned cleanly above K2 for zero crossing
            RoundedRectangle(cornerRadius: sideKeyW / 2)
                .fill(LinearGradient(colors: [Color(white: 0.72), Color(white: 0.86), Color(white: 0.72)], startPoint: .leading, endPoint: .trailing))
                .overlay(RoundedRectangle(cornerRadius: sideKeyW / 2).strokeBorder(highlightStroke(for: .sideRight), lineWidth: highlightWidth(for: .sideRight)))
                .frame(width: sideKeyW, height: sideKeyH)
                .anchorPreference(key: MappingAnchorKey.self, value: .trailing) { anchor in
                    publishAnchors ? MappingAnchors(hardware: [.sideRight: anchor]) : MappingAnchors()
                }
                .offset(x: shellW / 2 + sideKeyW * 0.36, y: -shellH * 0.145)
                .onTapGesture { onSelectControl?(.sideRight) }

            // Anodized Silver Aluminum Unibody Shell
            RoundedRectangle(cornerRadius: shellW * 0.23, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.94, green: 0.95, blue: 0.96), Color(red: 0.84, green: 0.86, blue: 0.89), Color(red: 0.77, green: 0.79, blue: 0.83)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: shellW * 0.23, style: .continuous)
                        .strokeBorder(Color(white: 0.63), lineWidth: 1.2)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: shellW * 0.21, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.65), lineWidth: 1)
                        .padding(2)
                )
                .frame(width: shellW, height: shellH)
                .shadow(color: Color.black.opacity(0.18), radius: 10, y: 5)

            // Front Face Controls (● / ╻ / ●)
            VStack(spacing: 0) {
                // Top Mic Hole + Flush Opal LED Light Pipe
                VStack(spacing: shellH * 0.015) {
                    Circle()
                        .fill(Color(white: 0.14))
                        .frame(width: shellW * 0.048, height: shellW * 0.048)
                    Circle()
                        .fill(opalLEDColor)
                        .frame(width: shellW * 0.062, height: shellW * 0.062)
                        .shadow(color: opalLEDColor.opacity(voiceActive || voiceState.isActive ? 0.9 : 0.35), radius: voiceActive || voiceState.isActive ? 6 : 2)
                }
                .padding(.top, shellH * 0.045)

                Spacer().frame(height: shellH * 0.025)

                // Apple TV Style 7-in-1 Layered Dial
                let dialD = shellW * 0.68
                let navDotColor: Color = livePressedControl == .nav
                    ? Color(red: 0.19, green: 0.82, blue: 0.35)
                    : (selectedControl == .nav ? Color.accentColor : Color(white: 0.58))
                ZStack {
                    // Outer Rotary Dial
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [Color(white: 0.19), Color(white: 0.10)],
                                center: .topLeading,
                                startRadius: 2,
                                endRadius: dialD * 0.6
                            )
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.9), lineWidth: 1.6))
                        .overlay(Circle().strokeBorder(highlightStroke(for: .dial), lineWidth: selectedControl == .dial || livePressedControl == .dial ? 2.2 : 0))
                        .frame(width: dialD, height: dialD)
                        .onTapGesture { onSelectControl?(.dial) }

                    // Exact upper-left rim anchor for DIAL Bezier leader
                    Color.clear
                        .frame(width: 2, height: 2)
                        .anchorPreference(key: MappingAnchorKey.self, value: .center) { anchor in
                            publishAnchors ? MappingAnchors(hardware: [.dial: anchor]) : MappingAnchors()
                        }
                        .offset(x: -dialD * 0.28, y: -dialD * 0.36)

                    // 4-Way Nav Dots (all 4 highlight together when selected or pressed)
                    Group {
                        Circle().fill(navDotColor).frame(width: 2.8, height: 2.8).offset(y: -dialD * 0.36)
                        Circle().fill(navDotColor).frame(width: 2.8, height: 2.8).offset(y: dialD * 0.36)
                        Circle()
                            .fill(navDotColor)
                            .frame(width: 3.0, height: 3.0)
                            .anchorPreference(key: MappingAnchorKey.self, value: .center) { anchor in
                                publishAnchors ? MappingAnchors(hardware: [.nav: anchor]) : MappingAnchors()
                            }
                            .offset(x: -dialD * 0.36)
                        Circle().fill(navDotColor).frame(width: 2.8, height: 2.8).offset(x: dialD * 0.36)
                    }
                    .onTapGesture { onSelectControl?(.nav) }

                    // Depressed Center OK Button
                    Circle()
                        .fill(Color(white: 0.095))
                        .overlay(Circle().strokeBorder(highlightStroke(for: .ok), lineWidth: highlightWidth(for: .ok)))
                        .frame(width: dialD * 0.43, height: dialD * 0.43)
                        .anchorPreference(key: MappingAnchorKey.self, value: .center) { anchor in
                            publishAnchors ? MappingAnchors(hardware: [.ok: anchor]) : MappingAnchors()
                        }
                        .onTapGesture { onSelectControl?(.ok) }
                }

                Spacer().frame(height: shellH * 0.032)

                // Middle-Upper Row: K1 · 44-Flute Crown Scroll Wheel · K2
                let roundD = shellW * 0.255
                HStack(spacing: shellW * 0.07) {
                    roundCap(id: .k1, diameter: roundD, isLeftEdge: true)

                    // 44-Flute Centered Scroll Wheel
                    ZStack {
                        Capsule()
                            .fill(Color(white: 0.09))
                            .overlay(Capsule().strokeBorder(highlightStroke(for: .wheel), lineWidth: highlightWidth(for: .wheel)))
                        VStack(spacing: 3.2) {
                            ForEach(0..<7, id: \.self) { _ in
                                Rectangle()
                                    .fill(Color(white: 0.33))
                                    .frame(width: shellW * 0.09, height: 0.8)
                            }
                        }
                    }
                    .frame(width: shellW * 0.145, height: shellH * 0.138)
                    .anchorPreference(key: MappingAnchorKey.self, value: .bottom) { anchor in
                        publishAnchors ? MappingAnchors(hardware: [.wheel: anchor]) : MappingAnchors()
                    }
                    .onTapGesture { onSelectControl?(.wheel) }

                    roundCap(id: .k2, diameter: roundD, isLeftEdge: false)
                }

                Spacer().frame(height: shellH * 0.025)

                // Middle-Lower Row: Dual Pill Rockers (K3/K5 with left homing pip · K4/K6)
                let pillW = shellW * 0.255
                let pillH = shellH * 0.238
                HStack(spacing: shellW * 0.30) {
                    pillRocker(topID: .k3, bottomID: .k5, width: pillW, height: pillH, hasHomingPip: true, isLeftEdge: true)
                    pillRocker(topID: .k4, bottomID: .k6, width: pillW, height: pillH, hasHomingPip: false, isLeftEdge: false)
                }

                Spacer().frame(height: shellH * 0.032)

                // Bottom Row: K7 / K8
                HStack(spacing: shellW * 0.30) {
                    roundCap(id: .k7, diameter: roundD, isLeftEdge: true)
                    roundCap(id: .k8, diameter: roundD, isLeftEdge: false)
                }

                Spacer(minLength: 4)

                Text("VIBE REMOTE")
                    .font(.system(size: max(6.5, shellW * 0.072), weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(Color(white: 0.44))
                    .padding(.bottom, shellH * 0.032)
            }
            .frame(width: shellW, height: shellH)
        }
        .frame(width: width, height: height)
    }

    private func roundCap(id: VibeControlID, diameter: CGFloat, isLeftEdge: Bool) -> some View {
        Circle()
            .fill(Color(white: 0.13))
            .overlay(Circle().strokeBorder(highlightStroke(for: id), lineWidth: highlightWidth(for: id)))
            .overlay(
                Text(glyph(for: id))
                    .font(.system(size: diameter * 0.36, weight: .semibold))
                    .foregroundStyle(Color(white: 0.68))
            )
            .frame(width: diameter, height: diameter)
            .anchorPreference(key: MappingAnchorKey.self, value: isLeftEdge ? .leading : .trailing) { anchor in
                publishAnchors ? MappingAnchors(hardware: [id: anchor]) : MappingAnchors()
            }
            .onTapGesture { onSelectControl?(id) }
    }

    private func pillRocker(topID: VibeControlID, bottomID: VibeControlID, width: CGFloat, height: CGFloat, hasHomingPip: Bool, isLeftEdge: Bool) -> some View {
        let isLive = (livePressedControl == topID || livePressedControl == bottomID)
        let isSel = (selectedControl == topID || selectedControl == bottomID)
        let strokeColor: Color = isLive
            ? Color(red: 0.19, green: 0.82, blue: 0.35)
            : (isSel ? Color.accentColor : Color(white: 0.24))
        let strokeWidth: CGFloat = (isLive || isSel) ? 2.0 : 0.9

        return ZStack {
            Capsule()
                .fill(Color(white: 0.13))
                .overlay(
                    Capsule().strokeBorder(strokeColor, lineWidth: strokeWidth)
                )

            VStack(spacing: 0) {
                Color.clear
                    .overlay(
                        Text(glyph(for: topID))
                            .font(.system(size: width * 0.38, weight: .semibold))
                            .foregroundStyle(Color(white: 0.68))
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .anchorPreference(key: MappingAnchorKey.self, value: isLeftEdge ? .leading : .trailing) { anchor in
                        publishAnchors ? MappingAnchors(hardware: [topID: anchor]) : MappingAnchors()
                    }
                    .onTapGesture { onSelectControl?(topID) }

                if hasHomingPip {
                    Circle()
                        .fill(Color(white: 0.68))
                        .frame(width: 3.4, height: 3.4)
                }

                Color.clear
                    .overlay(
                        Text(glyph(for: bottomID))
                            .font(.system(size: width * 0.38, weight: .semibold))
                            .foregroundStyle(Color(white: 0.68))
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .anchorPreference(key: MappingAnchorKey.self, value: isLeftEdge ? .leading : .trailing) { anchor in
                        publishAnchors ? MappingAnchors(hardware: [bottomID: anchor]) : MappingAnchors()
                    }
                    .onTapGesture { onSelectControl?(bottomID) }
            }
        }
        .frame(width: width, height: height)
    }
}
