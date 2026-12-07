import AppKit
import TacitAudio
import TacitCore
import TacitEngine
import SwiftUI
import UniformTypeIdentifiers

/// Both audio streams, their latency, and the merged transcript.
struct LiveTranscriptView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 14) {
            ControlsBar()
            TranscriptList(call: model.call)
                .background(Tacit.card, in: RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: Tacit.cardRadius, style: .continuous).strokeBorder(Tacit.rule, lineWidth: 0.5))
                .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
            FooterBar(call: model.call, advice: model.advice)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 14)
        .frame(minWidth: 640, minHeight: 500)
        .tacitGround()
        .tint(Tacit.blueFill)
    }
}

private struct ControlsBar: View {
    @Environment(AppModel.self) private var model
    @State private var apps: [AudioApp] = []

    var body: some View {
        @Bindable var model = model
        let call = model.call

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if call.isActive {
                    Button(role: .destructive) {
                        Task { await call.stop() }
                    } label: {
                        Label("Stop", systemImage: "stop.fill").frame(minWidth: 64)
                    }
                    .buttonStyle(TacitSecondaryButtonStyle(tint: Tacit.danger))
                    .disabled(call.phase != .live)
                } else {
                    Button {
                        Task { await model.startCall() }
                    } label: {
                        Label("Start", systemImage: "record.circle").frame(minWidth: 64)
                    }
                    .buttonStyle(.tacitPrimary)
                    .disabled(!model.secrets.contains(.assemblyAI))
                }

                Picker("Other side", selection: $model.audioSource) {
                    Text(SystemAudioSource.allSystemAudio.label).tag(SystemAudioSource.allSystemAudio)
                    if !apps.isEmpty { Divider() }
                    ForEach(apps) { app in
                        Text(app.isPlayingAudio ? "\(app.name)  ●" : app.name)
                            .tag(SystemAudioSource.app(bundleID: app.bundleID, name: app.name))
                    }
                }
                .frame(maxWidth: 280)
                .disabled(call.isActive)

                ColumnIconButton(systemImage: "arrow.clockwise", help: "Refresh the app list. ● means the app is playing audio now.") {
                    apps = AudioProcessList.apps()
                }
                .disabled(call.isActive)

                Toggle("Echo cancellation", isOn: $model.echoCancellation)
                    .font(Tacit.body)
                    .foregroundStyle(Tacit.ink)
                    .disabled(call.isActive)
                    .help("Use when you're not on headphones. Stops the mic from transcribing the other side.")

                Spacer()
            }

            HStack(spacing: 12) {
                StreamCard(speaker: .me, call: call)
                StreamCard(speaker: .them, call: call)
            }

            if let warning = warning(for: call) {
                Label(warning, systemImage: "exclamationmark.triangle.fill")
                    .font(Tacit.body.weight(.medium))
                    .foregroundStyle(Tacit.amberInk)
            } else if call.phase == .live {
                Label("Remind everyone on the call that it's being transcribed.", systemImage: "exclamationmark.bubble")
                    .font(Tacit.body)
                    .foregroundStyle(Tacit.ink2)
            }
        }
        .onAppear { apps = AudioProcessList.apps() }
    }

    private func warning(for call: CallSession) -> String? {
        if !model.secrets.contains(.assemblyAI) { return "Add your AssemblyAI key in Settings to start." }
        if call.isActive, let error = model.advice.setupError { return error }
        if call.phase == .live, !call.heardThem, call.elapsed > 20 {
            return "No audio from the other side yet. Check System Audio Recording permission in System Settings, or the selected app."
        }
        return nil
    }
}

private struct StreamCard: View {
    let speaker: Speaker
    let call: CallSession

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(dotColor).frame(width: 8, height: 8)
                Text(speaker == .me ? "You (mic)" : "Them (system audio)").font(Tacit.rowTitle).foregroundStyle(Tacit.ink)
                Spacer()
                if speaker == .me, call.isActive {
                    Text(call.echoCancellationActive ? "Echo cancel on" : "Echo cancel off")
                        .font(Tacit.meta)
                        .foregroundStyle(Tacit.ink3)
                }
            }
            LevelMeter(level: call.levels[speaker] ?? 0)
            Text(statusLine)
                .font(Tacit.meta)
                .foregroundStyle(isError ? Tacit.danger : Tacit.ink2)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cueCard(radius: 12, padding: 14)
    }

    private var isError: Bool {
        if case .error = call.status[speaker] { true } else { false }
    }

    private var dotColor: Color {
        switch call.status[speaker] ?? .off {
        case .live: Tacit.amber
        case .connecting: Tacit.ink3
        case .reconnecting, .waitingForNetwork: Tacit.amber.opacity(0.5)
        case .error: Tacit.dangerFill
        case .off: Tacit.ink3.opacity(0.4)
        }
    }

    private var statusLine: String {
        let status = call.status[speaker] ?? .off
        guard status == .live || (status == .off && call.endedAt != nil) else { return status.label }
        let final = call.latency.stats(speaker: speaker, kind: .final)
        let partial = call.latency.stats(speaker: speaker, kind: .partial)
        guard final != nil || partial != nil else { return "\(status.label) · waiting for speech" }
        var parts: [String] = []
        if let partial { parts.append("first words \(partial.medianMs) ms") }
        if let final { parts.append("final \(final.medianMs) ms (p90 \(final.p90Ms))") }
        return parts.joined(separator: " · ")
    }
}

