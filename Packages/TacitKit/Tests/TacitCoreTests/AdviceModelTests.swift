import TacitCore
import Foundation
import Testing

@Suite("Advice card")
struct AdviceCardTests {
    @Test func highlightIsFoundCaseInsensitively() throws {
        let text = "What specific budget range are you working with for this launch?"
        let range = try #require(AdviceCard.highlightRange(of: "Budget Range Are You Working With", in: text))
        #expect(text[range] == "budget range are you working with")
    }

    @Test func missingOrBlankHighlightGivesNil() {
        #expect(AdviceCard.highlightRange(of: nil, in: "anything") == nil)
        #expect(AdviceCard.highlightRange(of: "  ", in: "anything") == nil)
        #expect(AdviceCard.highlightRange(of: "absent", in: "anything") == nil)
    }

    @Test func displayTimeScalesWithLengthWithinBounds() {
        let short = AdviceCard(label: "x", suggestion: "Ask about timing.", origin: .preview)
        #expect(short.displaySeconds == 8)

        let long = AdviceCard(
            label: "x", quotedLine: String(repeating: "word ", count: 20),
            suggestion: String(repeating: "word ", count: 30), origin: .preview
        )
        #expect(long.displaySeconds > 8 && long.displaySeconds <= 20)

        let huge = AdviceCard(label: "x", suggestion: String(repeating: "word ", count: 200), origin: .preview)
        #expect(huge.displaySeconds == 20)
    }
}

@Suite("Stage progress")
struct StageProgressTests {
    @Test func startsAtFirstStage() {
        let progress = StageProgress(stages: ["Rapport", "Pain", "Budget"])
        #expect(progress.currentIndex == 0)
        #expect(progress.state(at: 0) == .current)
        #expect(progress.state(at: 1) == .upcoming)
        #expect(progress.counter == "0/3")
    }

    @Test func coveringMovesCurrentToFirstUncovered() {
        var progress = StageProgress(stages: ["Rapport", "Pain", "Budget"])
        progress.markCovered(0)
        #expect(progress.currentIndex == 1)
        // Covering out of order (budget came up early) leaves the gap as current.
        progress.markCovered(2)
        #expect(progress.currentIndex == 1)
        #expect(progress.state(at: 2) == .done)
        #expect(progress.counter == "2/3")
    }

    @Test func coveringByNameIgnoresCaseAndRejectsUnknown() {
        var progress = StageProgress(stages: ["Current situation", "Budget"])
        let matched = progress.markCovered(named: "budget")
        let unknown = progress.markCovered(named: "Pricing")
        #expect(matched)
        #expect(!unknown)
        #expect(progress.completed == [1])
    }

    @Test func allDoneHasNoCurrent() {
        var progress = StageProgress(stages: ["A", "B"])
        progress.markCovered(0)
        progress.markCovered(1)
        #expect(progress.currentIndex == nil)
    }

    @Test func toggleUndoesAndOutOfRangeIsIgnored() {
        var progress = StageProgress(stages: ["A", "B"])
        progress.toggle(0)
        progress.toggle(0)
        progress.toggle(9)
        progress.markCovered(9)
        #expect(progress.completed.isEmpty)
    }
}
