import TacitCore
@testable import TacitEngine
import Foundation
import Synchronization
import Testing

/// Streams scripted responses in small chunks, one response per request.
final class ScriptedLLM: LLMClient {
    private let responses: Mutex<[String]>
    let requests = Mutex<[LLMRequest]>([])
    let failWith: LLMError?

    init(_ responses: [String], failWith: LLMError? = nil) {
        self.responses = Mutex(responses)
        self.failWith = failWith
    }

    func stream(_ request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error> {
        requests.withLock { $0.append(request) }
        let next = responses.withLock { $0.isEmpty ? "" : $0.removeFirst() }
        let failure = failWith
        return AsyncThrowingStream { continuation in
            Task {
                if let failure { continuation.finish(throwing: failure); return }
                var index = next.startIndex
                while index < next.endIndex {
                    let end = next.index(index, offsetBy: 7, limitedBy: next.endIndex) ?? next.endIndex
                    continuation.yield(.text(String(next[index..<end])))
                    index = end
                    await Task.yield()
                }
                continuation.yield(.usage(LLMUsage(inputTokens: 100, outputTokens: 20)))
                continuation.finish()
            }
        }
    }
}

/// Clock the tests can move forward.
final class TestClock: Sendable {
    private let time = Mutex(Date(timeIntervalSince1970: 1_000_000))
    var now: Date { time.withLock { $0 } }
    func advance(_ seconds: TimeInterval) { time.withLock { $0 += seconds } }
}

@MainActor
@Suite("Advice engine")
struct AdviceEngineTests {
    let config = CallTypeConfig(
        id: "sales", name: "Sales", description: "", goal: "Next step.",
        stages: [.init(name: "Rapport", cover: "", doneWhen: ""), .init(name: "Budget", cover: "", doneWhen: "")],
        triggers: [.init(id: "budget", label: "Budget question", when: "", respond: "", cues: ["cost"])]
    )

    static let card = #"{"skip": false, "label": "Budget question", "quoted_line": "What does it cost?", "suggestion": "What range did you have in mind for this?", "highlight_span": "range did you have", "stage_update": ["Rapport"]}"#
    static let otherCard = #"{"skip": false, "label": "Decision", "quoted_line": "", "suggestion": "Who else is involved in signing this off?", "highlight_span": "Who else", "stage_update": []}"#

    func line(_ text: String, at ms: Int = 10_000) -> Utterance {
        Utterance(speaker: .them, text: text, startMs: ms - 1000, endMs: ms)
    }

    func run(_ engine: AdviceEngine, until done: ([AdviceUpdate]) -> Bool, _ act: () -> Void) async -> [AdviceUpdate] {
        var updates: [AdviceUpdate] = []
        engine.onUpdate = { updates.append($0) }
        act()
        for _ in 0..<500 where !done(updates) { await Task.yield() }
        return updates
    }

    static func isTerminal(_ update: AdviceUpdate) -> Bool {
        switch update {
        case .complete, .skipped, .duplicate, .failed: true
        default: false
        }
    }

    @Test func automaticCardStreamsThenCompletesAndUpdatesStages() async throws {
        let engine = AdviceEngine(config: config, llm: ScriptedLLM([Self.card]))
        let utterance = line("What does it cost?")
        let updates = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(utterance, transcript: [utterance])
        }

        guard case .thinking(_, .automatic) = updates.first else { Issue.record("expected thinking first"); return }
        let partials = updates.compactMap { if case .partial(let c) = $0 { c.suggestion } else { nil } }
        #expect(partials.count > 1)
        #expect(partials.last == "What range did you have in mind for this?")
        #expect(updates.contains(.progress(engine.progress)))
        #expect(engine.progress.completed == [0])

        let card = try #require(updates.compactMap { if case .complete(let c) = $0 { c } else { nil } }.first)
        #expect(card.label == "Budget question")
        #expect(card.highlight == "range did you have")
        #expect(engine.firstTextLatenciesMs.count == 1)
        #expect(engine.usage.inputTokens == 100)
    }

