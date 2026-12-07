import TacitCore
@testable import TacitEngine
import Foundation
import Testing

private func sampleRecord(lines: [Utterance]? = nil) -> CallRecord {
    CallRecord(
        title: "Sales discovery 14:05", callTypeID: "sales-discovery", callTypeName: "Sales discovery",
        startedAt: Date(timeIntervalSince1970: 1_765_000_000), durationMs: 600_000,
        utterances: lines ?? [
            Utterance(speaker: .me, text: "Thanks for making time, Sarah.", startMs: 4_000, endMs: 6_000),
            Utterance(speaker: .them, text: "We use Dentally for bookings.", startMs: 65_000, endMs: 68_000),
            Utterance(speaker: .me, text: "We use Dentally for bookings.", startMs: 65_500, endMs: 68_000, isLikelyEcho: true),
        ],
        stages: ["Rapport", "Pain", "Budget"], stagesCovered: ["Rapport", "Pain"]
    )
}

@Suite("Post-call notes parsing")
struct CallSummaryParserTests {
    @Test func parsesFullNotes() throws {
        let json = """
        ```json
        {"title": "Sarah, Smile Dental: weekend enquiries", "contact": "Sarah", "company": "Smile Dental",
         "overview": "Discovery call.", "key_moments": ["Misses 15 to 20 enquiries a week"],
         "decisions": [], "concerns": ["Budget is tight"],
         "action_items": [{"owner": "Me", "task": "Send a one-page summary", "due": "Friday"},
                          {"owner": "Them", "task": "Talk to partner", "due": null}],
         "next_steps": ["Follow-up call with both partners"],
         "sections": [{"title": "Technical spec", "items": ["Dentally integration"]}, {"title": "Empty", "items": []}]}
        ```
        """
        let summary = try CallSummaryParser.parse(json, fallbackTitle: "Fallback")
        #expect(summary.title == "Sarah, Smile Dental: weekend enquiries")
        #expect(summary.contact == "Sarah")
        #expect(summary.company == "Smile Dental")
        #expect(summary.actionItems == [
            .init(owner: "Me", task: "Send a one-page summary", due: "Friday"),
            .init(owner: "Them", task: "Talk to partner"),
        ])
        #expect(summary.sections == [.init(title: "Technical spec", items: ["Dentally integration"])])
        #expect(summary.decisions.isEmpty)
    }

    @Test func toleratesLooseShapes() throws {
        let json = """
        {"overview": "Short call.", "contact": "null", "key_moments": "One moment",
         "decisions": [{"text": "Go with starter"}], "action_items": ["Send pricing"], "next_steps": null}
        """
        let summary = try CallSummaryParser.parse(json, fallbackTitle: "Fallback")
        #expect(summary.title == "Fallback")
        #expect(summary.contact == nil)
        #expect(summary.keyMoments == ["One moment"])
        #expect(summary.decisions == ["Go with starter"])
        #expect(summary.actionItems == [.init(owner: "Me", task: "Send pricing")])
        #expect(summary.nextSteps.isEmpty)
    }

    @Test func rejectsProseAndEmptyNotes() {
        #expect(throws: CallSummaryParser.ParseError.notJSON) { try CallSummaryParser.parse("Sorry, no.", fallbackTitle: "x") }
        #expect(throws: CallSummaryParser.ParseError.emptyNotes) {
            try CallSummaryParser.parse(#"{"title": "x", "overview": ""}"#, fallbackTitle: "x")
        }
    }
}

@Suite("Post-call prompts")
struct PostCallPromptTests {
    @Test func summaryPromptHasStagesExtrasAndCleanTranscript() throws {
        var config = try #require(try BundledContent.callTypes().first { $0.id == "technical-dev-call" })
        config.postCall = ["summary", "technical_spec", "risk_register", "follow_up_email"]
        let messages = PostCallPrompts.summaryMessages(for: sampleRecord(), config: config)
        #expect(messages.count == 2)
        #expect(messages[0].content.contains("JSON"))
        let user = messages[1].content
        #expect(user.contains("Stages not covered: Budget"))
        #expect(user.contains("- Technical spec:"))
        #expect(user.contains("- Risk Register:"))
        #expect(!user.contains("- Summary:"))
        #expect(user.contains("[00:04] Me: Thanks for making time, Sarah."))
        #expect(user.contains("[01:05] Them: We use Dentally for bookings."))
        #expect(user.components(separatedBy: "We use Dentally").count == 2, "echo line left out")
    }

    @Test func noExtrasMeansEmptySections() {
        let messages = PostCallPrompts.summaryMessages(for: sampleRecord(), config: nil)
        #expect(messages[0].content.contains("\"sections\": []"))
        #expect(messages[1].content.contains("Call type: Sales discovery"))
    }

    @Test func longTranscriptKeepsStartAndEnd() {
        let lines = (0..<400).map { Utterance(speaker: $0.isMultiple(of: 2) ? .me : .them, text: "Line \($0) " + String(repeating: "word ", count: 20), startMs: $0 * 1000, endMs: $0 * 1000 + 900) }
        let text = PostCallPrompts.transcript(sampleRecord(lines: lines), maxCharacters: 10_000)
        #expect(text.count <= 10_100)
        #expect(text.contains("Line 0 "))
        #expect(text.contains("Line 399 "))
        #expect(text.contains("middle of the call left out"))
    }

