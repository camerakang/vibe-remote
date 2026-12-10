import SwiftUI
import VibeRemoteCore

struct MainSettingsView: View {
    @Bindable var controller: CompanionController

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            ScrollView(.vertical) {
                activePage
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .sheet(isPresented: $controller.showOnboardingSheet) {
            OnboardingWizardView(controller: controller, initialStep: controller.onboardingStartStep)
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            Spacer().frame(height: 28) // macOS traffic lights clearance

            VStack(spacing: 6) {
                BrandGlyphView(size: 40)
                Text("Vibe Remote")
                    .font(.system(size: 12.5, weight: .bold))
                    .lineLimit(1)
            }
            .padding(.bottom, 12)

            Divider().padding(.horizontal, 10)

            ScrollView(.vertical, showsIndicators: false) {
                VStack(spacing: 2) {
                    ForEach(Array(SettingsTab.sidebarGroups.enumerated()), id: \.offset) { idx, group in
                        if idx > 0 {
                            Divider()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                        }
                        ForEach(group) { tab in
                            sidebarButton(tab)
                        }
                    }
                }
                .padding(.top, 8)
                .padding(.horizontal, 8)
            }

            Spacer(minLength: 8)

            // Subtle connection indicator footer
            HStack(spacing: 5) {
                Circle()
                    .fill(controller.isHardwareConnected ? Color.green : (controller.isSimulatedDevice ? Color.accentColor : Color.orange))
                    .frame(width: 6, height: 6)
                Text(controller.isSimulatedDevice ? "模拟联调" : controller.deviceStatus.connectionMode.rawValue)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 10)
        }
        .frame(width: 96)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    private func sidebarButton(_ tab: SettingsTab) -> some View {
        let isSelected = (controller.selectedTab == .prompts ? .mapping : controller.selectedTab) == tab
        return Button {
            controller.selectedTab = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: tab.systemImage)
                    .font(.system(size: 17, weight: .medium))
                Text(tab.title)
                    .font(.system(size: 10.5, weight: isSelected ? .semibold : .medium))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.14) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var activePage: some View {
        switch controller.selectedTab {
        case .general:
            GeneralView(controller: controller)
        case .permissions:
            PermissionsAudioView(controller: controller)
        case .device:
            DeviceSettingsView(controller: controller)
        case .voice:
            VoiceToolsView(controller: controller)
        case .mapping:
            ButtonMappingView(controller: controller)
        case .prompts:
            PromptMacrosView(controller: controller)
        case .apps:
            AppIntegrationView(controller: controller)
        case .about:
            AboutFirmwareView(controller: controller)
        }
    }
}
