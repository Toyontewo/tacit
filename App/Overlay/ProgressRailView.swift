import TacitCore
import SwiftUI

/// Slim vertical capsule on the right edge: call timer, call-plan stage dots, counter.
struct ProgressRailView: View {
    @Bindable var overlay: OverlayModel

    var body: some View {
        VStack(spacing: 12) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(elapsed(at: context.date))
                    .font(.system(size: 11, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Tacit.onStudio)
            }

            VStack(spacing: 10) {
                ForEach(Array(overlay.progress.stages.enumerated()), id: \.offset) { index, name in
                    StageDot(state: overlay.progress.state(at: index))
                        .help("\(name): \(label(for: overlay.progress.state(at: index))). Click to toggle.")
                        .onTapGesture { overlay.onToggleStage(index) }
                }
            }

            Text(overlay.progress.counter)
                .font(.system(size: 11, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(Tacit.onStudioSecondary)
        }
        .padding(.vertical, 14)
        .frame(width: 48)
        .environment(\.colorScheme, .dark)
        .overlaySurface(Capsule(), studio: true)
        .animation(.easeOut(duration: 0.25), value: overlay.progress)
    }

    private func elapsed(at date: Date) -> String {
        let seconds = max(0, Int(date.timeIntervalSince(overlay.startedAt ?? date)))
        return seconds >= 3600
            ? String(format: "%d:%02d", seconds / 3600, seconds % 3600 / 60)
            : String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    private func label(for state: StageProgress.State) -> String {
        switch state {
        case .done: "covered"
        case .current: "now"
        case .upcoming: "coming up"
        }
    }
}

private struct StageDot: View {
    let state: StageProgress.State

    var body: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Tacit.onStudio)
                Image(systemName: "checkmark").font(.system(size: 8, weight: .heavy)).foregroundStyle(Tacit.studio)
            case .current:
                Circle().fill(Tacit.amber)
                Circle().stroke(Tacit.amber.opacity(0.35), lineWidth: 3).padding(-3.5)
            case .upcoming:
                Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 1.5)
            }
        }
        .frame(width: 16, height: 16)
        .contentShape(.circle)
    }
}