    @Test func skipIsSilent() async {
        let engine = AdviceEngine(config: config, llm: ScriptedLLM([#"{"skip": true, "stage_update": []}"#]))
        let utterance = line("How much would that cost us?")
        let updates = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(utterance, transcript: [utterance])
        }
        #expect(updates.count == 1)
        guard case .skipped = updates.first else { Issue.record("expected skipped"); return }
    }

    @Test func gateFiltersSmallTalkWithoutCallingModel() async {
        let llm = ScriptedLLM([Self.card])
        let engine = AdviceEngine(config: config, llm: llm)
        engine.utteranceFinalised(line("Yeah sounds good."), transcript: [])
        await Task.yield()
        #expect(llm.requests.withLock { $0.isEmpty })
    }

    @Test func throttleBlocksSecondAutomaticButNotAssist() async {
        let clock = TestClock()
        let llm = ScriptedLLM([Self.card, Self.otherCard, Self.otherCard])
        let engine = AdviceEngine(config: config, llm: llm, clock: { clock.now })

        let first = line("What does it cost?")
        _ = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(first, transcript: [first])
        }
        clock.advance(4)
        engine.utteranceFinalised(line("And the cost of support after?"), transcript: [])
        await Task.yield()
        #expect(llm.requests.withLock { $0.count } == 1)

        let updates = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.assist(transcript: [first])
        }
        guard case .thinking(_, .assist) = updates.first else { Issue.record("assist should show dots at once"); return }
        #expect(updates.contains { if case .complete = $0 { true } else { false } })
        #expect(llm.requests.withLock { $0.count } == 2)
    }

    @Test func duplicateAutomaticAdviceIsDropped() async {
        let clock = TestClock()
        let engine = AdviceEngine(config: config, llm: ScriptedLLM([Self.card, Self.card]), clock: { clock.now })
        let first = line("What does it cost?")
        _ = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(first, transcript: [first])
        }
        clock.advance(20)
        let again = line("Roughly what would the cost be?")
        let updates = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(again, transcript: [first, again])
        }
        #expect(updates.contains { if case .duplicate = $0 { true } else { false } })
        #expect(engine.cards.count == 1)
    }

    @Test func assistFailureIsShownButAutomaticFailureIsQuiet() async {
        let engine = AdviceEngine(config: config, llm: ScriptedLLM([], failWith: .http(status: 401, message: "bad key")))
        let assist = await run(engine, until: { $0.contains(where: Self.isTerminal) }) { engine.assist(transcript: []) }
        #expect(assist.contains { if case .failed(_, let message) = $0 { message.contains("API key") } else { false } })

        let utterance = line("What does it cost?")
        let automatic = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.utteranceFinalised(utterance, transcript: [utterance])
        }
        #expect(automatic.count == 1)
        guard case .skipped = automatic.first else { Issue.record("expected quiet skip"); return }
    }

    @Test func typedQuestionQuotesTheQuestionAndSendsJSONRequest() async throws {
        let llm = ScriptedLLM([#"{"skip": false, "label": "Your question", "quoted_line": "", "suggestion": "Yes, Dentally has an API for bookings.", "highlight_span": "Dentally has an API", "stage_update": []}"#])
        let engine = AdviceEngine(config: config, llm: llm)
        let updates = await run(engine, until: { $0.contains(where: Self.isTerminal) }) {
            engine.ask("Does Dentally have an API?", transcript: [])
        }
        let card = try #require(updates.compactMap { if case .complete(let c) = $0 { c } else { nil } }.first)
        #expect(card.quotedLine == "Does Dentally have an API?")
        #expect(card.origin == .question)
        let request = try #require(llm.requests.withLock { $0.first })
        #expect(request.jsonOutput)
        #expect(request.tier == .fast)
    }

    @Test func manualStageToggleReportsProgress() {
        let engine = AdviceEngine(config: config, llm: ScriptedLLM([]))
        var updates: [AdviceUpdate] = []
        engine.onUpdate = { updates.append($0) }
        engine.toggleStage(1)
        #expect(updates == [.progress(engine.progress)])
        #expect(engine.progress.completed == [1])
    }
}
