import TacitCore
import TacitEngine
import Foundation
import Observation

/// State shown by the overlay: the current card, the call plan progress and the ask box.
@MainActor
@Observable
final class OverlayModel {
    enum CardPhase: Equatable {
        /// Waiting for the first words (typing dots).
        case thinking
        /// Suggestion text arriving.
        case streaming
        case complete
    }

    enum ShareCheck: Equatable {
        case notRun
        case running
        case hidden(Date)
        case visible(Date)
        case inconclusive(String)
        case needsPermission

        var isVisible: Bool { if case .visible = self { true } else { false } }
        var isConfirmedHidden: Bool { if case .hidden = self { true } else { false } }

        var summary: String {
            switch self {
            case .notRun: "Not checked yet"
            case .running: "Checking…"
            case .hidden(let date): "Hidden from screen sharing (checked \(date.formatted(date: .omitted, time: .shortened)))"
            case .visible(let date): "VISIBLE in screen sharing (checked \(date.formatted(date: .omitted, time: .shortened)))"
            case .inconclusive(let reason): "Couldn't confirm: \(reason)"
            case .needsPermission: "Needs Screen Recording permission to check"
            }
        }
    }

    var isShown = false
    var showsProgress = true
    var card: AdviceCard?
    var cardPhase: CardPhase = .complete
    /// The card is an error message rather than advice.
    var cardIsError = false
    var cardCollapsed = false
    var cardHovered = false {
        didSet { cardHovered ? pauseDismissal() : scheduleDismissal(after: 3) }
    }

    var askText = ""
    var focusAskRequest = 0
    var progress = StageProgress(stages: [])
    var startedAt: Date?
    var shareCheck: ShareCheck = .notRun
    var showsShareBadge = true
    /// Shown in the pill during simulation, e.g. "Simulation".
    var modeBadge: String?

    struct ConnectionBadge: Equatable {
        let text: String
        let detail: String
        let isError: Bool
    }
    /// Transcription trouble or offline, shown on the pill during a live call.
    var connection: ConnectionBadge?

    /// Set by the controller: what the pill buttons do.
    @ObservationIgnored var onStop: () -> Void = {}
    @ObservationIgnored var onAssist: () -> Void = {}
    @ObservationIgnored var onAsk: (String) -> Void = { _ in }
    @ObservationIgnored var onToggleStage: (Int) -> Void = { _ in }
    @ObservationIgnored var onMenuAction: (OverlayMenuAction) -> Void = { _ in }

    @ObservationIgnored private var previewTask: Task<Void, Never>?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?

    var visibleSuggestion: String {
        cardPhase == .thinking ? "" : card?.suggestion ?? ""
    }

    // MARK: - Engine updates

    func apply(_ update: AdviceUpdate) {
        switch update {
        case .thinking(let id, let origin):
            previewTask?.cancel()
            dismissTask?.cancel()
            cardIsError = false
            cardCollapsed = false
            card = AdviceCard(id: id, label: Self.thinkingLabel(origin), suggestion: "", origin: origin)
            cardPhase = .thinking

        case .partial(let partial):
            guard card?.id == partial.id else { return }
            card = partial
            cardPhase = .streaming

        case .complete(let final):
            guard card?.id == final.id || card == nil || cardPhase == .complete else { return }
            card = final
            cardIsError = false
            cardPhase = .complete
            scheduleDismissal(after: final.displaySeconds)

        case .skipped(let id), .duplicate(let id):
            if card?.id == id, cardPhase != .complete { dismissCard() }

        case .failed(let id, let message):
            guard card == nil || card?.id == id || cardPhase == .complete else { return }
            card = AdviceCard(id: id, label: "Couldn't get advice", suggestion: message, origin: .assist)
            cardIsError = true
            cardPhase = .complete
            scheduleDismissal(after: 6)

        case .progress(let progress):
            self.progress = progress
        }
    }

    private static func thinkingLabel(_ origin: AdviceCard.Origin) -> String {
        switch origin {
        case .automatic: "Thinking…"
        case .assist: "Looking at the conversation…"
        case .question: "Answering…"
        case .preview: "Preview"
        }
    }

    // MARK: - Preview

    /// Shows a sample card with a simulated stream, for previewing the overlay without a call.
    func present(_ card: AdviceCard, thinkingFor thinking: Duration = .milliseconds(700)) {
        previewTask?.cancel()
        apply(.thinking(id: card.id, origin: card.origin))
        self.card?.label = card.label
        self.card?.quotedLine = card.quotedLine

        previewTask = Task { [weak self] in
            try? await Task.sleep(for: thinking)
            let text = card.suggestion
            var index = text.startIndex
            while index < text.endIndex {
                guard !Task.isCancelled else { return }
                index = text[index...].firstIndex(where: \.isWhitespace).map { text.index(after: $0) } ?? text.endIndex
                var partial = card
                partial.suggestion = String(text[..<index])
                self?.apply(.partial(partial))
                try? await Task.sleep(for: .milliseconds(45))
            }
            self?.apply(.complete(card))
        }
    }

    // MARK: - User actions

    func dismissCard() {
        previewTask?.cancel()
        dismissTask?.cancel()
        card = nil
        cardIsError = false
        cardPhase = .complete
    }

    func toggleCollapsed() {
        cardCollapsed.toggle()
        if cardCollapsed { dismissTask?.cancel() } else { scheduleDismissal(after: 6) }
    }

    func submitAsk() {
        let text = askText.trimmingCharacters(in: .whitespacesAndNewlines)
        askText = ""
        text.isEmpty ? onAssist() : onAsk(text)
    }

    func reset(stages: [String]) {
        dismissCard()
        askText = ""
        progress = StageProgress(stages: stages)
        startedAt = .now
    }

    private func pauseDismissal() {
        dismissTask?.cancel()
    }

    private func scheduleDismissal(after seconds: Double) {
        dismissTask?.cancel()
        guard card != nil, cardPhase == .complete, !cardCollapsed, !cardHovered else { return }
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismissCard()
        }
    }
}

enum OverlayMenuAction {
    case openMain, openTranscript, openSettings, hideOverlay, runShareCheck
}
