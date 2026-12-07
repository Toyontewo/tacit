import TacitCore
import Foundation
import OSLog

/// What the overlay should show as a request progresses.
public enum AdviceUpdate: Equatable, Sendable {
    /// A card is coming: show typing dots.
    case thinking(id: UUID, origin: AdviceCard.Origin)
    /// Fields streamed in so far.
    case partial(AdviceCard)
    case complete(AdviceCard)
    /// The model decided this moment didn't need advice (automatic requests only).
    case skipped(id: UUID)
    /// Dropped as a near-repeat of recent advice.
    case duplicate(id: UUID)
    case failed(id: UUID, message: String)
    /// The call plan progress changed.
    case progress(StageProgress)
}

/// Turns transcript lines and user requests into streamed advice cards.
///
/// Flow per finalised line from them: local gate → throttle → one fast-model call that either
/// skips or streams a card. ⌘↩ and typed questions skip the gate and throttle and cancel any
/// automatic request in flight.
@MainActor
public final class AdviceEngine {
    public private(set) var config: CallTypeConfig
    public private(set) var progress: StageProgress
    public var brief: String?
    public var automaticEnabled = true
    /// Supplies knowledge-base notes for a request (phase 5). Empty by default.
    public var knowledgeProvider: (@MainActor (AdviceRequestKind, [Utterance]) async -> [String])?
    public var onUpdate: (AdviceUpdate) -> Void = { _ in }

    /// Milliseconds from request start to the first suggestion text, newest last.
    public private(set) var firstTextLatenciesMs: [Int] = []
    public private(set) var usage = LLMUsage(inputTokens: 0, outputTokens: 0)
    public private(set) var cards: [AdviceCard] = []