    @Test func emptyTranscriptSaysSo() {
        #expect(PostCallPrompts.transcript(sampleRecord(lines: [])) == "(no speech was transcribed)")
    }

    @Test func emailPromptUsesNotesAndSender() {
        var record = sampleRecord()
        record.notes = .ready(CallSummary(title: "t", overview: "Discovery call.", actionItems: [.init(owner: "Me", task: "Send summary", due: "Friday")]))
        let messages = PostCallPrompts.emailMessages(for: record, senderName: "Toyo")
        #expect(messages[0].content.contains("Sign off with \"Toyo\""))
        #expect(messages[1].content.contains("- Me: Send summary (Friday)"))
        #expect(PostCallPrompts.emailMessages(for: record, senderName: nil)[0].content.contains("no name after it"))
        #expect(messages[1].content.hasPrefix("Their name: not said on the call"))
        record.notes = .ready(CallSummary(title: "t", contact: "Sarah", overview: "o"))
        #expect(PostCallPrompts.emailMessages(for: record, senderName: nil)[1].content.hasPrefix("Their name: Sarah"))
    }

    @Test func splitsSubjectFromBody() {
        let (subject, body) = PostCallPrompts.splitEmail("Subject: Great to meet you\n\nHi Sarah,\n\nThanks.")
        #expect(subject == "Great to meet you")
        #expect(body == "Hi Sarah,\n\nThanks.")
        let plain = PostCallPrompts.splitEmail("Hi Sarah")
        #expect(plain.subject == nil && plain.body == "Hi Sarah")
    }

    @Test func mailtoEncodesSubjectAndBody() throws {
        let url = try #require(PostCallPrompts.mailtoURL(for: "Subject: Next steps & pricing\n\nHi Sarah,\n£1,200 + support"))
        let text = url.absoluteString
        #expect(text.hasPrefix("mailto:?subject=Next%20steps%20%26%20pricing&body="))
        #expect(text.contains("%2B"))
        #expect(text.contains("%0A"))
        #expect(!text.contains(" "))
    }

    @Test func chatKeepsStablePrefixAndHistory() {
        let record = sampleRecord()
        let history = [ChatMessage(role: .user, text: "What system do they use?"), ChatMessage(role: .assistant, text: "Dentally.")]
        let first = PostCallPrompts.chatMessages(for: record, history: [], question: "Who was on the call?")
        let second = PostCallPrompts.chatMessages(for: record, history: history, question: "Budget?")
        #expect(Array(first.prefix(3)) == Array(second.prefix(3)), "cacheable prefix")
        #expect(second.count == 6)
        #expect(second.last == LLMMessage(.user, "Budget?"))
        #expect(second[3] == LLMMessage(.user, "What system do they use?"))
        #expect(second[4] == LLMMessage(.assistant, "Dentally."))
    }
}

@Suite("Post-call generator")
struct PostCallGeneratorTests {
    static let notes = #"{"title": "Sarah: weekend enquiries", "overview": "Discovery call.", "next_steps": ["Send summary"]}"#

    @Test func summarizeUsesStrongJSONRequest() async throws {
        let llm = ScriptedLLM([Self.notes])
        let (summary, usage) = try await PostCallGenerator(llm: llm).summarize(sampleRecord(), config: nil)
        #expect(summary.title == "Sarah: weekend enquiries")
        #expect(usage?.inputTokens == 100)
        let request = try #require(llm.requests.withLock { $0.first })
        #expect(request.tier == .strong)
        #expect(request.jsonOutput)
    }

    @Test func summarizeRetriesOnceOnBadJSON() async throws {
        let llm = ScriptedLLM(["not json", Self.notes])
        let (summary, usage) = try await PostCallGenerator(llm: llm).summarize(sampleRecord(), config: nil)
        #expect(summary.nextSteps == ["Send summary"])
        #expect(usage?.inputTokens == 200)
        await #expect(throws: CallSummaryParser.ParseError.notJSON) {
            try await PostCallGenerator(llm: ScriptedLLM(["nope", "still nope"])).summarize(sampleRecord(), config: nil)
        }
    }

    @Test func emailIsTrimmedAndEmptyFails() async throws {
        let (email, _) = try await PostCallGenerator(llm: ScriptedLLM(["  Subject: Hi\n\nBody  \n"])).followUpEmail(sampleRecord(), senderName: nil)
        #expect(email == "Subject: Hi\n\nBody")
        await #expect(throws: LLMError.emptyResponse) {
            try await PostCallGenerator(llm: ScriptedLLM(["   "])).followUpEmail(sampleRecord(), senderName: nil)
        }
    }

    @Test func cardTimingIsRelativeToCallStart() {
        let start = Date(timeIntervalSince1970: 1000)
        let card = AdviceCard(label: "L", suggestion: "S", origin: .assist, createdAt: start.addingTimeInterval(12.5))
        let saved = CallRecord.Card(card, callStartedAt: start)
        #expect(saved.atMs == 12_500)
        #expect(saved.origin == "assist")
        #expect(saved.id == card.id)
    }
}
