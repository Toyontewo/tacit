import TacitCore
import Foundation

/// Replays a saved transcript in real time (or faster), emitting each utterance when it
/// would have finalised. Drives simulation mode and engine tests without live audio.
public struct TranscriptReplayer: Sendable {
    public let fixture: TranscriptFixture
    /// 1 = real time, 2 = twice as fast.
    public var speed: Double
    /// Typical delay between the end of speech and the STT final, so timing feels live.
    public var finalDelayMs: Int

    public init(fixture: TranscriptFixture, speed: Double = 1, finalDelayMs: Int = 1100) {
        self.fixture = fixture
        self.speed = max(0.1, speed)
        self.finalDelayMs = finalDelayMs
    }

    /// Utterances in the order they would finalise, with when (ms from start) they arrive.
    public var schedule: [(atMs: Int, utterance: Utterance)] {
        fixture.utterances
            .map { (atMs: Int(Double($0.endMs + finalDelayMs) / speed), utterance: $0) }
            .sorted { $0.atMs < $1.atMs }
    }

    public var durationMs: Int { schedule.last?.atMs ?? 0 }

    public func play() -> AsyncStream<Utterance> {
        let schedule = schedule
        return AsyncStream { continuation in
            let task = Task {
                let clock = ContinuousClock()
                let start = clock.now
                for item in schedule {
                    do {
                        try await clock.sleep(until: start.advanced(by: .milliseconds(item.atMs)))
                    } catch {
                        break
                    }
                    continuation.yield(item.utterance)
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}
