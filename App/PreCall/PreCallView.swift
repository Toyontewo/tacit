import TacitCore
import SwiftUI

/// New Call window: call type, who it's with, a typed or dictated brief, and what we know
/// from earlier calls with them. Everything here goes to the advice model with the call.
struct PreCallView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var dictation = DictationController()
    @State private var dictationBase = ""
    @State private var related: [CallRecord] = []

    var body: some View {
        @Bindable var model = model

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    CueLine(text: "New call", size: 26)
                    Text("Who it's with and what you want from it. Advice uses all of this.")
                        .font(Tacit.body)
                        .foregroundStyle(Tacit.ink2)
                }

                SettingsCard {
                    SettingsRow(title: "Call type") {
                        Picker("Call type", selection: $model.selectedCallTypeID) {
                            ForEach(model.callTypes.configs) { Text($0.name).tag($0.id) }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    SettingsRow(title: "Contact") {
                        HStack(spacing: 6) {
                            TacitTextField(placeholder: "Name", text: $model.nextCall.contact)
                            pastContactsMenu
                        }
                        .frame(width: 250)
                    }
                    SettingsRow(title: "Company") {
                        TacitTextField(placeholder: "Optional", text: $model.nextCall.company).frame(width: 250)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Brief").font(Tacit.sectionTitle).foregroundStyle(Tacit.ink)
                        Spacer()
                        if dictation.state == .listening {
                            HStack(spacing: 6) {
                                CueLight(size: 7, pulsing: true)
                                Text("Listening on this Mac. Nothing is uploaded.")
                            }
                            .font(Tacit.meta)
                            .foregroundStyle(Tacit.ink2)
                        }
                        Button {
                            toggleDictation()
                        } label: {
                            switch dictation.state {
                            case .idle: Label("Dictate", systemImage: "mic")
                            case .starting: Label("Starting…", systemImage: "mic")
                            case .listening: Label("Stop", systemImage: "stop.fill")
                            case .finishing: Label("Finishing…", systemImage: "mic")
                            }
                        }
                        .buttonStyle(TacitSecondaryButtonStyle(tint: dictation.state == .listening ? Tacit.danger : Tacit.ink))
                        .disabled(dictation.state == .starting || dictation.state == .finishing)
                    }
                    .padding(.leading, 4)

                    TextEditor(text: $model.nextCall.brief)
                        .font(Tacit.reading)
                        .foregroundStyle(Tacit.ink)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 130)
                        .disabled(dictation.state == .listening)
                        .cueCard(padding: 14)

                    if let error = dictation.error {
                        Text(error).font(Tacit.meta).foregroundStyle(Tacit.danger).padding(.leading, 4)
                    }
                    Text("What you know and what you want from the call. It's saved with the call.")
                        .font(Tacit.meta).foregroundStyle(Tacit.ink3).padding(.leading, 4)
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("From previous calls").font(Tacit.sectionTitle).foregroundStyle(Tacit.ink).padding(.leading, 4)
                    VStack(alignment: .leading, spacing: 12) {
                        if related.isEmpty {
                            Text(model.nextCall.contactName == nil && model.nextCall.companyName == nil
                                 ? "Add a contact or company to pull in notes from earlier calls with them."
                                 : "No earlier calls with notes for this contact or company.")
                                .font(Tacit.body).foregroundStyle(Tacit.ink2)
                        } else {
                            ForEach(related) { record in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(record.title).font(Tacit.rowTitle).foregroundStyle(Tacit.ink)
                                    Text("\(record.startedAt.formatted(date: .abbreviated, time: .omitted)) · \(record.callTypeName)")
                                        .font(Tacit.meta).foregroundStyle(Tacit.ink3)
                                    if let overview = record.notes.summary?.overview {
                                        Text(overview).font(Tacit.body).foregroundStyle(Tacit.ink2).lineLimit(3)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .cueCard(padding: 16)
                    if !related.isEmpty {
                        Text("These notes are shared with the advice model during the call.")
                            .font(Tacit.meta).foregroundStyle(Tacit.ink3).padding(.leading, 4)
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 12)
            .padding(.bottom, 20)
        }
        .tacitGround()
        .tint(Tacit.blueFill)
        .safeAreaInset(edge: .bottom) { buttons }
        .frame(minWidth: 500, minHeight: 600)
        .task(id: "\(model.nextCall.contact)|\(model.nextCall.company)") {
            try? await Task.sleep(for: .milliseconds(250))
            related = model.history.related(contact: model.nextCall.contactName, company: model.nextCall.companyName)
        }
        .onDisappear { dictation.stop() }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Button("Clear") { model.nextCall = PreCallSetup() }
                .buttonStyle(.tacitSecondary)
                .disabled(model.nextCall.isEmpty)
            Spacer()
            Button("Simulate Sample") {
                start { model.simulateSample(speed: 2) }
            }
            .buttonStyle(.tacitSecondary)
            .help("Replay this call type's sample transcript with this brief, at 2× speed")
            Button("Start Call") {
                start { Task { await model.startCall() } }
            }
            .buttonStyle(.tacitPrimary)
            .keyboardShortcut(.defaultAction)
            .disabled(!model.secrets.contains(.assemblyAI) || model.call.isActive)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 14)
        .background(Tacit.card)
        .overlay(alignment: .top) { Rectangle().fill(Tacit.rule).frame(height: 0.5) }
    }

    @ViewBuilder
    private var pastContactsMenu: some View {
        let known = model.history.knownContacts()
        if !known.isEmpty {
            Menu {
                ForEach(Array(known.prefix(15).enumerated()), id: \.offset) { _, entry in
                    Button([entry.contact, entry.company].compactMap { $0 }.joined(separator: ", ")) {
                        model.nextCall.contact = entry.contact ?? ""
                        model.nextCall.company = entry.company ?? ""
                    }
                }
            } label: {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Tacit.ink2)
                    .frame(width: 30, height: 30)
                    .background(Tacit.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Pick someone from an earlier call")
        }
    }

    private func toggleDictation() {
        if dictation.state == .listening {
            dictation.stop()
            return
        }
        dictationBase = model.nextCall.brief.trimmingCharacters(in: .whitespacesAndNewlines)
        dictation.start { text in
            model.nextCall.brief = [dictationBase, text].filter { !$0.isEmpty }.joined(separator: dictationBase.isEmpty ? "" : "\n")
        }
    }

    private func start(_ action: () -> Void) {
        dictation.stop()
        action()
        dismissWindow(id: WindowID.precall)
    }
}
