import TacitCore
@testable import TacitEngine
import Testing

@Suite("Prompt builder")
struct PromptBuilderTests {
    let config = CallTypeConfig(
        id: "sales", name: "Sales", description: "Discovery call.", goal: "Book a next step.",
        stages: [
            .init(name: "Rapport", cover: "Warm open.", doneWhen: "Agenda agreed."),
            .init(name: "Budget", cover: "Range.", doneWhen: "Range given."),
        ],
        triggers: [.init(id: "objection", label: "Objection", when: "Pushback.", respond: "Acknowledge.", cues: ["not sure"])],
        framework: "BANT"
    )

    @Test func systemPromptCarriesConfigAndFormat() {
        let system = PromptBuilder().systemPrompt(for: config)
        #expect(system.contains("CALL TYPE: Sales"))
        #expect(system.contains("GOAL: Book a next step."))
        #expect(system.contains("FRAMEWORK: BANT"))
        #expect(system.contains("2. Budget: Range. Done when: Range given."))
        #expect(system.contains("[objection] Objection"))
        // suggestion comes right after label so the card shows words as early as possible
        #expect(system.contains(#"{"skip": false, "label": "...", "suggestion": "...", "highlight_span": "...", "quoted_line""#))
        #expect(system.contains("JSON"))  // DeepSeek JSON mode requires the word in the prompt
    }

    @Test func systemPromptIgnoresCallState() {
        // Stable prefix for provider caching: progress lives in the user message.
        let builder = PromptBuilder()
        var progress = StageProgress(stages: config.stageNames)
        let before = builder.messages(for: .assist, context: AdviceContext(config: config, progress: progress, transcript: []))
        progress.markCovered(0)
        let after = builder.messages(for: .assist, context: AdviceContext(config: config, progress: progress, transcript: []))
        #expect(before[0] == after[0])
        #expect(before[1] != after[1])
    }

    @Test func userPromptHasStageStatusWindowAndPreviousAdvice() {
        var progress = StageProgress(stages: config.stageNames)
        progress.markCovered(0)
        let transcript = [
            Utterance(speaker: .them, text: "Old line", startMs: 0, endMs: 1000),
            Utterance(speaker: .me, text: "Echoed line", startMs: 200_000, endMs: 201_000, isLikelyEcho: true),
            Utterance(speaker: .me, text: "What matters most?", startMs: 202_000, endMs: 203_000),
            Utterance(speaker: .them, text: "Price, honestly.", startMs: 204_000, endMs: 205_000),
        ]
        let context = AdviceContext(
            config: config, progress: progress, transcript: transcript,
            previousSuggestions: ["Ask what matters most."], brief: "Small clinic, two receptionists.",
            knowledge: ["Starter package is £1,500."]
        )
        let user = PromptBuilder().userPrompt(for: .assist, context: context)
        #expect(user.contains("STAGE STATUS: Rapport (done), Budget (CURRENT)"))
        #expect(user.contains("[03:22] Me: What matters most?"))
        #expect(user.contains("[03:24] Them: Price, honestly."))
        #expect(!user.contains("Old line"))
        #expect(!user.contains("Echoed line"))
        #expect(user.contains("- Ask what matters most."))
        #expect(user.contains("PRE-CALL BRIEF FROM ME:\nSmall clinic"))
        #expect(user.contains("[1] Starter package is £1,500."))
        #expect(user.contains("Me pressed Assist"))
    }

    @Test func taskTextDependsOnRequestKind() {
        let context = AdviceContext(config: config, progress: StageProgress(stages: config.stageNames), transcript: [])
        let builder = PromptBuilder()
        let line = Utterance(speaker: .them, text: "I'm not sure about this.", startMs: 0, endMs: 1)
        let automatic = builder.userPrompt(for: .automatic(line, matchedTriggers: ["objection"]), context: context)
        #expect(automatic.contains(#"Them just said: "I'm not sure about this.""#))
        #expect(automatic.contains("Possible moment types: objection."))
        #expect(automatic.contains("(nothing said yet)"))

        let question = builder.userPrompt(for: .question("Do we support Dentally?"), context: context)
        #expect(question.contains(#"Me typed a question: "Do we support Dentally?""#))
        #expect(!question.contains("PRE-CALL BRIEF"))
        #expect(!question.contains("ADVICE ALREADY GIVEN"))
    }

    @Test func capsTranscriptLines() {
        var builder = PromptBuilder()
        builder.maxLines = 3
        let transcript = (0..<10).map { Utterance(speaker: .them, text: "line \($0)", startMs: $0 * 1000, endMs: $0 * 1000 + 500) }
        let window = builder.transcriptWindow(AdviceContext(config: config, progress: StageProgress(stages: []), transcript: transcript))
        #expect(window.split(separator: "\n").count == 3)
        #expect(window.hasSuffix("Them: line 9"))
    }
}
