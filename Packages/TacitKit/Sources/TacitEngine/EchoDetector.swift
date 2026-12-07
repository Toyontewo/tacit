import TacitCore
import Foundation

/// Flags `me` utterances that are really the other side leaking from the speakers into the mic.
/// Echo cancellation catches most of this; this is the safety net when it doesn't.
public struct EchoDetector: Sendable {
    /// Max gap between the two utterances' start times to compare them.
    public var windowMs: Int = 4_000
    /// Share of words in common (Jaccard) above which `me` counts as echo.
    public var threshold: Double = 0.6
    /// Shorter utterances ("yeah", "okay") are too common to judge.
    public var minimumWords: Int = 3

    public init() {}

    /// Re-checks the utterance at `index` against the opposite speaker's nearby lines.
    public func markEchoes(in utterances: inout [Utterance], around index: Int) {
        let target = utterances[index]
        for i in utterances.indices where i != index {
            let other = utterances[i]
            guard other.speaker != target.speaker,
                  abs(other.startMs - target.startMs) <= windowMs,
                  isSimilar(other.text, target.text)
            else { continue }

            let meIndex = target.speaker == .me ? index : i
            utterances[meIndex].isLikelyEcho = true
        }
    }

    public func isSimilar(_ a: String, _ b: String) -> Bool {
        let wordsA = Self.words(a), wordsB = Self.words(b)
        guard wordsA.count >= minimumWords, wordsB.count >= minimumWords else { return false }
        let overlap = Double(wordsA.intersection(wordsB).count)
        return overlap / Double(wordsA.union(wordsB).count) >= threshold
    }

    static func words(_ text: String) -> Set<String> {
        Set(
            text.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        )
    }
}
