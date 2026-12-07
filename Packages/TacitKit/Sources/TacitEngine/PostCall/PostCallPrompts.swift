import TacitCore
import Foundation

/// Prompts for the three post-call jobs: notes (JSON), follow-up email (plain text) and
/// "Ask about this meeting" chat. All grounded in the saved transcript.
public enum PostCallPrompts {
    /// Longest transcript sent, in characters (~30k tokens). Longer calls keep the start and the end.
    public static let maxTranscriptCharacters = 120_000

    static let style = """
    Write plainly, like a busy professional's own notes. No em dashes, no filler, no hype words. \
    The transcript comes from speech recognition, so names and numbers may be misheard: keep them \
    as written unless the context makes the correction obvious.
    """

    // MARK: Notes

    public static func summaryMessages(for record: CallRecord, config: CallTypeConfig?) -> [LLMMessage] {
        let extras = extraSections(config?.postCall ?? [])
        let sectionsRule = extras.isEmpty
            ? "\"sections\": []"
            : "\"sections\": one object per extra output listed below, {\"title\": \"...\", \"items\": [\"...\"]}"
        let system = """
        You write post-call notes for "Me", who ran this call. "Them" is the other side.
        Return one JSON object with exactly these keys:
        {"title": "short title, who and what, under 60 characters",
         "contact": "their name or null", "company": "their company or null",
         "overview": "2 or 3 sentences: why the call happened and where it ended",
         "key_moments": ["..."], "decisions": ["..."],
         "concerns": ["objection or concern, and how it was handled if it was"],
         "action_items": [{"owner": "Me or Them or a name", "task": "...", "due": "as said, or null"}],
         "next_steps": ["..."],
         \(sectionsRule)}
        Rules:
        - Only facts from the transcript. Never invent prices, dates, names or commitments.
        - Repeat numbers exactly as said. Don't calculate totals.
        - Empty list when nothing fits. Keep each item to one sentence.
        - Action items are things someone agreed or offered to do.
        \(style)
        """
        var user = "Call type: \(config?.name ?? record.callTypeName)"
        if let goal = config?.goal, !goal.isEmpty { user += "\nGoal of this call type: \(goal)" }
        let who = [record.contact, record.company].compactMap { $0 }.filter { !$0.isEmpty }
        if !who.isEmpty { user += "\nCall with (from my pre-call brief, use these spellings): \(who.joined(separator: ", "))" }
        if let brief = record.brief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            user += "\nMy notes before the call (context only, not things said on the call):\n\(brief)"
        }
        if !record.stages.isEmpty {
            let covered = Set(record.stagesCovered)
            let missed = record.stages.filter { !covered.contains($0) }
            user += "\nStages covered: \(record.stagesCovered.joined(separator: ", ").ifEmpty("none"))"
            if !missed.isEmpty { user += "\nStages not covered: \(missed.joined(separator: ", "))" }
        }
        if !extras.isEmpty {
            user += "\n\nExtra outputs for \"sections\":\n" + extras.map { "- \($0.title): \($0.guidance)" }.joined(separator: "\n")
        }
        user += "\n\nTranscript:\n\(transcript(record))\n\nReturn the JSON notes."
        return [LLMMessage(.system, system), LLMMessage(.user, user)]
    }

    struct ExtraSection: Equatable {
        var title: String
        var guidance: String
    }

    /// `post_call` values other than the built-ins become extra sections.
    static func extraSections(_ outputs: [String]) -> [ExtraSection] {
        let builtIn: Set<String> = ["summary", "action_items", "follow_up_email"]
        return outputs.filter { !builtIn.contains($0) }.map { output in
            switch output {
            case "technical_spec":
                ExtraSection(title: "Technical spec", guidance: "current setup, the problem, requirements, constraints (stack, budget, data), proposed approach, risks, open questions")
            case "onboarding_checklist":
                ExtraSection(title: "Onboarding checklist", guidance: "access and credentials needed, stakeholders, timeline, communication cadence, success metrics, each as a checklist item with who provides it")
            default:
                ExtraSection(
                    title: output.replacingOccurrences(of: "_", with: " ").capitalized(with: nil),
                    guidance: "what was said that belongs under this heading"
                )
            }
        }
    }

    // MARK: Follow-up email

    public static func emailMessages(for record: CallRecord, senderName: String?) -> [LLMMessage] {
        let signOff = senderName.map { "Sign off with \"\($0)\"." }
            ?? "End with \"Best,\" as the last line, with no name after it. Never write \"Me\" as a name."
        let system = """
        Write the follow-up email that "Me" sends to "Them" after this call, in Me's voice.
        Format: first line "Subject: ...", then a blank line, then the body.
        Body: a greeting, one line thanking them that mentions what the call was about, then \
        "Here's what we agreed:" with short "- " bullets saying who does what, then one line on the next step. \(signOff)
        Hard rules:
        - Greet them by first name only if the name below says so. Otherwise write "Hi," with no name. Never use placeholders like [Name].
        - Every bullet must be something someone actually agreed to or offered on the call. A question or concern \
        from Them is not an agreement. If nothing was agreed, leave out the "Here's what we agreed" part and \
        just say what Me will do next.
        - Never add a day, date, deadline, price or deliverable that wasn't said on the call. If no next step was \
        agreed, suggest one as a question ("Would a short call next week work?").
        - Under 170 words. Warm and direct. No "I hope this email finds you well", no em dashes, no hype.
        """
        var user = ""
        let name = record.contactName
        user += name.map { "Their name: \($0)\n" } ?? "Their name: not said on the call\n"
        if let summary = record.notes.summary { user += "\nNotes:\n\(notesText(summary))\n" }
        user += "\nTranscript:\n\(transcript(record))\n\nWrite the email."
        return [LLMMessage(.system, system), LLMMessage(.user, user)]
    }

    /// Splits "Subject: …\n\nbody" into parts. No subject line → nil subject, whole text as body.
    public static func splitEmail(_ text: String) -> (subject: String?, body: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = trimmed.split(separator: "\n", omittingEmptySubsequences: false)
        guard let first = lines.first, first.lowercased().hasPrefix("subject:") else { return (nil, trimmed) }
        let subject = first.dropFirst("subject:".count).trimmingCharacters(in: .whitespaces)
        let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return (subject.isEmpty ? nil : subject, body)
    }

    /// A mailto: URL with subject and body filled in (no recipient).
    public static func mailtoURL(for email: String) -> URL? {
        let (subject, body) = splitEmail(email)
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = ""
        components.queryItems = [subject.map { URLQueryItem(name: "subject", value: $0) }, URLQueryItem(name: "body", value: body)]
            .compactMap { $0 }
        // URLComponents leaves "+" alone, which some mail apps read as a space.
        components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        return components.url
    }

    // MARK: Chat

    /// The transcript and notes go first and stay identical across questions, so the provider can
    /// cache them; earlier questions and answers follow.
    public static func chatMessages(for record: CallRecord, history: [ChatMessage], question: String) -> [LLMMessage] {
        let system = """
        You answer questions about one call that "Me" had with "Them", using only the transcript and notes below. \
        If the answer isn't in them, say it wasn't discussed. Be brief: a sentence or a few bullets. \
        When it helps, quote a short phrase with its [mm:ss] time. \(style)
        """
        var context = "Call: \(record.title) (\(record.callTypeName))\n"
        if let summary = record.notes.summary { context += "\nNotes:\n\(notesText(summary))\n" }
        context += "\nTranscript:\n\(transcript(record))"
        var messages = [LLMMessage(.system, system), LLMMessage(.user, context), LLMMessage(.assistant, "Got it. What would you like to know?")]
        for message in history.suffix(12) {
            messages.append(LLMMessage(message.role == .user ? .user : .assistant, message.text))
        }
        messages.append(LLMMessage(.user, question))
        return messages
    }

    // MARK: Shared

    /// "[mm:ss] Me: text" lines, echo removed, trimmed in the middle when very long.
    public static func transcript(_ record: CallRecord, maxCharacters: Int = maxTranscriptCharacters) -> String {
        let lines = record.spokenLines.map { "[\(PromptBuilder.clock($0.startMs))] \($0.speaker == .me ? "Me" : "Them"): \($0.text)" }
        let full = lines.joined(separator: "\n")
        guard full.count > maxCharacters else { return full.isEmpty ? "(no speech was transcribed)" : full }
        let half = maxCharacters / 2
        var head: [String] = [], tail: [String] = []
        var count = 0
        for line in lines { guard count + line.count < half else { break }; head.append(line); count += line.count + 1 }
        count = 0
        for line in lines.reversed() { guard count + line.count < half else { break }; tail.insert(line, at: 0); count += line.count + 1 }
        return (head + ["[… middle of the call left out for length …]"] + tail).joined(separator: "\n")
    }

    static func notesText(_ summary: CallSummary) -> String {
        var parts = [summary.overview]
        func list(_ title: String, _ items: [String]) {
            if !items.isEmpty { parts.append("\(title):\n" + items.map { "- \($0)" }.joined(separator: "\n")) }
        }
        list("Decisions", summary.decisions)
        list("Concerns", summary.concerns)
        list("Action items", summary.actionItems.map { "\($0.owner): \($0.task)" + ($0.due.map { " (\($0))" } ?? "") })
        list("Next steps", summary.nextSteps)
        return parts.joined(separator: "\n")
    }
}

extension String {
    func ifEmpty(_ fallback: String) -> String { isEmpty ? fallback : self }
}
