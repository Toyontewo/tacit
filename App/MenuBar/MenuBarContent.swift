import TacitCore
import SwiftUI

struct MenuBarContent: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        @Bindable var model = model
        let call = model.call

        Text(statusLine)

        Divider()

        if call.isActive {
            Button("Stop Call") { Task { await call.stop() } }
                .disabled(call.phase != .live)
        } else {
            Button(model.nextCall.isEmpty ? "Start Call" : "Start Call with Brief") {
                showTranscript()
                Task { await model.startCall() }
            }
            .disabled(!model.secrets.contains(.assemblyAI))
            Button("New Call…") {
                openWindow(id: WindowID.precall)
                NSApp.activate()
            }
            .keyboardShortcut("n")
        }

        Button("Show Live Transcript") { showTranscript() }

        Button(model.overlay.overlay.isShown ? "Hide Overlay" : (call.isActive ? "Show Overlay" : "Preview Overlay")) {
            model.overlay.toggle()
        }

        Picker("Call Type", selection: $model.selectedCallTypeID) {
            ForEach(model.callTypes.configs) { Text($0.name).tag($0.id) }
        }
        .disabled(call.isActive)

        Menu("Simulate Call") {
            Button("Sample for \(model.currentCallType?.name ?? "this call type")") {
                showTranscript()
                model.simulateSample()
            }
            Button("Sample at 2× speed") {
                showTranscript()
                model.simulateSample(speed: 2)
            }
            Button("From Transcript File…") { simulateFromFile() }
        }
        .disabled(call.isActive)

        Divider()

        Button("Open Tacit…") {
            openWindow(id: WindowID.main)
            NSApp.activate()
        }
        .keyboardShortcut("o")

        SettingsLink {
            Text("Settings…")
        }
        .keyboardShortcut(",")

        Divider()

        Button("Quit Tacit") {
            Task {
                await call.stop()
                NSApp.terminate(nil)
            }
        }
        .keyboardShortcut("q")
    }

    private func simulateFromFile() {
        NSApp.activate()
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.message = "Choose a transcript exported from the Live Transcript window."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let fixture = try TranscriptFixture.decode(Data(contentsOf: url))
            showTranscript()
            model.simulate(fixture)
        } catch {
            model.startError = "That file isn't a Tacit transcript: \(error.localizedDescription)"
            showTranscript()
        }
    }

    private func showTranscript() {
        openWindow(id: WindowID.transcript)
        NSApp.activate()
    }

    private var statusLine: String {
        switch model.call.phase {
        case .starting: return "Starting call…"
        case .live:
            let seconds = Int(model.call.elapsed)
            let prefix = model.call.isSimulating ? "Simulating" : "Live"
            return String(format: "\(prefix) · %02d:%02d", seconds / 60, seconds % 60)
        case .stopping: return "Stopping…"
        case .idle: break
        }
        let missing = model.missingRequiredKeys
        if !missing.isEmpty {
            return "Add API key: " + missing.map(\.displayName).joined(separator: ", ")
        }
        if !model.permissions.requiredGranted { return "Microphone access needed" }
        return "Idle"
    }
}
