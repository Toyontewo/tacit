import TacitCore
@testable import TacitEngine
import Foundation
import Testing

@Suite("Post-call export")
struct PostCallExportTests {
    let london = TimeZone(identifier: "Europe/London")!
    let startedAt = Date(timeIntervalSince1970: 1_796_565_901)

    @Test func exportsCompleteCallAndExcludesEchoes() {
        let summary = CallSummary(title: "Summary", overview: "They need faster lead replies.", keyMoments: ["Discussed response times"], decisions: ["Start with forms"], concerns: ["Privacy review needed"], actionItems: [.init(owner: "Me", task: "Send the one-page summary", due: "Friday")], nextSteps: ["Book a technical call"], sections: [.init(title: "Technical spec", items: ["Use a webhook"])])
        var record = makeRecord(notes: .ready(summary), durationMs: 1_860_000)
        record.isSimulated = true
        record.followUpEmail = "Hello Sarah,\n\nThanks for your time."
        record.cards = [.init(label: "Objection: price", suggestion: "Ask about the current follow-up process", origin: "automatic", atMs: 192_000, actedOn: true)]
        record.stages = ["Rapport", "Budget"]
        record.stagesCovered = ["Rapport"]
        record.utterances = [.init(speaker: .me, text: "Hello", startMs: 4_000, endMs: 5_000), .init(speaker: .them, text: "echo", startMs: 9_000, endMs: 10_000, isLikelyEcho: true)]
        let markdown = CallMarkdownExporter.markdown(for: record, timeZone: london)
        for expected in ["# Sarah, Smile Dental", "- **Date:** 06-12-2026 14:05", "- **Duration:** 31 min", "- **Simulated:** yes", "## Key moments", "## Decisions", "## Concerns", "## Action items", "(due Friday)", "## Next steps", "## Technical spec", "> Hello Sarah,", ">", "✓ used", "- [x] Rapport", "**[00:04] You:** Hello"] { #expect(markdown.contains(expected)) }
        #expect(!markdown.contains("echo"))
    }

    @Test func exportsPendingFailedAndOmitsEmptyLists() {
        let pending = CallMarkdownExporter.markdown(for: makeRecord(notes: .pending), timeZone: london)
        #expect(pending.contains("_Notes not generated yet._"))
        let failed = CallMarkdownExporter.markdown(for: makeRecord(notes: .failed("offline")), timeZone: london)
        #expect(failed.contains("_Notes failed: offline_"))
        let empty = CallMarkdownExporter.markdown(for: makeRecord(notes: .ready(.init(title: "x", overview: "Ready."))), timeZone: london)
        #expect(!empty.contains("## Key moments"))
        #expect(!empty.contains("## Action items"))
    }

    @Test func formatsDurationsTimestampsAndSafeNames() {
        #expect(CallMarkdownExporter.markdown(for: makeRecord(durationMs: 59_999), timeZone: london).contains("**Duration:** <1 min"))
        #expect(CallMarkdownExporter.markdown(for: makeRecord(durationMs: 3_900_000), timeZone: london).contains("**Duration:** 1 h 05 min"))
        var record = makeRecord(title: "Sarah / Smile: Dental?\nNotes")
        record.utterances = [.init(speaker: .them, text: "Long call", startMs: 3_661_000, endMs: 3_662_000)]
        #expect(CallMarkdownExporter.markdown(for: record, timeZone: london).contains("[01:01:01]"))
        #expect(CallMarkdownExporter.fileName(for: record, timeZone: london) == "06-12-2026 Sarah Smile Dental Notes.md")
    }

    @Test func detectsAdviceUsageWithinWindowAndGracePeriod() {
        let card = CallRecord.Card(label: "x", suggestion: "Ask about current follow-up process", origin: "automatic", atMs: 10_000)
        let used = AdviceUsageDetector.mark([card], transcript: [.init(speaker: .me, text: "Tell me about your current follow-up process", startMs: 9_000, endMs: 12_000)])
        #expect(used[0].actedOn == true)
        #expect(AdviceUsageDetector.mark([card], transcript: [.init(speaker: .me, text: "current follow-up process", startMs: 41_000, endMs: 42_000)])[0].actedOn == false)
        #expect(AdviceUsageDetector.mark([card], transcript: [.init(speaker: .them, text: "current follow-up process", startMs: 11_000, endMs: 12_000)])[0].actedOn == false)
        #expect(AdviceUsageDetector.mark([card], transcript: [.init(speaker: .me, text: "current process", startMs: 11_000, endMs: 12_000)])[0].actedOn == false)
        var preview = card; preview.origin = "preview"
        #expect(AdviceUsageDetector.mark([preview], transcript: [.init(speaker: .me, text: "current follow-up process", startMs: 11_000, endMs: 12_000)])[0].actedOn == false)
    }

    @Test func similarityUsesStemsAndDropsStopwords() {
        #expect(AdviceUsageDetector.similarity(suggestion: "You are sending proposals and following leads", said: "Send proposal then follow the lead") > 0.7)
        #expect(AdviceUsageDetector.similarity(suggestion: "the and you to", said: "the and you") == 0)
    }

    private func makeRecord(title: String = "Sarah, Smile Dental", notes: CallRecord.Notes = .pending, durationMs: Int = 60_000) -> CallRecord {
        CallRecord(title: title, callTypeID: "sales", callTypeName: "Sales discovery", startedAt: startedAt, durationMs: durationMs, utterances: [], notes: notes)
    }
}
