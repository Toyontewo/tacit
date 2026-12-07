import TacitCore
import Foundation

/// Reads the model's JSON notes. Lenient about fences, nulls, strings where lists were asked
/// for, and action items given as plain strings.
public enum CallSummaryParser {
    public enum ParseError: Error, Equatable, LocalizedError {
        case notJSON
        case emptyNotes

        public var errorDescription: String? {
            switch self {
            case .notJSON: "The notes came back in a form the app couldn't read."
            case .emptyNotes: "The notes came back empty."
            }
        }
    }

    public static func parse(_ text: String, fallbackTitle: String) throws -> CallSummary {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let data = String(text[start...end]).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw ParseError.notJSON
        }

        let summary = CallSummary(
            title: string(json["title"]) ?? fallbackTitle,
            contact: string(json["contact"]),
            company: string(json["company"]),
            overview: string(json["overview"]) ?? "",
            keyMoments: strings(json["key_moments"]),
            decisions: strings(json["decisions"]),
            concerns: strings(json["concerns"]),
            actionItems: actionItems(json["action_items"]),
            nextSteps: strings(json["next_steps"]),
            sections: sections(json["sections"])
        )
        let isEmpty = summary.overview.isEmpty && summary.keyMoments.isEmpty && summary.decisions.isEmpty
            && summary.actionItems.isEmpty && summary.nextSteps.isEmpty
        if isEmpty { throw ParseError.emptyNotes }
        return summary
    }

    static func string(_ value: Any?) -> String? {
        guard let text = value as? String else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let placeholders: Set<String> = ["", "null", "none", "n/a", "unknown"]
        return placeholders.contains(trimmed.lowercased()) ? nil : trimmed
    }

    static func strings(_ value: Any?) -> [String] {
        if let single = string(value) { return [single] }
        return (value as? [Any] ?? []).compactMap { item in
            if let text = string(item) { return text }
            // A model sometimes wraps items: {"text": "..."} or {"item": "..."}.
            if let object = item as? [String: Any] {
                return string(object["text"]) ?? string(object["item"]) ?? string(object["description"])
            }
            return nil
        }
    }

    static func actionItems(_ value: Any?) -> [CallSummary.ActionItem] {
        (value as? [Any] ?? []).compactMap { item in
            if let text = string(item) { return CallSummary.ActionItem(owner: "Me", task: text) }
            guard let object = item as? [String: Any],
                  let task = string(object["task"]) ?? string(object["action"]) ?? string(object["text"]) else { return nil }
            return CallSummary.ActionItem(owner: string(object["owner"]) ?? "Me", task: task, due: string(object["due"]))
        }
    }

    static func sections(_ value: Any?) -> [CallSummary.Section] {
        (value as? [Any] ?? []).compactMap { item in
            guard let object = item as? [String: Any], let title = string(object["title"]) else { return nil }
            let items = strings(object["items"])
            return items.isEmpty ? nil : CallSummary.Section(title: title, items: items)
        }
    }
}