private struct LevelMeter: View {
    let level: Float

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Tacit.ink.opacity(0.07))
                Capsule()
                    .fill(Tacit.blueFill)
                    .frame(width: proxy.size.width * CGFloat(level))
                    .animation(.linear(duration: 0.08), value: level)
            }
        }
        .frame(height: 6)
    }
}

private struct TranscriptList: View {
    let call: CallSession

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if call.transcript.utterances.isEmpty, call.transcript.partials.isEmpty {
                    Text(call.isActive ? "Listening…" : "Start a call to see the live transcript here.")
                        .font(Tacit.reading)
                        .foregroundStyle(Tacit.ink2)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                ForEach(call.transcript.utterances) { utterance in
                    UtteranceRow(utterance: utterance)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                }
                ForEach(Speaker.allCases, id: \.self) { speaker in
                    if let partial = call.transcript.partials[speaker] {
                        PartialRow(speaker: speaker, text: partial.text)
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                    }
                }
                Color.clear.frame(height: 1).id("bottom").listRowSeparator(.hidden).listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .padding(.vertical, 6)
            .onChange(of: call.transcript.utterances.count) { proxy.scrollTo("bottom") }
            .onChange(of: call.transcript.partials) { proxy.scrollTo("bottom") }
        }
    }
}

private struct UtteranceRow: View {
    let utterance: Utterance

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(Self.timestamp(utterance.startMs))
                .font(Tacit.meta.monospacedDigit())
                .foregroundStyle(Tacit.ink3)
                .frame(width: 44, alignment: .leading)
            Text(utterance.speaker.label)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(utterance.speaker == .me ? Tacit.blue : Tacit.ink)
                .frame(width: 44, alignment: .leading)
            Text(utterance.text)
                .font(Tacit.reading)
                .textSelection(.enabled)
                .strikethrough(utterance.isLikelyEcho)
                .foregroundStyle(utterance.isLikelyEcho ? Tacit.ink3 : Tacit.ink)
            if utterance.isLikelyEcho {
                TagChip(text: "echo")
                    .help("The mic picked up the other side through your speakers. Ignored by the advice engine.")
            }
        }
    }

    static func timestamp(_ ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

private struct PartialRow: View {
    let speaker: Speaker
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("…").frame(width: 44, alignment: .leading).foregroundStyle(Tacit.ink3)
            Text(speaker.label)
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .foregroundStyle(Tacit.ink3)
                .frame(width: 44, alignment: .leading)
            Text(text).font(Tacit.reading).italic().foregroundStyle(Tacit.ink2)
        }
    }
}

private struct FooterBar: View {
    let call: CallSession
    let advice: AdviceCoordinator

    var body: some View {
        HStack {
            TimelineView(.periodic(from: .now, by: 1)) { _ in
                Text(footerText).font(Tacit.meta.monospacedDigit()).foregroundStyle(Tacit.ink2)
            }
            Spacer()
            Button("Copy Transcript", action: copyTranscript)
                .buttonStyle(.tacitSecondary)
                .disabled(call.transcript.utterances.isEmpty)
            Button("Export Fixture…", action: exportFixture)
                .buttonStyle(.tacitSecondary)
                .disabled(call.transcript.utterances.isEmpty || call.isActive)
                .help("Save as JSON to replay later in simulation mode.")
        }
    }

    private var footerText: String {
        guard call.startedAt != nil else { return "Not started" }
        let elapsed = Int(call.elapsed)
        let cost = CostFormat.usd(call.estimatedSTTCost + advice.usage.costUSD)
        var text = String(format: "%02d:%02d", elapsed / 60, elapsed % 60)
            + " · \(call.transcript.utterances.count) turns"
        text += " · cost ≈ \(cost)"
        if call.reconnectCount > 0 { text += " · reconnected \(call.reconnectCount)×" }
        text += " · \(advice.cardCount) cards"
        if let median = advice.medianFirstTextMs {
            text += " · advice ≈ \(median) ms to first words"
        }
        if advice.usage.inputTokens > 0 {
            text += " · \(advice.usage.inputTokens + advice.usage.outputTokens) tokens"
        }
        return text
    }

    private func copyTranscript() {
        let text = call.transcript.utterances
            .filter { !$0.isLikelyEcho }
            .map { "[\(UtteranceRow.timestamp($0.startMs))] \($0.speaker.label): \($0.text)" }
            .joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    private func exportFixture() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        let date = (call.startedAt ?? .now).formatted(.verbatim(
            "\(day: .twoDigits)-\(month: .twoDigits)-\(year: .defaultDigits)",
            timeZone: .current, calendar: .current
        ))
        panel.nameFieldStringValue = "call-\(date).json"
        panel.message = "Transcripts stay on this Mac. Save where you keep test fixtures."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try call.fixture(title: url.deletingPathExtension().lastPathComponent).encoded().write(to: url)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}
