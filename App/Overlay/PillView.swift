import SwiftUI

/// The floating toolbar at the top centre of the screen. Studio-dark in both appearances,
/// with the amber cue light while a call is live.
struct PillView: View {
    @Bindable var overlay: OverlayModel

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                Button("Open Tacit") { overlay.onMenuAction(.openMain) }
                Button("Live Transcript") { overlay.onMenuAction(.openTranscript) }
                Button("Settings…") { overlay.onMenuAction(.openSettings) }
                Divider()
                Button("Check Screen-Share Hiding") { overlay.onMenuAction(.runShareCheck) }
                Button("Hide Overlay") { overlay.onMenuAction(.hideOverlay) }
            } label: {
                Image("MenuBarLive")
                    .resizable()
                    .frame(width: 20, height: 20)
                    .foregroundStyle(Tacit.onStudio)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 34, height: 34)
            .help("Tacit")

            if overlay.startedAt != nil {
                CueLight(size: 7, pulsing: overlay.connection == nil)
                    .padding(.trailing, 4)
                    .help(overlay.connection == nil ? "Listening" : overlay.connection?.detail ?? "")
            }

            PillIconButton(systemImage: "stop.fill", help: "End the call", tint: OverlayStyle.danger) {
                overlay.onStop()
            }

            PillIconButton(
                systemImage: "circle.lefthalf.filled",
                help: overlay.showsProgress ? "Hide call plan progress" : "Show call plan progress",
                isOn: overlay.showsProgress
            ) {
                overlay.showsProgress.toggle()
            }

            if let badge = overlay.modeBadge {
                Text(badge)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(Tacit.onStudio)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.white.opacity(0.12), in: .capsule)
                    .help("Replaying a saved transcript. No audio is captured.")
            }

            if let connection = overlay.connection {
                HStack(spacing: 5) {
                    if connection.isError {
                        Image(systemName: "exclamationmark.triangle.fill")
                    } else {
                        ProgressView().controlSize(.mini)
                    }
                    Text(connection.text)
                }
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundStyle(connection.isError ? .white : Tacit.amber)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(connection.isError ? AnyShapeStyle(OverlayStyle.danger) : AnyShapeStyle(Tacit.amber.opacity(0.16)), in: .capsule)
                .help(connection.detail)
            }

            if overlay.showsShareBadge, overlay.shareCheck.isVisible {
                Text("VISIBLE IN SHARE")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(OverlayStyle.danger, in: .capsule)
                    .help("Screen sharing can see this overlay. Share a single window instead of the whole screen.")
            }

            Button {
                overlay.onAssist()
            } label: {
                Label("Assist", systemImage: "sparkles")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .frame(height: 32)
                    .background(OverlayStyle.primary, in: .capsule)
            }
            .buttonStyle(.plain)
            .help("Get advice now (⌘↩)")
            .padding(.leading, 2)
        }
        .padding(.horizontal, 6)
        .frame(height: 44)
        .environment(\.colorScheme, .dark)
        .overlaySurface(Capsule(), studio: true)
    }
}

private struct PillIconButton: View {
    let systemImage: String
    let help: String
    var tint: Color = Tacit.onStudio
    var isOn = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(isOn ? Tacit.onStudio : (hovering ? tint : Tacit.onStudioSecondary))
                .frame(width: 32, height: 32)
                .background(Color.white.opacity(isOn ? 0.12 : (hovering ? 0.1 : 0)), in: .circle)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}
