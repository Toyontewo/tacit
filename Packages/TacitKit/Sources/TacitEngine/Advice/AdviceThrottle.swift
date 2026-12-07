import Foundation

/// Keeps automatic advice from getting noisy: a minimum gap between cards, and no
/// near-repeats of recent suggestions. Manual requests (⌘↩, typed questions) bypass the gap.
public struct AdviceThrottle: Sendable {
    public var minimumGap: TimeInterval
    public var similarityThreshold: Double
    public var memory: Int

    public private(set) var lastShownAt: Date?
    public private(set) var recent: [String] = []

    public init(minimumGap: TimeInterval = 9, similarityThreshold: Double = 0.6, memory: Int = 8) {
        self.minimumGap = minimumGap
        self.similarityThreshold = similarityThreshold
        self.memory = memory
    }

    public func allowsAutomatic(at now: Date) -> Bool {
        guard let lastShownAt else { return true }
        return now.timeIntervalSince(lastShownAt) >= minimumGap
    }

    public func isDuplicate(_ suggestion: String) -> Bool {
        let words = Self.words(suggestion)
        guard !words.isEmpty else { return false }
        return recent.contains { Self.jaccard(words, Self.words($0)) >= similarityThreshold }
    }

    public mutating func recordShown(_ suggestion: String, at now: Date) {
        lastShownAt = now
        recent.append(suggestion)
        if recent.count > memory { recent.removeFirst(recent.count - memory) }
    }

    public mutating func reset() {
        lastShownAt = nil
        recent = []
    }

    static func words(_ text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init).filter { $0.count > 2 })
    }

    static func jaccard(_ a: Set<String>, _ b: Set<String>) -> Double {
        let union = a.union(b).count
        return union == 0 ? 0 : Double(a.intersection(b).count) / Double(union)
    }
}
