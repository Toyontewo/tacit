import AppKit
import TacitCore
import TacitEngine
import SwiftUI

/// The Summary tab: notes, follow-up email, the brief, advice shown, stages covered.
/// Each block is its own card on the ground; the detail view owns the scrolling.
struct CallNotesView: View {
    @Environment(AppModel.self) private var model
    let record: CallRecord

    private var history: CallHistory { model.history }
    private var isSummarizing: Bool { history.summarizing.contains(record.id) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            notes
                .frame(maxWidth: .infinity, alignment: .leading)
                .cueCard()
            if let error = history.actionError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(Tacit.body)
                    .foregroundStyle(Tacit.danger)
                    .padding(.horizontal, 4)
            }
            if record.followUpEmail != nil || history.writingEmail.contains(record.id) {
                FollowUpEmailBox(record: record).cueCard()
            }
            if record.contact != nil || record.company != nil || record.brief != nil {
                briefSection.frame(maxWidth: .infinity, alignment: .leading).cueCard()
            }
            if !record.cards.isEmpty {
                adviceShown.frame(maxWidth: .infinity, alignment: .leading).cueCard()
            }
            if !record.stages.isEmpty {
                stages.frame(maxWidth: .infinity, alignment: .leading).cueCard()
            }
        }
    }

    @ViewBuilder
    private var notes: some View {
        if isSummarizing {
            NotesSkeleton()
        } else {
            switch record.notes {
            case .ready(let summary):
                SummaryContent(summary: summary)
            case .failed(let message):
                VStack(alignment: .leading, spacing: 10) {
                    Label("The notes couldn't be written", systemImage: "exclamationmark.triangle.fill")
                        .font(Tacit.sectionTitle).foregroundStyle(Tacit.danger)
                    Text(message).font(Tacit.reading).foregroundStyle(Tacit.ink2).textSelection(.enabled)
                    Button("Try Again") { history.summarize(record.id) }.buttonStyle(.tacitPrimaryCompact)
                }
            case .pending:
                VStack(alignment: .leading, spacing: 10) {
                    Text("Notes haven't been written for this call.").font(Tacit.reading).foregroundStyle(Tacit.ink2)
                    Button("Write Notes") { history.summarize(record.id) }.buttonStyle(.tacitPrimaryCompact)
                }
            }
        }
    }

    private var briefSection: some View {
        NotesSection(title: "Before the call") {
            let who = [record.contact, record.company].compactMap { $0 }.joined(separator: ", ")
            if !who.isEmpty { Text("With \(who)").font(Tacit.body).foregroundStyle(Tacit.ink2) }
            if let brief = record.brief {
                Text(brief).font(Tacit.reading).foregroundStyle(Tacit.ink).textSelection(.enabled)
            }
        }
    }

    private var adviceShown: some View {
        NotesSection(title: "Advice shown") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(record.cards) { card in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(CallFormat.clock(card.atMs))
                            .font(Tacit.meta.monospacedDigit()).foregroundStyle(Tacit.ink3)
                            .frame(width: 44, alignment: .trailing)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(card.label).font(Tacit.label).foregroundStyle(Tacit.ink3)
                            Text(card.suggestion)
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundStyle(Tacit.ink)
                                .textSelection(.enabled)
                        }
                        Spacer(minLength: 8)
                        if card.actedOn == true {
                            Label("Used", systemImage: "checkmark.circle.fill")
                                .font(Tacit.label).foregroundStyle(Tacit.done)
                                .help("You said something close to this within 30 seconds")
                        }
                    }
                }
            }
        }
    }

    private var stages: some View {
        NotesSection(title: "Stages covered  \(record.stagesCovered.count) of \(record.stages.count)") {
            let covered = Set(record.stagesCovered)
            FlowRow(record.stages) { stage in
                let done = covered.contains(stage)
                Label(stage, systemImage: done ? "checkmark" : "circle.dashed")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(done ? Tacit.ink : Tacit.ink3)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(done ? Tacit.blueWash : Tacit.ink.opacity(0.04), in: Capsule())
            }
        }
    }
}

