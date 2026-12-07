import KeyboardShortcuts
import SwiftUI

struct OverlaySettings: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        let overlay = model.overlay.overlay

        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(title: "Screen sharing", footer: "The check briefly shows two small squares in the bottom-left corner and captures them the way Zoom, Meet and screen recorders do. It needs Screen Recording permission. If it fails, share a single window instead of your whole screen.") {
                SettingsRow(title: "Hide overlay from screen sharing") {
                    Toggle("Hide overlay from screen sharing", isOn: $model.hideFromSharing).labelsHidden().toggleStyle(.switch)
                }
                HStack(spacing: 10) {
                    Text(overlay.shareCheck.summary)
                        .font(Tacit.body.weight(.medium))
                        .foregroundStyle(statusColor(overlay.shareCheck))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    if overlay.shareCheck == .needsPermission {
                        Button("Allow Screen Recording…") {
                            Task { await model.permissions.request(.screenRecording) }
                        }
                        .buttonStyle(.tacitSecondary)
                    }
                    Button("Check Now") { Task { await model.overlay.runShareCheck() } }
                        .buttonStyle(.tacitSecondary)
                        .disabled(overlay.shareCheck == .running)
                }
                SettingsRow(title: "Check automatically when the overlay appears") {
                    Toggle("Check automatically", isOn: $model.autoShareCheck).labelsHidden().toggleStyle(.switch)
                }
                SettingsRow(title: "Show a red VISIBLE IN SHARE badge if the check fails") {
                    Toggle("Show badge", isOn: $model.showShareBadge).labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Keyboard shortcuts") {
                SettingsRow(title: "Assist now", detail: "During calls") { KeyboardShortcuts.Recorder(for: .assistNow) }
                SettingsRow(title: "Type a question", detail: "During calls") { KeyboardShortcuts.Recorder(for: .focusAsk) }
                SettingsRow(title: "Show or hide the overlay") { KeyboardShortcuts.Recorder(for: .toggleOverlay) }
                SettingsRow(title: "Start or stop a call") { KeyboardShortcuts.Recorder(for: .startStopCall) }
            }

            SettingsCard(footer: "Preview shows sample advice so you can check placement and readability without a call.") {
                SettingsRow(title: "Overlay preview") {
                    Button(overlay.isShown ? "Hide Overlay" : "Preview Overlay") { model.overlay.toggle() }
                        .buttonStyle(.tacitSecondary)
                }
            }
        }
    }

    private func statusColor(_ check: OverlayModel.ShareCheck) -> Color {
        switch check {
        case .hidden: Tacit.done
        case .visible: Tacit.danger
        case .inconclusive, .needsPermission: Tacit.amberInk
        case .notRun, .running: Tacit.ink2
        }
    }
}
