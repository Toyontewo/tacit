import TacitProviders
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    /// True inside the main window, false in the standalone Settings window.
    var embedded = false
    @State private var page: Page = .general

    enum Page: String, CaseIterable, Identifiable {
        case general = "General", overlay = "Overlay", keys = "API Keys", permissions = "Permissions"
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .overlay: "rectangle.on.rectangle"
            case .keys: "key"
            case .permissions: "lock.shield"
            }
        }
    }

    var body: some View {
        if embedded {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("Settings").font(Tacit.pageTitle).foregroundStyle(Tacit.ink)
                    Spacer()
                    Picker("Section", selection: $page) {
                        ForEach(Page.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.horizontal, 24)
                .padding(.top, 40)
                .padding(.bottom, 14)
                SettingsPage(page: page)
            }
        } else {
            TabView(selection: $page) {
                ForEach(Page.allCases) { page in
                    Tab(page.rawValue, systemImage: page.symbol, value: page) {
                        SettingsPage(page: page).tacitGround()
                    }
                }
            }
            .frame(minWidth: 600, idealWidth: 640, minHeight: 480)
            .tint(Tacit.blueFill)
        }
    }
}

/// One settings page as cards on the grey ground.
private struct SettingsPage: View {
    let page: SettingsView.Page

    var body: some View {
        ScrollView {
            Group {
                switch page {
                case .general: GeneralSettings()
                case .overlay: OverlaySettings()
                case .keys: APIKeysList()
                case .permissions: PermissionsList()
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxWidth: 680, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct GeneralSettings: View {
    @Environment(AppModel.self) private var model
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    var body: some View {
        @Bindable var model = model

        VStack(alignment: .leading, spacing: 20) {
            SettingsCard(footer: launchError) {
                SettingsRow(title: "Your name", detail: "Signs your follow-up emails") {
                    TacitTextField(placeholder: "Name", text: $model.userName).frame(width: 220)
                }
                SettingsRow(title: "Launch at login") {
                    Toggle("Launch at login", isOn: $launchAtLogin).labelsHidden().toggleStyle(.switch)
                        .onChange(of: launchAtLogin) { _, enabled in setLaunchAtLogin(enabled) }
                }
                SettingsRow(title: "Detect meetings", detail: "When Zoom, Teams, Slack, Discord, FaceTime, Webex or a browser holds the mic for a few seconds, Tacit offers to start a call. It only checks which apps use the mic; it never listens.") {
                    Toggle("Detect meetings", isOn: $model.detectMeetings).labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Transcription", footer: "Echo cancellation stops your mic from transcribing the other side when you're on speakers. With headphones you can turn it off.") {
                SettingsRow(title: "AssemblyAI model") {
                    Picker("AssemblyAI model", selection: $model.sttModel) {
                        ForEach(AssemblyAIModel.allCases) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                }
                SettingsRow(title: "Echo cancellation") {
                    Toggle("Echo cancellation", isOn: $model.echoCancellation).labelsHidden().toggleStyle(.switch)
                }
            }
            .disabled(model.call.isActive)

            SettingsCard(title: "Advice", footer: "Automatic advice reacts to what the other side says, at most one card every 9 seconds. Assist (⌘↩) and typed questions always work. Flash answers in about 1.5 seconds; Pro is slower and better suited to post-call notes.") {
                SettingsRow(title: "Advice model") {
                    Picker("Advice model", selection: $model.adviceModel) {
                        ForEach(DeepSeekModel.allCases) { Text($0.displayName).tag($0) }
                    }
                    .labelsHidden().fixedSize()
                    .disabled(model.call.isActive)
                }
                SettingsRow(title: "Automatic advice") {
                    Toggle("Automatic advice", isOn: $model.automaticAdvice).labelsHidden().toggleStyle(.switch)
                }
            }

            SettingsCard(title: "Privacy") {
                privacyRow("Audio", "Never saved")
                privacyRow("Transcripts", "Stored locally until you delete them")
                privacyRow("Sent to DeepSeek", "The last 2.5 minutes of transcript per advice request; the whole transcript for notes, emails and questions after the call")
                privacyRow("Telemetry", "None")
            }
        }
    }

    private func privacyRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(title).font(Tacit.body.weight(.medium)).foregroundStyle(Tacit.ink).frame(width: 130, alignment: .leading)
            Text(value).font(Tacit.body).foregroundStyle(Tacit.ink2).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchError = nil
        } catch {
            launchError = error.localizedDescription
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
