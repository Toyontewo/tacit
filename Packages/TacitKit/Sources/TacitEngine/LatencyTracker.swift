import TacitCore
import Foundation

public struct LatencyStats: Equatable, Sendable {
    public var medianMs: Int
    public var p90Ms: Int
    public var count: Int
}

/// Tracks speech-to-text delay: how long after a word is spoken its text arrives.
public struct LatencyTracker: Sendable {
    public enum Kind: Sendable { case partial, final }

    private struct Key: Hashable { let speaker: Speaker; let kind: Kind }
    private var samples: [Key: [Int]] = [:]
    private let capacity: Int

    public init(capacity: Int = 200) {
        self.capacity = capacity
    }

    /// Delay between when the last word was captured and when its text arrived.
    /// Includes our chunk buffering and network time, which the user also feels.
    public static func latencyMs(spokenAt: Date, receivedAt: Date) -> Int {
        Int((receivedAt.timeIntervalSince(spokenAt) * 1000).rounded())
    }

    public mutating func record(_ ms: Int, speaker: Speaker, kind: Kind) {
        // Negative values mean clock skew at stream start; they'd only distort the stats.
        guard ms >= 0 else { return }
        let key = Key(speaker: speaker, kind: kind)
        samples[key, default: []].append(ms)
        if samples[key]!.count > capacity { samples[key]!.removeFirst() }
    }

    public func stats(speaker: Speaker, kind: Kind) -> LatencyStats? {
        guard let values = samples[Key(speaker: speaker, kind: kind)], !values.isEmpty else { return nil }
        let sorted = values.sorted()
        return LatencyStats(
            medianMs: sorted[sorted.count / 2],
            p90Ms: sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.9))],
            count: sorted.count
        )
    }

    public mutating func reset() {
        samples = [:]
    }
}
