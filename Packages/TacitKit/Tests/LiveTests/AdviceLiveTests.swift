import TacitCore
import TacitEngine
import TacitProviders
import Foundation
import Testing

/// Replays each bundled sample call through the advice engine against real DeepSeek and prints
/// every card with its time to first text. Uses the Keychain key. Costs a fraction of a cent.
///
///     TACIT_LIVE_TESTS=1 swift test --filter AdviceLiveTests
@MainActor
@Suite("Advice live", .enabled(if: ProcessInfo.processInfo.environment["TACIT_LIVE_TESTS"] == "1"))
struct AdviceLiveTests {
    static let speed = 2.0

    @Test(.timeLimit(.minutes(5)))
    func samplesProduceTimelyAdvice() async throws {
        let key = try #require(try KeychainSecretStore().read(.deepSeek), "Save a DeepSeek key in Settings first.")
        let llm = DeepSeekClient(apiKey: key)
        var allLatencies: [Int] = []
        var failures: [String] = []

        for config in try BundledContent.callTypes() {
            let fixture = try #require(try BundledContent.fixture(forCallType: config.id))
            let engine = AdviceEngine(config: config, llm: llm, throttle: AdviceThrottle(minimumGap: 9 / Self.speed))
            var pending = 0
            engine.onUpdate = { update in
                switch update {
                case .complete(let card):
                    print("  ✦ [\(card.label)] \(card.suggestion)  ⟨\(card.highlight ?? "-")⟩")
                case .failed(_, let message):
                    failures.append("\(config.id): \(message)")
                case .progress(let progress):
                    print("  ▸ stages \(progress.counter): \(progress.completed.sorted().map { config.stages[$0].name })")
                default:
                    break
                }
                switch update {
                case .complete, .skipped, .duplicate, .failed: pending -= 1
                case .thinking: break
                default: break
                }
            }

            print("\n=== \(config.name) (\(fixture.utterances.count) lines, \(Int(Self.speed))x speed)")
            var transcript: [Utterance] = []
            for await utterance in TranscriptReplayer(fixture: fixture, speed: Self.speed).play() {
                transcript.append(utterance)
                print("\(utterance.speaker == .me ? "Me  " : "Them"): \(utterance.text)")
                engine.utteranceFinalised(utterance, transcript: transcript)
            }
            try await Task.sleep(for: .seconds(4))

            print("  -- Assist pressed")
            engine.assist(transcript: transcript)
            try await Task.sleep(for: .seconds(5))

            print("  -- cards: \(engine.cards.count), first-text ms: \(engine.firstTextLatenciesMs), tokens in/out: \(engine.usage.inputTokens)/\(engine.usage.outputTokens) (cached \(engine.usage.cachedInputTokens))")
            #expect(engine.cards.count >= 2, "\(config.id) should produce at least two cards")
            allLatencies += engine.firstTextLatenciesMs
            _ = pending
        }

        #expect(failures.isEmpty, "\(failures)")
        let sorted = allLatencies.sorted()
        let median = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
        let p90 = sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, sorted.count * 9 / 10)]
        print("\nRequest → first suggestion text: median \(median) ms, p90 \(p90) ms over \(sorted.count) cards")
        #expect(median < 1500, "median first-text latency \(median) ms")
    }
}