/// Placeholder lines while the notes are written.
private struct NotesSkeleton: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let lines = VStack(alignment: .leading, spacing: 10) {
            ForEach([1.0, 0.92, 0.75, 0.5], id: \.self) { fraction in
                GeometryReader { proxy in
                    Capsule().fill(Tacit.ink.opacity(0.07)).frame(width: proxy.size.width * fraction)
                }
                .frame(height: 10)
            }
        }
        VStack(alignment: .leading, spacing: 10) {
            Text("Writing notes from the transcript…").font(Tacit.body).foregroundStyle(Tacit.ink2)
            if reduceMotion {
                lines
            } else {
                lines.phaseAnimator([false, true]) { content, dim in
                    content.opacity(dim ? 0.55 : 1)
                } animation: { _ in .easeInOut(duration: 0.9) }
            }
        }
    }
}

private struct SummaryContent: View {
    let summary: CallSummary

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if !summary.overview.isEmpty {
                Text(summary.overview)
                    .font(.system(size: 15))
                    .lineSpacing(3)
                    .foregroundStyle(Tacit.ink)
                    .textSelection(.enabled)
            }
            if !summary.actionItems.isEmpty {
                NotesSection(title: "Action items") {
                    ForEach(Array(summary.actionItems.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .strokeBorder(Tacit.ink3, lineWidth: 1.2)
                                .frame(width: 12, height: 12)
                                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1.5 }
                            (Text(item.owner).fontWeight(.semibold) + Text("  \(item.task)")
                             + Text(item.due.map { "  · \($0)" } ?? "").foregroundStyle(Tacit.ink2))
                                .font(Tacit.reading)
                                .foregroundStyle(Tacit.ink)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            bullets("Next steps", summary.nextSteps)
            bullets("Key moments", summary.keyMoments)
            bullets("Decisions", summary.decisions)
            bullets("Concerns", summary.concerns)
            ForEach(Array(summary.sections.enumerated()), id: \.offset) { _, section in
                bullets(section.title, section.items)
            }
        }
    }

    @ViewBuilder
    private func bullets(_ title: String, _ items: [String]) -> some View {
        if !items.isEmpty {
            NotesSection(title: title) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Circle().fill(Tacit.ink3).frame(width: 4, height: 4)
                            .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                        Text(item).font(Tacit.reading).foregroundStyle(Tacit.ink).textSelection(.enabled)
                    }
                }
            }
        }
    }
}

private struct FollowUpEmailBox: View {
    @Environment(AppModel.self) private var model
    let record: CallRecord
    @State private var copied = false

    private var history: CallHistory { model.history }

    var body: some View {
        NotesSection(title: "Follow-up email") {
            if history.writingEmail.contains(record.id) {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Writing the email…").font(Tacit.body).foregroundStyle(Tacit.ink2)
                }
            } else if let email = record.followUpEmail {
                TextEditor(text: Binding(get: { email }, set: { history.editEmail($0, for: record.id) }))
                    .font(Tacit.reading)
                    .foregroundStyle(Tacit.ink)
                    .scrollContentBackground(.hidden)
                    .padding(10)
                    .frame(minHeight: 240)
                    .background(Tacit.field, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                HStack(spacing: 8) {
                    Button("Open in Mail", systemImage: "paperplane.fill") {
                        if let url = PostCallPrompts.mailtoURL(for: email) { NSWorkspace.shared.open(url) }
                    }
                    .buttonStyle(.tacitPrimaryCompact)
                    Button(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(email, forType: .string)
                        copied = true
                        Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                    }
                    .buttonStyle(.tacitSecondary)
                    Spacer()
                    if model.userName.isEmpty {
                        Text("Add your name in Settings → General to sign emails.")
                            .font(Tacit.meta).foregroundStyle(Tacit.ink3)
                    }
                }
            }
        }
    }
}

struct NotesSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            CardSectionTitle(text: title)
            content
        }
    }
}

/// Wrapping row of chips.
struct FlowRow<Item: Hashable, ItemView: View>: View {
    let items: [Item]
    let itemView: (Item) -> ItemView

    init(_ items: [Item], @ViewBuilder itemView: @escaping (Item) -> ItemView) {
        self.items = items
        self.itemView = itemView
    }

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items, id: \.self) { itemView($0) }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, width: proposal.width ?? .infinity)
        return CGSize(width: rows.map(\.width).max() ?? 0, height: rows.reduce(0) { $0 + $1.height } + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let extra = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            if rows[rows.count - 1].width + extra > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            let added = rows[rows.count - 1].indices.isEmpty ? size.width : size.width + spacing
            rows[rows.count - 1].indices.append(index)
            rows[rows.count - 1].width += added
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
        }
        return rows
    }
}