    private let llm: any LLMClient
    private var gate = TriggerGate()
    private var throttle: AdviceThrottle
    private let prompts = PromptBuilder()
    private var inFlight: (id: UUID, kind: AdviceRequestKind, task: Task<Void, Never>)?
    private let clock: @Sendable () -> Date
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "advice")

    public init(
        config: CallTypeConfig, llm: any LLMClient, throttle: AdviceThrottle = AdviceThrottle(),
        clock: @escaping @Sendable () -> Date = { .now }
    ) {
        self.config = config
        self.llm = llm
        self.throttle = throttle
        self.clock = clock
        progress = StageProgress(stages: config.stageNames)
    }

    // MARK: - Inputs

    /// Call for every finalised utterance. `transcript` is the full transcript including it.
    public func utteranceFinalised(_ utterance: Utterance, transcript: [Utterance]) {
        guard automaticEnabled else { return }
        let decision = gate.evaluate(utterance, triggers: config.triggers)
        guard decision.shouldAsk else { return }
        if inFlight != nil { return }  // one at a time; the next line will get its turn
        guard throttle.allowsAutomatic(at: clock()) else { return }
        start(.automatic(utterance, matchedTriggers: decision.matchedTriggers), transcript: transcript)
    }

    public func assist(transcript: [Utterance]) {
        start(.assist, transcript: transcript)
    }

    public func ask(_ question: String, transcript: [Utterance]) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        trimmed.isEmpty ? assist(transcript: transcript) : start(.question(trimmed), transcript: transcript)
    }

    /// Manual override from the progress rail.
    public func toggleStage(_ index: Int) {
        progress.toggle(index)
        onUpdate(.progress(progress))
    }

    public func cancel() {
        inFlight?.task.cancel()
        inFlight = nil
    }

    public var medianFirstTextMs: Int? {
        guard !firstTextLatenciesMs.isEmpty else { return nil }
        return firstTextLatenciesMs.sorted()[firstTextLatenciesMs.count / 2]
    }

    // MARK: - Request

    private func start(_ kind: AdviceRequestKind, transcript: [Utterance]) {
        if let current = inFlight {
            current.task.cancel()
            onUpdate(.skipped(id: current.id))
        }
        let id = UUID()
        let origin = kind.origin
        if origin != .automatic { onUpdate(.thinking(id: id, origin: origin)) }

        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(kind, id: id, transcript: transcript)
        }
        inFlight = (id, kind, task)
    }

    private func run(_ kind: AdviceRequestKind, id: UUID, transcript: [Utterance]) async {
        let startedAt = clock()
        let knowledge = await knowledgeProvider?(kind, transcript) ?? []
        let context = AdviceContext(
            config: config, progress: progress, transcript: transcript,
            previousSuggestions: throttle.recent, brief: brief, knowledge: knowledge
        )
        let request = LLMRequest(
            messages: prompts.messages(for: kind, context: context),
            tier: .fast, jsonOutput: true, maxTokens: 300, temperature: 0.3
        )

        var raw = ""
        var announced = kind.origin != .automatic
        var sawText = false
        do {
            for try await event in llm.stream(request) {
                guard !Task.isCancelled else { return }
                switch event {
                case .usage(let u):
                    usage += u
                case .text(let chunk):
                    raw += chunk
                    if PartialJSONReader.bool("skip", in: raw) == true { continue }
                    guard let label = PartialJSONReader.string("label", in: raw), label.isComplete else { continue }
                    if !announced {
                        announced = true
                        onUpdate(.thinking(id: id, origin: kind.origin))
                    }
                    if let suggestion = PartialJSONReader.string("suggestion", in: raw), !suggestion.value.isEmpty {
                        if !sawText {
                            sawText = true
                            recordLatency(since: startedAt)
                        }
                        onUpdate(.partial(card(id: id, kind: kind, raw: raw, label: label.value, suggestion: suggestion.value)))
                    }
                }
            }
            guard !Task.isCancelled else { return }
            finish(kind, id: id, raw: raw)
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            log.error("Advice request failed: \(error.localizedDescription, privacy: .public)")
            if kind.origin == .automatic && !announced {
                // Quietly drop failed automatic checks; the next line will try again.
                onUpdate(.skipped(id: id))
            } else {
                onUpdate(.failed(id: id, message: FriendlyError.message(error)))
            }
            clearInFlight(id)
        }
    }

    private func finish(_ kind: AdviceRequestKind, id: UUID, raw: String) {
        defer { clearInFlight(id) }
        let output: AdviceOutput
        do {
            output = try AdviceOutput.parse(raw)
        } catch {
            log.error("Couldn't parse advice JSON: \(raw.prefix(300), privacy: .public)")
            if kind.origin == .automatic {
                onUpdate(.skipped(id: id))
            } else {
                onUpdate(.failed(id: id, message: "The model's answer couldn't be read. Try again."))
            }
            return
        }

        applyStages(output.stagesCovered)

        if output.skip {
            if kind.origin == .automatic {
                onUpdate(.skipped(id: id))
            } else {
                onUpdate(.failed(id: id, message: "No advice for this moment."))
            }
            return
        }
        if kind.origin == .automatic && throttle.isDuplicate(output.suggestion) {
            onUpdate(.duplicate(id: id))
            return
        }

        let card = AdviceCard(
            id: id, label: output.label, quotedLine: output.quotedLine ?? quotedLine(for: kind),
            suggestion: output.suggestion, highlight: output.highlightSpan, origin: kind.origin, createdAt: clock()
        )
        throttle.recordShown(card.suggestion, at: clock())
        cards.append(card)
        onUpdate(.complete(card))
    }

    private func applyStages(_ names: [String]) {
        var changed = false
        for name in names where progress.markCovered(named: name) { changed = true }
        if changed { onUpdate(.progress(progress)) }
    }

    private func card(id: UUID, kind: AdviceRequestKind, raw: String, label: String, suggestion: String) -> AdviceCard {
        let quote = PartialJSONReader.string("quoted_line", in: raw)?.value
        return AdviceCard(
            id: id, label: label, quotedLine: (quote?.isEmpty ?? true) ? quotedLine(for: kind) : quote,
            suggestion: suggestion, highlight: PartialJSONReader.string("highlight_span", in: raw)?.value,
            origin: kind.origin, createdAt: clock()
        )
    }

    /// Shown while the model's own quote hasn't arrived (it streams after the suggestion).
    private func quotedLine(for kind: AdviceRequestKind) -> String? {
        switch kind {
        case .question(let question): question
        case .automatic(let utterance, _): utterance.text
        case .assist: nil
        }
    }

    private func recordLatency(since start: Date) {
        firstTextLatenciesMs.append(Int(clock().timeIntervalSince(start) * 1000))
        if firstTextLatenciesMs.count > 100 { firstTextLatenciesMs.removeFirst() }
    }

    private func clearInFlight(_ id: UUID) {
        if inFlight?.id == id { inFlight = nil }
    }
}
