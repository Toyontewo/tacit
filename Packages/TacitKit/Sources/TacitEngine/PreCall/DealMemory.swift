import TacitCore
import Foundation

/// Context carried between calls with the same person or company: what was said, agreed and
/// left open last time. Built from saved notes, never from raw transcripts.
public enum DealMemory {
    /// Same person or company? When both sides name a company, the company decides (ignoring
    /// case, punctuation and suffixes like "Ltd"). Otherwise names must match, and a first name
    /// alone matches a full name ("Sarah" ~ "Sarah Jones").
    public static func matches(contact: String?, company: String?, againstContact otherContact: String?, company otherCompany: String?) -> Bool {
        if let a = normalizedCompany(company), let b = normalizedCompany(otherCompany) { return a == b }
        guard let a = words(contact), let b = words(otherContact) else { return false }
        if a == b { return true }
        return (a.count == 1 || b.count == 1) && a.first == b.first
    }

    /// Notes from earlier calls, newest first, for the advice prompt. Capped so it never crowds the transcript.
    public static func context(from records: [CallRecord], maxCharacters: Int = 2_500) -> String? {
        var blocks: [String] = []
        var total = 0
        for record in records.sorted(by: { $0.startedAt > $1.startedAt }) {
            guard let summary = record.notes.summary else { continue }
            var lines = ["\(record.startedAt.formatted(.dateTime.day().month(.abbreviated).year())) · \(record.callTypeName) · \(summary.title)"]
            if !summary.overview.isEmpty { lines.append(summary.overview) }
            let open = summary.actionItems.map { "\($0.owner): \($0.task)" + ($0.due.map { " (\($0))" } ?? "") }
            if !open.isEmpty { lines.append("Action items then: " + open.joined(separator: "; ")) }
            if !summary.concerns.isEmpty { lines.append("Concerns raised: " + summary.concerns.joined(separator: "; ")) }
            if !summary.nextSteps.isEmpty { lines.append("Next steps then: " + summary.nextSteps.joined(separator: "; ")) }
            let block = lines.joined(separator: "\n")
            guard total + block.count <= maxCharacters else { break }
            blocks.append(block)
            total += block.count
        }
        return blocks.isEmpty ? nil : blocks.joined(separator: "\n\n")
    }

    static func words(_ name: String?) -> [String]? {
        guard let name else { return nil }
        let parts = name.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
        return parts.isEmpty ? nil : parts
    }

    static func normalizedCompany(_ name: String?) -> String? {
        let suffixes: Set<String> = ["ltd", "limited", "inc", "llc", "plc", "gmbh", "co", "company", "the"]
        guard let parts = words(name)?.filter({ !suffixes.contains($0) }), !parts.isEmpty else { return nil }
        return parts.joined(separator: " ")
    }
}

/// What the advice engine is told before the call starts.
public enum PreCallBrief {
    public static func text(contact: String?, company: String?, brief: String?, memory: String?) -> String? {
        var parts: [String] = []
        let who = [contact, company].compactMap { $0?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if !who.isEmpty { parts.append("Call with: \(who.joined(separator: ", "))") }
        if let brief = brief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            parts.append("My notes before the call:\n\(brief)")
        }
        if let memory { parts.append("From previous calls with them:\n\(memory)") }
        return parts.isEmpty ? nil : parts.joined(separator: "\n\n")
    }
}
