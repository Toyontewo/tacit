import Foundation

/// The model's JSON answer for one advice request.
///
/// Expected shape (key order matters for streaming, see `PromptBuilder`):
/// `{"skip": false, "label": "...", "suggestion": "...", "highlight_span": "...",
///   "quoted_line": "...", "stage_update": ["Stage name"]}`
public struct AdviceOutput: Equatable, Sendable {
    public var skip: Bool
    public var label: String
    public var quotedLine: String?
    public var suggestion: String
    public var highlightSpan: String?
    /// Stage names the model reports as covered so far.
    public var stagesCovered: [String]

    public init(skip: Bool = false, label: String = "", quotedLine: String? = nil, suggestion: String = "", highlightSpan: String? = nil, stagesCovered: [String] = []) {
        self.skip = skip
        self.label = label
        self.quotedLine = quotedLine
        self.suggestion = suggestion
        self.highlightSpan = highlightSpan
        self.stagesCovered = stagesCovered
    }

    public enum ParseError: Error, Equatable {
        case notJSON
        case missingSuggestion
    }

    /// Lenient parse: tolerates code fences, prose around the object, a string or array
    /// `stage_update`, and empty optional fields.
    public static func parse(_ text: String) throws -> AdviceOutput {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.notJSON
        }

        func string(_ key: String) -> String? {
            guard let value = json[key] as? String else { return nil }
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }

        var stages: [String] = []
        if let list = json["stage_update"] as? [Any] {
            stages = list.compactMap { $0 as? String }
        } else if let single = string("stage_update") {
            stages = [single]
        }
        stages = stages.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        let skip = (json["skip"] as? Bool) ?? false
        let suggestion = string("suggestion") ?? ""
        if !skip && suggestion.isEmpty { throw ParseError.missingSuggestion }

        return AdviceOutput(
            skip: skip,
            label: string("label") ?? "Suggestion",
            quotedLine: string("quoted_line"),
            suggestion: suggestion,
            highlightSpan: string("highlight_span"),
            stagesCovered: stages
        )
    }
}
