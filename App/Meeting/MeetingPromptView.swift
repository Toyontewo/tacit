import TacitEngine
import SwiftUI

/// "Zoom is using your mic. Start a Sales call?" shown where the pill would be.
struct MeetingPromptView: View {
    let app: AppModel
    let meeting: MeetingApp

    var body: some View {
        @Bindable var model = app

        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                CueLight(size: 8, pulsing: true)
                Text(meeting.isBrowser ? "\(meeting.name) is using your mic" : "Meeting detected in \(meeting.name)")
                    .font(.system(size: 14, weight: .heavy, design: .rounded))
                    .foregroundStyle(Tacit.ink)
                Spacer(minLength: 12)
                Button {
                    app.meetings.dismiss()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Tacit.ink3)
                }
                .buttonStyle(.plain)
                .help("Not now")
            }

            HStack(spacing: 8) {
                Text("Start")
                Picker("Call type", selection: $model.selectedCallTypeID) {
                    ForEach(app.callTypes.configs) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
                Text("call?")
            }
            .font(.system(size: 13))
            .foregroundStyle(Tacit.ink)

            HStack(spacing: 8) {
                Button {
                    app.meetings.dismiss()
                    Task { await app.startCall() }
                } label: {
                    Text(app.nextCall.isEmpty ? "Start" : "Start with Brief")
                }
                .buttonStyle(.tacitPrimaryCompact)
                .disabled(!app.secrets.contains(.assemblyAI))

                Button("Brief…") {
                    app.meetings.dismiss()
                    app.openWindow(WindowID.precall)
                }
                .buttonStyle(.tacitSecondary)
                Button("Not Now") { app.meetings.dismiss() }
                    .buttonStyle(.tacitSecondary)
            }

            Label("Let everyone know the call is transcribed.", systemImage: "info.circle")
                .font(.system(size: 11.5))
                .foregroundStyle(Tacit.ink3)
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .overlaySurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
