import TacitCore

public enum AdviceUsageDetector {
    public static func mark(_ cards: [CallRecord.Card], transcript: [Utterance], windowMs: Int = 30_000) -> [CallRecord.Card] {
        cards.map { card in
            var card = card
            guard card.origin.lowercased() != "preview" else {
                card.actedOn = false
                return card
            }
            card.actedOn = transcript.contains {
                $0.speaker == .me && !$0.isLikelyEcho &&
                $0.startMs >= card.atMs - 2_000 && $0.startMs <= card.atMs + windowMs &&
                similarity(suggestion: card.suggestion, said: $0.text) >= 0.35 &&
                sharedWordCount(suggestion: card.suggestion, said: $0.text) >= 3
            }
            return card
        }
    }

    public static func similarity(suggestion: String, said: String) -> Double {
        let suggestionWords = contentWords(in: suggestion)
        guard !suggestionWords.isEmpty else { return 0 }
        return Double(suggestionWords.intersection(contentWords(in: said)).count) / Double(suggestionWords.count)
    }

    private static let stopwords: Set<String> = [
        "the", "and", "you", "your", "that", "this", "with", "for", "what", "how", "are", "was", "have", "has", "would", "could", "can", "our", "any", "about", "just", "then", "them", "they", "there", "here", "into", "from", "when", "where", "will", "did", "does", "its", "it", "i", "m", "we", "re", "so", "if", "be", "of", "to", "in", "on", "at", "or", "as", "an", "is"
    ]

    private static func sharedWordCount(suggestion: String, said: String) -> Int {
        contentWords(in: suggestion).intersection(contentWords(in: said)).count
    }

    private static func contentWords(in text: String) -> Set<String> {
        Set(text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).compactMap { raw in
            let word = stem(String(raw))
            return word.count > 2 && !stopwords.contains(word) ? word : nil
        })
    }

    private static func stem(_ word: String) -> String {
        for suffix in ["ing", "ed", "es", "s"] where word.hasSuffix(suffix) {
            let stem = String(word.dropLast(suffix.count))
            if stem.count >= 3 { return stem }
        }
        return word
    }
}
