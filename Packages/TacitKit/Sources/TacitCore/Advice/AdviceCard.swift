import Foundation

/// One piece of advice shown under the pill: what triggered it, what they said, what to say.
public struct AdviceCard: Identifiable, Equatable, Sendable {
    public enum Origin: String, Sendable {
        /// The engine spotted a moment worth reacting to.
        case automatic
        /// The user pressed Assist or the hotkey.
        case assist
        /// The user typed a question.
        case question
        /// Sample content for previewing the overlay.
        case preview
    }

    public var id: UUID
    /// Small grey label, e.g. "Objection: Need to check with my boss".
    public var label: String
    /// The other person's line that triggered the card.
    public var quotedLine: String?
    /// What to say, one or two sentences.
    public var suggestion: String
    /// The key phrase inside `suggestion` to highlight.
    public var highlight: String?
    public var origin: Origin
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        label: String,
        quotedLine: String? = nil,
        suggestion: String,
        highlight: String? = nil,
        origin: Origin,
        createdAt: Date = .now
    ) {
        self.id = id
        self.label = label
        self.quotedLine = quotedLine
        self.suggestion = suggestion
        self.highlight = highlight
        self.origin = origin
        self.createdAt = createdAt
    }

    /// Where `highlight` sits in `text` (case- and accent-insensitive). Nil if absent.
    public static func highlightRange(of highlight: String?, in text: String) -> Range<String.Index>? {
        guard let highlight = highlight?.trimmingCharacters(in: .whitespacesAndNewlines), !highlight.isEmpty else {
            return nil
        }
        return text.range(of: highlight, options: [.caseInsensitive, .diacriticInsensitive])
    }

    /// How long the finished card stays before fading: long enough to read it out loud.
    public var displaySeconds: Double {
        let words = Self.wordCount(suggestion) + Self.wordCount(quotedLine ?? "") / 2
        return min(20, max(8, 5 + Double(words) * 0.35))
    }

    static func wordCount(_ text: String) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }
}
