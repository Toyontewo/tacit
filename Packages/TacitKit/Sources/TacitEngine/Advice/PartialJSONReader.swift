import Foundation

/// Reads top-level string and bool fields out of a JSON object that is still streaming in,
/// so the card can show the suggestion before the closing brace arrives.
public enum PartialJSONReader {
    public struct Field: Equatable {
        public var value: String
        /// The closing quote has arrived.
        public var isComplete: Bool
    }

    /// The value of `"key": "..."` so far. Escapes are decoded; a half-received escape at the
    /// end is held back until the rest arrives.
    public static func string(_ key: String, in text: String) -> Field? {
        guard var index = valueStart(of: key, in: text), index < text.endIndex, text[index] == "\"" else {
            return nil
        }
        index = text.index(after: index)

        var value = ""
        while index < text.endIndex {
            let char = text[index]
            if char == "\"" { return Field(value: value, isComplete: true) }
            if char == "\\" {
                let next = text.index(after: index)
                guard next < text.endIndex else { break }
                switch text[next] {
                case "n": value.append("\n")
                case "t": value.append("\t")
                case "r": break
                case "b", "f": break
                case "u":
                    let hexStart = text.index(after: next)
                    guard let hexEnd = text.index(hexStart, offsetBy: 4, limitedBy: text.endIndex),
                          hexEnd <= text.endIndex else {
                        return Field(value: value, isComplete: false)
                    }
                    if let code = UInt32(text[hexStart..<hexEnd], radix: 16), let scalar = Unicode.Scalar(code) {
                        value.unicodeScalars.append(scalar)
                    }
                    index = hexEnd
                    continue
                default: value.append(text[next])  // \" \\ \/
                }
                index = text.index(after: next)
                continue
            }
            value.append(char)
            index = text.index(after: index)
        }
        return Field(value: value, isComplete: false)
    }

    /// `"key": true/false` once the literal has fully arrived.
    public static func bool(_ key: String, in text: String) -> Bool? {
        guard let index = valueStart(of: key, in: text) else { return nil }
        let rest = text[index...]
        if rest.hasPrefix("true") { return true }
        if rest.hasPrefix("false") { return false }
        return nil
    }

    /// Index of the first non-space character after `"key":`.
    private static func valueStart(of key: String, in text: String) -> String.Index? {
        guard let keyRange = text.range(of: "\"\(key)\"") else { return nil }
        var index = keyRange.upperBound
        while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
        guard index < text.endIndex, text[index] == ":" else { return nil }
        index = text.index(after: index)
        while index < text.endIndex, text[index].isWhitespace { index = text.index(after: index) }
        return index
    }
}
