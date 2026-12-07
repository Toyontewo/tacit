import SwiftUI

/// First-run screen: explains each permission and collects the two required API keys.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    let onFinish: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 12) {
                    Image(nsImage: NSApp.applicationIconImage)
                        .resizable()
                        .frame(width: 56, height: 56)
                    CueLine(text: "Set up Tacit", size: 32)
                    Text("It listens to your calls and shows short advice on screen. Audio is never saved, only transcripts, and everything stays on this Mac except what's sent to your speech and AI providers.")
                        .font(.system(size: 15))
                        .foregroundStyle(Tacit.ink2)
                        .lineSpacing(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                section("Permissions") { PermissionsList() }
                section("API keys") { APIKeysList(providers: [.assemblyAI, .deepSeek]) }

                Label("Always tell the people on the call that it's being transcribed.", systemImage: "exclamationmark.bubble")
                    .font(Tacit.body.weight(.medium))
                    .foregroundStyle(Tacit.ink2)

                HStack(alignment: .center, spacing: 14) {
                    if !canFinish {
                        Text("Allow the microphone and save both keys to continue. You can change everything later in Settings.")
                            .font(Tacit.meta)
                            .foregroundStyle(Tacit.ink3)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button("Finish Setup", action: onFinish)
                        .buttonStyle(.tacitPrimary)
                        .keyboardShortcut(.defaultAction)
                        .disabled(!canFinish)
                }
            }
            .padding(.horizontal, 40)
            .padding(.top, 48)
            .padding(.bottom, 36)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .tacitGround()
    }

    private var canFinish: Bool {
        model.permissions.requiredGranted && model.missingRequiredKeys.isEmpty
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Tacit.cue(18)).foregroundStyle(Tacit.ink)
            content()
        }
    }
}
