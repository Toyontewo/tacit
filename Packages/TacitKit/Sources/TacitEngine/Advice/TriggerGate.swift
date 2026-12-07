import TacitCore
import Foundation

/// Cheap local check on each finalised line, so the model is only asked about lines that
/// could deserve advice. Errs on the side of asking: the model can still answer "skip".
public struct TriggerGate: Sendable {
    public struct Decision: Equatable, Sendable {
        public var shouldAsk: Bool
        /// Ids of triggers whose cue phrases appear in the line.
        public var matchedTriggers: [String]
        public var reason: String
    }

    public var minimumWords = 4
    /// Lines this long are worth a look even without a cue or question.
    public var substantialWords = 14

    public init() {}

    public func evaluate(_ utterance: Utterance, triggers: [CallTypeConfig.Trigger]) -> Decision {
        guard utterance.speaker == .them else {
            return Decision(shouldAsk: false, matchedTriggers: [], reason: "own line")
        }
        guard !utterance.isLikelyEcho else {
            return Decision(shouldAsk: false, matchedTriggers: [], reason: "echo")
        }

        let text = utterance.text.lowercased()
        let words = text.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" })
        let matched = triggers.filter { trigger in
            trigger.cues.contains { cue in
                let cue = cue.lowercased().trimmingCharacters(in: .whitespaces)
                return !cue.isEmpty && Self.contains(phrase: cue, in: text)
            }
        }.map(\.id)

        if !matched.isEmpty {
            return Decision(shouldAsk: true, matchedTriggers: matched, reason: "cue")
        }
        guard words.count >= minimumWords else {
            return Decision(shouldAsk: false, matchedTriggers: [], reason: "too short")
        }
        if text.contains("?") || Self.startsLikeQuestion(words) {
            return Decision(shouldAsk: true, matchedTriggers: [], reason: "question")
        }
        if words.count >= substantialWords {
            return Decision(shouldAsk: true, matchedTriggers: [], reason: "substantial")
        }
        return Decision(shouldAsk: false, matchedTriggers: [], reason: "small talk")
    }

    /// Whole-word phrase match, so "cost" doesn't fire on "costume".
    static func contains(phrase: String, in text: String) -> Bool {
        var searchRange = text.startIndex..<text.endIndex
        while let range = text.range(of: phrase, range: searchRange) {
            let beforeOK = range.lowerBound == text.startIndex || !text[text.index(before: range.lowerBound)].isLetter
            let afterOK = range.upperBound == text.endIndex || !text[range.upperBound].isLetter
            if beforeOK && afterOK { return true }
            searchRange = range.upperBound..<text.endIndex
        }
        return false
    }

    private static let questionStarts: Set<String> = [
        "what", "how", "why", "when", "where", "which", "who", "can", "could", "would", "will", "do", "does",
        "is", "are", "should", "have", "has",
    ]

    static func startsLikeQuestion(_ words: [Substring]) -> Bool {
        guard let first = words.first else { return false }
        return questionStarts.contains(String(first))
    }
}
