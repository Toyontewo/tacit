import AppKit
import TacitCore
import TacitEngine
import SwiftUI
import UniformTypeIdentifiers

/// One saved call: the cue card (what the call came to), Summary | Transcript, and the
/// "Ask about this meeting" bar.
struct CallDetailView: View {
    @Environment(AppModel.self) private var model
    let record: CallRecord
    @State private var tab: Tab = .summary
    @State private var confirmDelete = false

    enum Tab: String, CaseIterable { case summary = "Summary", transcript = "Transcript" }

    private var history: CallHistory { model.history }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    cueCard
                    switch tab {
                    case .summary: CallNotesView(record: record)
                    case .transcript: TranscriptTab(record: record)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
                .frame(maxWidth: 780, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            CallChatView(record: record)
        }
        .confirmationDialog("Delete this call?", isPresented: $confirmDelete) {
            Button("Delete Call", role: .destructive) { history.delete(record.id) }
        } message: {
            Text("The transcript, notes and email are removed from this Mac.")
        }
    }

    /// Tabs on the left, actions on the right, sitting in the title bar strip.
    private var topBar: some View {
        HStack(spacing: 10) {
            Picker("View", selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Spacer()
            status
            // Full label when there's room, icon only in a narrow window.
            ViewThatFits(in: .horizontal) {
                emailButton(showsTitle: true)
                emailButton(showsTitle: false)
            }
            Menu {
                Button("Export as Markdown…", systemImage: "square.and.arrow.down", action: export)
                Divider()
                Button("Delete Call…", systemImage: "trash", role: .destructive) { confirmDelete = true }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Tacit.ink2)
                    .frame(width: 28, height: 28)
                    .background(Tacit.ink.opacity(0.05), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("More")
        }
        .padding(.horizontal, 24)
        .padding(.top, 34)
        .padding(.bottom, 12)
    }

    private func emailButton(showsTitle: Bool) -> some View {
        let title = record.followUpEmail == nil ? "Write Follow-up" : "Rewrite Email"
        return Button {
            tab = .summary
            history.writeEmail(record.id)
        } label: {
            if showsTitle {
                Label(title, systemImage: "envelope").fixedSize()
            } else {
                Image(systemName: "envelope")
            }
        }
        .buttonStyle(.tacitSecondary)
        .help(title)
        .disabled(history.writingEmail.contains(record.id) || record.spokenLines.isEmpty)
    }

    /// The call in one line, then who, when, how long and what it cost, then the next step.
    private var cueCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            CueLine(text: record.title, size: 26)
                .textSelection(.enabled)
            Text(metaLine)
                .font(Tacit.body)
                .foregroundStyle(Tacit.ink2)
                .help(record.usage.totalTokens > 0 ? CostFormat.breakdown(record.usage) : "")
            if let next = nextStep {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    CueLight(size: 7).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 }
                    (Text("Next  ").font(.system(size: 13, weight: .bold)).foregroundStyle(Tacit.amberInk)
                     + Text(next).font(Tacit.body.weight(.medium)).foregroundStyle(Tacit.ink))
                        .textSelection(.enabled)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cueCard(padding: 22)
    }

    /// Who · type · date · duration · cost. Hover shows the cost breakdown.
    private var metaLine: String {
        var parts: [String] = []
        let who = [record.contactName, record.companyName].compactMap { $0 }.joined(separator: ", ")
        if !who.isEmpty { parts.append(who) }
        parts.append(record.callTypeName)
        parts.append(record.startedAt.formatted(date: .abbreviated, time: .shortened))
        parts.append(CallFormat.duration(record.durationMs))
        if record.usage.totalTokens > 0 || record.usage.sttSeconds > 0 {
            // Keep "≈ $0.004" together when the line wraps.
            parts.append(CostFormat.summary(record.usage).replacingOccurrences(of: "≈ ", with: "≈\u{00A0}"))
        }
        return parts.joined(separator: " · ")
    }

    /// The first action item, or the first next step, from the notes.
    private var nextStep: String? {
        guard let summary = record.notes.summary else { return nil }
        if let item = summary.actionItems.first {
            return item.task + (item.due.map { " · \($0)" } ?? "")
        }
        return summary.nextSteps.first
    }

    @ViewBuilder
    private var status: some View {
        Group {
            if history.summarizing.contains(record.id) {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.mini)
                    Text("Writing notes")
                }
                .foregroundStyle(Tacit.ink2)
            } else {
                switch record.notes {
                case .ready: if record.isSimulated { SimulatedTag() }
                case .failed: Label("Notes failed", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Tacit.danger)
                case .pending: Label("No notes yet", systemImage: "circle.dashed").foregroundStyle(Tacit.ink3)
                }
            }
        }
        .font(.system(size: 12, weight: .semibold))
        .fixedSize()
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = CallMarkdownExporter.fileName(for: record)
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            // Read the stored copy so the latest email edits are included.
            let latest = history.record(record.id) ?? record
            try CallMarkdownExporter.markdown(for: latest).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            NSAlert(error: error).runModal()
        }
    }
}

private struct TranscriptTab: View {
    let record: CallRecord

    var body: some View {
        if record.spokenLines.isEmpty {
            TacitEmptyState(title: "No transcript", systemImage: "text.bubble")
                .cueCard()
        } else {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(record.spokenLines) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(CallFormat.clock(line.startMs))
                            .font(Tacit.meta.monospacedDigit())
                            .foregroundStyle(Tacit.ink3)
                            .frame(width: 44, alignment: .trailing)
                        Text(line.speaker.label)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(line.speaker == .me ? Tacit.blue : Tacit.ink)
                            .frame(width: 40, alignment: .leading)
                        Text(line.text)
                            .font(Tacit.reading)
                            .foregroundStyle(Tacit.ink)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .cueCard()
        }
    }
}
