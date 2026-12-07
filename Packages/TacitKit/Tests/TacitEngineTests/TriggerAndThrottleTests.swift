import TacitCore
@testable import TacitEngine
import Foundation
import Testing

private func them(_ text: String, echo: Bool = false) -> Utterance {
    Utterance(speaker: .them, text: text, startMs: 0, endMs: 1000, isLikelyEcho: echo)
}

private let triggers = [
    CallTypeConfig.Trigger(id: "budget", label: "Budget question", when: "", respond: "", cues: ["cost", "how much"]),
    CallTypeConfig.Trigger(id: "boss", label: "Boss", when: "", respond: "", cues: ["my boss"]),
]

@Suite("Trigger gate")
struct TriggerGateTests {
    let gate = TriggerGate()

    @Test func ignoresOwnLinesAndEchoes() {
        #expect(!gate.evaluate(Utterance(speaker: .me, text: "How much does it cost?", startMs: 0, endMs: 1), triggers: triggers).shouldAsk)
        #expect(!gate.evaluate(them("How much does it cost?", echo: true), triggers: triggers).shouldAsk)
    }

    @Test func cueMatchesWholeWordsOnly() {
        let hit = gate.evaluate(them("What would it cost us"), triggers: triggers)
        #expect(hit.shouldAsk)
        #expect(hit.matchedTriggers == ["budget"])
        #expect(!gate.evaluate(them("I love that costume idea"), triggers: triggers).shouldAsk)
    }

    @Test func cueFiresEvenOnShortLines() {
        #expect(gate.evaluate(them("Ask my boss."), triggers: triggers).matchedTriggers == ["boss"])
    }

    @Test func questionsGoThrough() {
        #expect(gate.evaluate(them("Is this something you've done before?"), triggers: []).reason == "question")
        #expect(gate.evaluate(them("Can you send me some examples later"), triggers: []).reason == "question")
    }

    @Test func smallTalkAndShortLinesAreFiltered() {
        #expect(gate.evaluate(them("Yeah sure."), triggers: []).reason == "too short")
        #expect(gate.evaluate(them("Sounds good, that works for me."), triggers: []).reason == "small talk")
    }

    @Test func longStatementsGoThrough() {
        let long = them("So our team spends most of Monday copying leads from the spreadsheet into the CRM and fixing typos")
        #expect(gate.evaluate(long, triggers: []).reason == "substantial")
    }
}

@Suite("Advice throttle")
struct AdviceThrottleTests {
    @Test func enforcesMinimumGap() {
        var throttle = AdviceThrottle(minimumGap: 9)
        let t0 = Date(timeIntervalSince1970: 1000)
        #expect(throttle.allowsAutomatic(at: t0))
        throttle.recordShown("Ask about budget.", at: t0)
        #expect(!throttle.allowsAutomatic(at: t0.addingTimeInterval(8.9)))
        #expect(throttle.allowsAutomatic(at: t0.addingTimeInterval(9)))
    }

    @Test func detectsNearDuplicates() {
        var throttle = AdviceThrottle()
        throttle.recordShown("What specific budget range are you working with for this launch?", at: .now)
        #expect(throttle.isDuplicate("What budget range are you working with for the launch?"))
        #expect(!throttle.isDuplicate("Who else needs to sign off before you decide?"))
    }

    @Test func remembersOnlyRecentSuggestions() {
        var throttle = AdviceThrottle(memory: 2)
        for text in ["alpha bravo charlie", "delta echo foxtrot", "golf hotel india"] {
            throttle.recordShown(text, at: .now)
        }
        #expect(throttle.recent == ["delta echo foxtrot", "golf hotel india"])
        #expect(!throttle.isDuplicate("alpha bravo charlie"))
    }
}
