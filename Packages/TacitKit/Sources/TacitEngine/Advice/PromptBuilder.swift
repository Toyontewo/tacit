import TacitCore
import Foundation

/// What prompted an advice request.
public enum AdviceRequestKind: Equatable, Sendable {
    /// The gate let a line from them through; the model may skip.
    case automatic(Utterance, matchedTriggers: [String])
    /// ⌘↩ or the Assist button: always answer.
    case assist
    /// A question typed into the ask box.
    case question(String)

    public var origin: AdviceCard.Origin {
        switch self {
        case .automatic: .automatic
        case .assist: .assist
        case .question: .question
        }
    }
}

/// Everything the model sees for one request.
public struct AdviceContext: Sendable {
    public var config: CallTypeConfig
    public var progress: StageProgress
    public var transcript: [Utterance]
    public var previousSuggestions: [String]
    public var brief: String?
    public var knowledge: [String]
    public var now: Int  // ms since call start, for the transcript window

    public init(config: CallTypeConfig, progress: StageProgress, transcript: [Utterance], previousSuggestions: [String] = [], brief: String? = nil, knowledge: [String] = [], now: Int? = nil) {
        self.config = config
        self.progress = progress
        self.transcript = transcript
        self.previousSuggestions = previousSuggestions
        self.brief = brief
        self.knowledge = knowledge
        self.now = now ?? (transcript.map(\.endMs).max() ?? 0)
    }
}

/// Builds the chat messages for an advice request.
/// The system message depends only on the call type so the provider's prefix cache can reuse it;
/// everything that changes during the call goes in the user message.
public struct PromptBuilder: Sendable {
    /// How much recent transcript to include.
    public var windowMs = 150_000
    /// Hard cap on transcript lines, newest kept.
    public var maxLines = 40
    public var maxPreviousSuggestions = 5

    public init() {}

    public func messages(for kind: AdviceRequestKind, context: AdviceContext) -> [LLMMessage] {
        [LLMMessage(.system, systemPrompt(for: context.config)), LLMMessage(.user, userPrompt(for: kind, context: context))]
    }

    public func systemPrompt(for config: CallTypeConfig) -> String {
        var lines: [String] = []
        lines.append("You are a live call copilot. The user (\"Me\") is on a call right now and reads your advice on a small card while talking. Every word must be worth reading in two seconds.")
        lines.append("")
        lines.append("CALL TYPE: \(config.name)")
        if !config.description.isEmpty { lines.append(config.description) }
        lines.append("GOAL: \(config.goal)")
        if let framework = config.framework, !framework.isEmpty { lines.append("FRAMEWORK: \(framework)") }
        lines.append("")
        lines.append("CALL PLAN (stages in order):")
        for (index, stage) in config.stages.enumerated() {
            lines.append("\(index + 1). \(stage.name): \(stage.cover) Done when: \(stage.doneWhen)")
        }
        if !config.triggers.isEmpty {
            lines.append("")
            lines.append("MOMENTS TO REACT TO:")
            for trigger in config.triggers {
                lines.append("- [\(trigger.id)] \(trigger.label). When: \(trigger.when) Respond: \(trigger.respond)")
            }
        }
        lines.append("")
        lines.append("""
        RULES:
        - The suggestion is what Me should say next, in first person, ready to say out loud. One or two short sentences, under 35 words. Plain spoken English: no dashes, semicolons, lists or preamble like "You could say".
        - For a factual or technical question, give the answer itself in plain language Me can repeat.
        - Never commit Me to anything: no prices, dates, durations, start times, availability, numbers or guarantees unless they appear in the pre-call brief or knowledge notes. If one is needed and missing, suggest a question or offer to confirm in writing.
        - Only repeat numbers exactly as Them or the notes said them. Don't calculate totals, rates or projections; ask Them to put a number on it instead.
        - Ground answers in the knowledge notes when they apply.
        - Don't repeat or rephrase advice already given, and don't suggest a question Me has already asked.
        - label is 2-6 words naming the moment, e.g. "Buyer concern", "Objection: Need to check with my boss", "Technical question", "Missed step: Budget". Use the moment labels above when one fits.
        - highlight_span is the 2-6 word key phrase copied exactly from the suggestion.
        - quoted_line is the line from Them that prompted the card, trimmed to the key part, or "" when there isn't one.
        - stage_update lists the names of every call-plan stage that the transcript shows is now covered (use the exact names above), or [] if none.

        OUTPUT: a single JSON object with the keys in exactly this order:
        {"skip": false, "label": "...", "suggestion": "...", "highlight_span": "...", "quoted_line": "...", "stage_update": []}
        When nothing is worth saying, output {"skip": true, "stage_update": [...]} and nothing else.
        """)
        return lines.joined(separator: "\n")
    }

    public func userPrompt(for kind: AdviceRequestKind, context: AdviceContext) -> String {
        var parts: [String] = []

        let stages = context.progress.stages.indices.map { index -> String in
            let marker = switch context.progress.state(at: index) {
            case .done: "done"
            case .current: "CURRENT"
            case .upcoming: "not yet"
            }
            return "\(context.progress.stages[index]) (\(marker))"
        }
        parts.append("STAGE STATUS: " + stages.joined(separator: ", "))

        if let brief = context.brief?.trimmingCharacters(in: .whitespacesAndNewlines), !brief.isEmpty {
            parts.append("PRE-CALL BRIEF FROM ME:\n\(brief)")
        }
        if !context.knowledge.isEmpty {
            let notes = context.knowledge.enumerated().map { "[\($0.offset + 1)] \($0.element)" }.joined(separator: "\n")
            parts.append("KNOWLEDGE NOTES:\n\(notes)")
        }

        parts.append("TRANSCRIPT (most recent last):\n" + transcriptWindow(context))

        let previous = context.previousSuggestions.suffix(maxPreviousSuggestions)
        if !previous.isEmpty {
            parts.append("ADVICE ALREADY GIVEN (don't repeat):\n" + previous.map { "- \($0)" }.joined(separator: "\n"))
        }

        switch kind {
        case .automatic(let utterance, let matched):
            var task = "Them just said: \"\(utterance.text)\"\nDecide whether this moment needs advice right now. Most lines don't: skip small talk, filler, and anything Me is already handling well."
            if !matched.isEmpty { task += "\nPossible moment types: \(matched.joined(separator: ", "))." }
            parts.append("TASK: " + task)
        case .assist:
            parts.append("TASK: Me pressed Assist. Give the single most useful thing to say or ask next, given the current stage and what's still missing. Don't skip.")
        case .question(let question):
            parts.append("TASK: Me typed a question: \"\(question)\". Answer it as something Me can say or use right now. Don't skip. Use label \"Your question\" unless a moment label fits better, and quoted_line \"\".")
        }
        return parts.joined(separator: "\n\n")
    }

    /// Recent non-echo lines as "[mm:ss] Me/Them: text".
    func transcriptWindow(_ context: AdviceContext) -> String {
        let from = context.now - windowMs
        let lines = context.transcript
            .filter { !$0.isLikelyEcho && $0.endMs >= from }
            .suffix(maxLines)
            .map { "[\(Self.clock($0.startMs))] \($0.speaker == .me ? "Me" : "Them"): \($0.text)" }
        return lines.isEmpty ? "(nothing said yet)" : lines.joined(separator: "\n")
    }

    static func clock(_ ms: Int) -> String {
        let seconds = max(0, ms / 1000)
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }
}
