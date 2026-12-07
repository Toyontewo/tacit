import TacitCore
import TacitHistory
import SwiftUI

/// Main-window page: past calls on the left, the selected call on the right.
struct CallsView: View {
    @Environment(AppModel.self) private var model

    private var history: CallHistory { model.history }

    var body: some View {
        if let reason = history.unavailableReason {
            TacitEmptyState(title: "Call history unavailable", systemImage: "exclamationmark.triangle", message: reason)
        } else if history.items.isEmpty {
            TacitEmptyState(
                title: "No calls yet",
                systemImage: "phone.bubble",
                message: "When a call ends it's saved here with notes, a follow-up email and the transcript. To try it now, use Simulate Call in the menu bar."
            )
        } else {
            HStack(spacing: 0) {
                CallList(history: history)
                    .frame(width: 300)
                Rectangle().fill(Tacit.rule).frame(width: 1)
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onAppear {
                if history.selectedID == nil { history.selectedID = history.items.first?.id }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let record = history.selected {
            CallDetailView(record: record).id(record.id)
        } else {
            TacitEmptyState(title: "Pick a call", systemImage: "phone.bubble")
        }
    }
}

/// The call list: every row carries the same furniture (title, who, when, how long);
/// the selected call lifts onto a card. Up and down arrows move the selection.
private struct CallList: View {
    let history: CallHistory
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Calls").font(Tacit.pageTitle).foregroundStyle(Tacit.ink)
                Spacer()
                Text("\(history.items.count)")
                    .font(Tacit.meta.monospacedDigit())
                    .foregroundStyle(Tacit.ink3)
            }
            .padding(.horizontal, 20)
            .padding(.top, 40)
            .padding(.bottom, 12)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(history.items) { item in
                            CallRow(
                                item: item,
                                isSelected: history.selectedID == item.id,
                                isSummarizing: history.summarizing.contains(item.id)
                            ) {
                                history.selectedID = item.id
                                focused = true
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 14)
                }
                .scrollIndicators(.automatic)
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(.upArrow) { move(-1, proxy: proxy) }
                .onKeyPress(.downArrow) { move(1, proxy: proxy) }
            }
        }
    }

    private func move(_ step: Int, proxy: ScrollViewProxy) -> KeyPress.Result {
        let ids = history.items.map(\.id)
        guard !ids.isEmpty else { return .ignored }
        let current = history.selectedID.flatMap { ids.firstIndex(of: $0) } ?? -1
        let next = min(max(current + step, 0), ids.count - 1)
        history.selectedID = ids[next]
        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(ids[next]) }
        return .handled
    }
}

private struct CallRow: View {
    let item: CallListItem
    let isSelected: Bool
    let isSummarizing: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(item.title)
                        .font(Tacit.rowTitle)
                        .foregroundStyle(Tacit.ink)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Spacer(minLength: 4)
                    if isSummarizing {
                        ProgressView().controlSize(.mini)
                    } else if item.notesState == .failed {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(Tacit.danger)
                            .help("Notes failed")
                    }
                }
                if let who {
                    Text(who).font(Tacit.body).foregroundStyle(Tacit.ink2).lineLimit(1)
                }
                HStack(spacing: 6) {
                    Text("\(item.startedAt.formatted(.dateTime.day().month(.abbreviated))) · \(CallFormat.duration(item.durationMs)) · \(item.callTypeName)")
                        .lineLimit(1)
                        .help(item.startedAt.formatted(date: .complete, time: .shortened))
                    if item.isSimulated { SimulatedTag() }
                }
                .font(Tacit.meta)
                .foregroundStyle(Tacit.ink3)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Tacit.card)
                        .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
                        .shadow(color: .black.opacity(0.04), radius: 1, y: 1)
                } else if hovering {
                    RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Tacit.ink.opacity(0.04))
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var who: String? {
        let parts = [item.contact, item.company].compactMap { $0?.isEmpty == false ? $0 : nil }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

struct SimulatedTag: View {
    var body: some View {
        TagChip(text: "Simulated")
    }
}

enum CallFormat {
    static func duration(_ ms: Int) -> String {
        let minutes = ms / 60_000
        if minutes < 1 { return "<1 min" }
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60)) min"
    }

    static func clock(_ ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        if seconds >= 3600 { return String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}

/// The per-call cost meter: DeepSeek tokens plus AssemblyAI streaming time.
enum CostFormat {
    static func usd(_ value: Double) -> String {
        if value > 0, value < 0.001 { return "<$0.001" }
        // Most calls cost well under a cent of tokens, so show a third decimal down there.
        // Fixed "$" rather than the locale's "US$": the bill is in US dollars either way.
        return String(format: value < 0.01 ? "$%.3f" : "$%.2f", value)
    }

    static func tokens(_ count: Int) -> String {
        count >= 1000 ? String(format: "%.1fk", Double(count) / 1000) : "\(count)"
    }

    /// "≈ $0.03" for the header; calls from before the meter only have tokens.
    static func summary(_ usage: TokenUsage) -> String {
        if usage.totalCostUSD > 0 { return "≈ \(usd(usage.totalCostUSD))" }
        return "\(tokens(usage.totalTokens)) tokens"
    }

    static func breakdown(_ usage: TokenUsage) -> String {
        var lines: [String] = []
        let minutes = usage.sttSeconds / 60
        if usage.sttSeconds > 0 {
            lines.append("Speech-to-text: \(String(format: "%.1f", minutes)) min across both sides, \(usd(usage.sttCostUSD))")
        }
        var tokenLine = "DeepSeek: \(tokens(usage.inputTokens)) in (\(tokens(usage.cachedInputTokens)) cached), \(tokens(usage.outputTokens)) out"
        if usage.llmCostUSD > 0 { tokenLine += ", \(usd(usage.llmCostUSD))" }
        lines.append(tokenLine)
        lines.append("Estimated from list prices. Includes notes, email and questions after the call.")
        return lines.joined(separator: "\n")
    }
}
