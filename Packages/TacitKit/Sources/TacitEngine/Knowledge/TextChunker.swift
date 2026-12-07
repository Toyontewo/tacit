import Foundation

public struct TextChunk: Equatable, Sendable {
    public var index: Int
    public var text: String
    public var heading: String?

    public init(index: Int, text: String, heading: String?) {
        self.index = index
        self.text = text
        self.heading = heading
    }
}

public struct TextChunker: Sendable {
    public var targetCharacters: Int = 900
    public var maxCharacters: Int = 1400
    public var overlapCharacters: Int = 150

    public init(targetCharacters: Int = 900, maxCharacters: Int = 1400, overlapCharacters: Int = 150) {
        self.targetCharacters = targetCharacters
        self.maxCharacters = maxCharacters
        self.overlapCharacters = overlapCharacters
    }

    public func chunks(of text: String) -> [TextChunk] {
        let maximum = max(1, maxCharacters)
        let target = min(maximum, max(1, targetCharacters))
        let sections = parseSections(text)
        var result: [(text: String, heading: String?)] = []

        for section in sections {
            let pieces = section.paragraphs.flatMap { split($0, maximum: maximum) }
            var current = ""
            var previous = ""

            func appendCurrent() {
                guard !current.isEmpty else { return }
                result.append((current, section.heading))
                previous = current
                current = ""
            }

            for piece in pieces {
                let separator = current.isEmpty ? "" : "\n\n"
                if !current.isEmpty && current.count + separator.count + piece.count > target {
                    appendCurrent()
                }
                if current.isEmpty, !previous.isEmpty {
                    let overlap = trailingSentences(in: previous, limit: min(max(0, overlapCharacters), maximum - piece.count - 2))
                    current = overlap.isEmpty ? piece : overlap + "\n\n" + piece
                } else {
                    current += (current.isEmpty ? "" : "\n\n") + piece
                }
                if current.count >= maximum { appendCurrent() }
            }
            appendCurrent()
        }

        return result.compactMap { item in
            letterCount(in: item.text) >= 40 ? item : nil
        }.enumerated().map { TextChunk(index: $0.offset, text: $0.element.text, heading: $0.element.heading) }
    }

    private func parseSections(_ text: String) -> [(heading: String?, paragraphs: [String])] {
        var sections: [(heading: String?, paragraphs: [String])] = []
        var heading: String?
        var lines: [String] = []
        var paragraphs: [String] = []

        func flushParagraph() {
            let paragraph = lines.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            if !paragraph.isEmpty { paragraphs.append(paragraph) }
            lines.removeAll()
        }
        func flushSection() {
            flushParagraph()
            if paragraphs.isEmpty, let heading { paragraphs.append(heading) }
            if !paragraphs.isEmpty { sections.append((heading, paragraphs)) }
            paragraphs.removeAll()
        }

        for rawLine in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#") {
                let title = line.drop(while: { $0 == "#" || $0 == " " })
                if !title.isEmpty {
                    flushSection()
                    heading = String(title)
                    continue
                }
            }
            if line.isEmpty { flushParagraph() } else { lines.append(line) }
        }
        flushSection()
        return sections
    }

    private func split(_ paragraph: String, maximum: Int) -> [String] {
        guard paragraph.count > maximum else { return [paragraph] }
        var sentences: [String] = []
        paragraph.enumerateSubstrings(in: paragraph.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let substring {
                sentences.append(substring.trimmingCharacters(in: .whitespacesAndNewlines))
            }
        }
        guard !sentences.isEmpty else { return hardSplit(paragraph, maximum: maximum) }

        var pieces: [String] = []
        var current = ""
        for sentence in sentences {
            let parts = sentence.count > maximum ? hardSplit(sentence, maximum: maximum) : [sentence]
            for part in parts {
                if !current.isEmpty && current.count + 1 + part.count > maximum {
                    pieces.append(current)
                    current = ""
                }
                current += (current.isEmpty ? "" : " ") + part
            }
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private func hardSplit(_ text: String, maximum: Int) -> [String] {
        var pieces: [String] = []
        var current = ""
        for wordPart in text.split(whereSeparator: \.isWhitespace) {
            var word = String(wordPart)
            if !current.isEmpty && current.count + 1 + word.count > maximum {
                pieces.append(current)
                current = ""
            }
            while word.count > maximum {
                if !current.isEmpty { pieces.append(current); current = "" }
                pieces.append(String(word.prefix(maximum)))
                word.removeFirst(maximum)
            }
            current += (current.isEmpty ? "" : " ") + word
        }
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private func trailingSentences(in text: String, limit: Int) -> String {
        guard limit > 0 else { return "" }
        var sentences: [String] = []
        text.enumerateSubstrings(in: text.startIndex..., options: .bySentences) { substring, _, _, _ in
            if let substring { sentences.append(substring.trimmingCharacters(in: .whitespacesAndNewlines)) }
        }
        var result: [String] = []
        var count = 0
        for sentence in sentences.reversed() {
            let addition = sentence.count + (result.isEmpty ? 0 : 1)
            guard count + addition <= limit else { break }
            result.insert(sentence, at: 0)
            count += addition
        }
        return result.joined(separator: " ")
    }

    private func letterCount(in text: String) -> Int {
        text.unicodeScalars.count(where: CharacterSet.letters.contains)
    }
}
