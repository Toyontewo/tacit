import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable, Hashable {
    case calls, callTypes, knowledge, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .calls: "Calls"
        case .callTypes: "Call Types"
        case .knowledge: "Knowledge"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .calls: "phone.bubble"
        case .callTypes: "list.bullet.rectangle"
        case .knowledge: "books.vertical"
        case .settings: "gearshape"
        }
    }

    var shortcut: KeyEquivalent {
        switch self {
        case .calls: "1"
        case .callTypes: "2"
        case .knowledge: "3"
        case .settings: "4"
        }
    }
}

struct MainWindowView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    var body: some View {
        if hasCompletedOnboarding {
            HStack(spacing: 0) {
                StudioSidebar()
                detail(for: model.sidebar)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .tacitGround()
            }
            .ignoresSafeArea(.container, edges: .top)
            .frame(minWidth: 900, minHeight: 600)
            .tint(Tacit.blueFill)
        } else {
            OnboardingView { hasCompletedOnboarding = true }
                .frame(minWidth: 680, minHeight: 600)
                .tint(Tacit.blueFill)
        }
    }

    @ViewBuilder
    private func detail(for item: SidebarItem) -> some View {
        switch item {
        case .calls:
            CallsView()
        case .callTypes:
            CallTypesView()
        case .knowledge:
            KnowledgeView()
        case .settings:
            SettingsView(embedded: true)
        }
    }
}

/// The dark spine of the main window: brand, sections, live state, New Call.
private struct StudioSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 24, height: 24)
                Text("Tacit")
                    .font(.system(size: 17, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tacit.onStudio)
            }
            .padding(.horizontal, 14)
            .padding(.top, 46)  // clears the traffic lights
            .padding(.bottom, 18)

            VStack(spacing: 2) {
                ForEach(SidebarItem.allCases) { item in
                    SidebarRow(item: item, count: count(for: item), isSelected: model.sidebar == item) {
                        model.sidebar = item
                    }
                }
            }
            .padding(.horizontal, 8)

            Spacer(minLength: 16)

            if model.call.isActive {
                LiveCallRow(call: model.call) { openWindow(id: WindowID.transcript) }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 10)
            }

            Button {
                openWindow(id: WindowID.precall)
            } label: {
                Label("New Call", systemImage: "plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.tacitPrimary)
            .keyboardShortcut("n")
            .help("Set up the next call (⌘N)")
            .disabled(model.call.isActive)
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
        }
        .frame(width: Tacit.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Tacit.studio)
        .environment(\.colorScheme, .dark)
    }

    private func count(for item: SidebarItem) -> Int? {
        switch item {
        case .calls: model.history.items.isEmpty ? nil : model.history.items.count
        case .knowledge: model.knowledge.documents.isEmpty ? nil : model.knowledge.documents.count
        default: nil
        }
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let count: Int?
    let isSelected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .frame(width: 18)
                    .foregroundStyle(isSelected ? Tacit.amber : Tacit.onStudioSecondary)
                Text(item.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                    .foregroundStyle(isSelected ? Tacit.onStudio : Tacit.onStudioSecondary)
                Spacer(minLength: 4)
                if let count {
                    Text("\(count)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Tacit.onStudioSecondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                isSelected ? Tacit.studioRaised : Color.white.opacity(hovering ? 0.05 : 0),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .keyboardShortcut(item.shortcut, modifiers: .command)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Shown in the sidebar while a call runs: the amber light and the call clock.
private struct LiveCallRow: View {
    let call: CallSession
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                CueLight(size: 8, pulsing: call.phase == .live)
                Text(call.isSimulating ? "Simulating" : "On a call")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(Tacit.onStudio)
                Spacer(minLength: 4)
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(clock)
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Tacit.onStudioSecondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help("Open the live transcript")
    }

    private var clock: String {
        let seconds = Int(call.elapsed)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
