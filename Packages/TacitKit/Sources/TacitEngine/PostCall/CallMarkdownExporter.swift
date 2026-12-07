import TacitCore
import Foundation

public enum CallMarkdownExporter {
    public static func markdown(for record: CallRecord, timeZone: TimeZone = .current) -> String {
        var lines = ["# \(record.title)", "", "- **Date:** \(date(record.startedAt, format: "dd-MM-yyyy HH:mm", timeZone: timeZone))", "- **Call type:** \(record.callTypeName)", "- **Duration:** \(duration(record.durationMs))"]
        if record.isSimulated { lines.append("- **Simulated:** yes") }

        lines += ["", "## Summary"]
        switch record.notes {
        case .pending:
            lines.append("_Notes not generated yet._")
        case .failed(let message):
            lines.append("_Notes failed: \(message)_")
        case .ready(let summary):
            lines.append(summary.overview)
            addList("Key moments", items: summary.keyMoments, to: &lines)
            addList("Decisions", items: summary.decisions, to: &lines)
            addList("Concerns", items: summary.concerns, to: &lines)
            if !summary.actionItems.isEmpty {
                lines += ["", "## Action items"]
                lines += summary.actionItems.map { "- [ ] **\($0.owner):** \($0.task)" + ($0.due.map { " (due \($0))" } ?? "") }
            }
            addList("Next steps", items: summary.nextSteps, to: &lines)
            for section in summary.sections { addList(section.title, items: section.items, to: &lines) }
        }

        if let email = record.followUpEmail, !email.isEmpty {
            lines += ["", "## Follow-up email"]
            lines += email.split(separator: "\n", omittingEmptySubsequences: false).map { $0.isEmpty ? ">" : "> \($0)" }
        }
        if !record.cards.isEmpty {
            lines += ["", "## Advice shown"]
            lines += record.cards.map { card in
                "- \(timestamp(card.atMs)) · *\(card.label)* · \"\(card.suggestion)\"" + (card.actedOn == true ? " ✓ used" : "")
            }
        }
        if !record.stages.isEmpty {
            lines += ["", "## Stages"]
            lines += record.stages.map { "- [\(record.stagesCovered.contains($0) ? "x" : " ")] \($0)" }
        }
        if !record.spokenLines.isEmpty {
            lines += ["", "## Transcript"]
            lines += record.spokenLines.map { "**[\(timestamp($0.startMs))] \($0.speaker.label):** \($0.text)" }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public static func fileName(for record: CallRecord, timeZone: TimeZone = .current) -> String {
        let prefix = date(record.startedAt, format: "dd-MM-yyyy", timeZone: timeZone)
        let invalid = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r")
        let cleaned = record.title.components(separatedBy: invalid).joined(separator: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String("\(prefix) \(cleaned)".prefix(120)).trimmingCharacters(in: .whitespaces) + ".md"
    }

    private static func addList(_ title: String, items: [String], to lines: inout [String]) {
        guard !items.isEmpty else { return }
        lines += ["", "## \(title)"] + items.map { "- \($0)" }
    }

    private static func date(_ date: Date, format: String, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_GB")
        formatter.timeZone = timeZone
        formatter.dateFormat = format
        return formatter.string(from: date)
    }

    private static func duration(_ milliseconds: Int) -> String {
        let minutes = max(0, milliseconds) / 60_000
        guard minutes > 0 else { return "<1 min" }
        let hours = minutes / 60
        return hours == 0 ? "\(minutes) min" : "\(hours) h \(String(format: "%02d", minutes % 60)) min"
    }

    private static func timestamp(_ milliseconds: Int) -> String {
        let seconds = max(0, milliseconds) / 1_000
        if seconds >= 3_600 { return String(format: "%02d:%02d:%02d", seconds / 3_600, (seconds / 60) % 60, seconds % 60) }
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
