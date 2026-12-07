import TacitCore
import TacitProviders
import SwiftUI

struct APIKeysList: View {
    var providers: [ProviderKey] = ProviderKey.allCases

    var body: some View {
        GroupedCard {
            ForEach(providers) { provider in
                APIKeyRow(provider: provider)
            }
        }
    }
}

private struct APIKeyRow: View {
    @Environment(AppModel.self) private var model
    let provider: ProviderKey

    @State private var draft = ""
    @State private var isSaved = false
    @State private var isChecking = false
    @State private var message: (text: String, isError: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.displayName).font(Tacit.rowTitle).foregroundStyle(Tacit.ink)
                    Text(provider.purpose).font(Tacit.body).foregroundStyle(Tacit.ink2)
                }
                Spacer()
                Link("Get a key", destination: provider.consoleURL).font(Tacit.body.weight(.medium)).foregroundStyle(Tacit.blue)
            }

            HStack(spacing: 8) {
                TacitTextField(placeholder: isSaved ? "Saved in Keychain" : "Paste API key", text: $draft, secure: true)
                    .onSubmit(save)

                Button("Save", action: save)
                    .buttonStyle(.tacitPrimaryCompact)
                    .disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty || isChecking)

                if isSaved {
                    Button("Test", action: testSaved).buttonStyle(.tacitSecondary).disabled(isChecking)
                    Button("Remove", role: .destructive, action: remove)
                        .buttonStyle(TacitSecondaryButtonStyle(tint: Tacit.danger))
                        .disabled(isChecking)
                }
            }

            HStack(spacing: 6) {
                if isChecking {
                    ProgressView().controlSize(.small)
                    Text("Checking key…").font(Tacit.meta).foregroundStyle(Tacit.ink2)
                } else if let message {
                    Image(systemName: message.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(message.isError ? Tacit.danger : Tacit.done)
                    Text(message.text).font(Tacit.meta).foregroundStyle(Tacit.ink2)
                } else if isSaved {
                    Image(systemName: "lock.fill").foregroundStyle(Tacit.ink3)
                    Text("Stored in your Keychain").font(Tacit.meta).foregroundStyle(Tacit.ink3)
                }
            }
            .font(Tacit.meta)
            .frame(minHeight: 16)
        }
        .onAppear { isSaved = model.secrets.contains(provider) }
    }

    private func save() {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        Task {
            isChecking = true
            let result = await KeyValidator().validate(provider, key: key)
            isChecking = false
            switch result {
            case .valid:
                store(key)
            case .invalid(let reason):
                message = (reason + " Not saved.", true)
            case .failed(let reason):
                // Network trouble shouldn't block saving a key the user trusts.
                store(key)
                if isSaved { message = ("Saved, but couldn't verify: \(reason)", true) }
            }
        }
    }

    private func store(_ key: String) {
        do {
            try model.secrets.write(key, for: provider)
            draft = ""
            isSaved = true
            message = ("Key works and is saved.", false)
        } catch {
            message = (error.localizedDescription, true)
        }
    }

    private func testSaved() {
        Task {
            guard let key = try? model.secrets.read(provider) else {
                message = ("Couldn't read the saved key.", true)
                return
            }
            isChecking = true
            let result = await KeyValidator().validate(provider, key: key)
            isChecking = false
            message = switch result {
            case .valid: ("Key works.", false)
            case .invalid(let reason), .failed(let reason): (reason, true)
            }
        }
    }

    private func remove() {
        do {
            try model.secrets.delete(provider)
            isSaved = false
            message = nil
        } catch {
            message = (error.localizedDescription, true)
        }
    }
}
