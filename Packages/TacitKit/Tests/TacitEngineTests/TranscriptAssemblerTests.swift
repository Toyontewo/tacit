import TacitCore
import TacitEngine
import Foundation
import Testing

@Suite("Transcript assembler")
struct TranscriptAssemblerTests {
    @Test func partialsAreReplacedThenClearedByFinal() {
        var assembler = TranscriptAssembler()
        assembler.apply(.partial(text: "what's the", audioEndMs: 400), from: .them)
        assembler.apply(.partial(text: "what's the budget", audioEndMs: 900), from: .them)
        #expect(assembler.partials[.them]?.text == "what's the budget")

        let final = assembler.apply(.final(text: "What's the budget?", audioStartMs: 0, audioEndMs: 1000), from: .them)
        #expect(final?.text == "What's the budget?")
        #expect(assembler.partials[.them] == nil)
        #expect(assembler.utterances.count == 1)
    }

    @Test func emptyFinalsAreDropped() {
        var assembler = TranscriptAssembler()
        #expect(assembler.apply(.final(text: "  ", audioStartMs: 0, audioEndMs: 10), from: .me) == nil)
        #expect(assembler.utterances.isEmpty)
    }

    @Test func streamOffsetsPlaceBothSidesOnTheCallTimeline() {
        var assembler = TranscriptAssembler()
        assembler.setStreamOffset(0, for: .me)
        assembler.setStreamOffset(1_500, for: .them)  // system stream started 1.5 s after the mic

        let them = assembler.apply(.final(text: "Hello there", audioStartMs: 500, audioEndMs: 1_200), from: .them)
        #expect(them?.startMs == 2_000)
        #expect(them?.endMs == 2_700)
    }

    @Test func utterancesStayInTimeOrderWhenFinalsArriveLate() {
        var assembler = TranscriptAssembler()
        assembler.apply(.final(text: "second", audioStartMs: 5_000, audioEndMs: 6_000), from: .me)
        assembler.apply(.final(text: "first", audioStartMs: 1_000, audioEndMs: 4_000), from: .them)
        assembler.apply(.final(text: "third", audioStartMs: 7_000, audioEndMs: 8_000), from: .them)
        #expect(assembler.utterances.map(\.text) == ["first", "second", "third"])
    }

    @Test func micEchoOfTheOtherSideIsFlagged() {
        var assembler = TranscriptAssembler()
        assembler.apply(
            .final(text: "We have a strict budget this quarter", audioStartMs: 1_000, audioEndMs: 3_000), from: .them
        )
        let echo = assembler.apply(
            .final(text: "we have a strict budget this quarter", audioStartMs: 1_200, audioEndMs: 3_100), from: .me
        )
        #expect(echo?.isLikelyEcho == true)
        #expect(assembler.utterances.first { $0.speaker == .them }?.isLikelyEcho == false)
    }

    @Test func echoIsFlaggedEvenWhenTheMicFinalArrivesFirst() {
        var assembler = TranscriptAssembler()
        assembler.apply(.final(text: "Can you send the proposal Friday", audioStartMs: 1_100, audioEndMs: 2_500), from: .me)
        assembler.apply(.final(text: "Can you send the proposal Friday?", audioStartMs: 1_000, audioEndMs: 2_400), from: .them)
        #expect(assembler.utterances.first { $0.speaker == .me }?.isLikelyEcho == true)
    }
}

@Suite("Echo detector")
struct EchoDetectorTests {
    let detector = EchoDetector()

    @Test func differentSentencesAreNotEcho() {
        #expect(!detector.isSimilar("What's your budget for the launch", "We have about twenty thousand"))
    }

    @Test func shortRepliesAreNeverJudged() {
        #expect(!detector.isSimilar("yeah okay", "yeah okay"))
    }

    @Test func farApartLinesAreNotCompared() {
        var utterances = [
            Utterance(speaker: .them, text: "Let me check with my boss first", startMs: 0, endMs: 2_000),
            Utterance(speaker: .me, text: "Let me check with my boss first", startMs: 60_000, endMs: 62_000),
        ]
        detector.markEchoes(in: &utterances, around: 1)
        #expect(utterances[1].isLikelyEcho == false)
    }
}

@Suite("Latency tracker")
struct LatencyTrackerTests {
    @Test func latencyIsReceivedMinusSpoken() {
        let spoken = Date(timeIntervalSince1970: 1_000)
        #expect(LatencyTracker.latencyMs(spokenAt: spoken, receivedAt: spoken.addingTimeInterval(0.75)) == 750)
    }

    @Test func medianAndP90() throws {
        var tracker = LatencyTracker()
        for ms in [100, 200, 300, 400, 500, 600, 700, 800, 900, 1_000] {
            tracker.record(ms, speaker: .them, kind: .final)
        }
        let stats = try #require(tracker.stats(speaker: .them, kind: .final))
        #expect(stats.medianMs == 600)
        #expect(stats.p90Ms == 1_000)
        #expect(stats.count == 10)
        #expect(tracker.stats(speaker: .me, kind: .final) == nil)
    }

    @Test func negativeSamplesAreIgnoredAndCapacityIsBounded() throws {
        var tracker = LatencyTracker(capacity: 3)
        tracker.record(-50, speaker: .me, kind: .partial)
        for ms in [10, 20, 30, 40] { tracker.record(ms, speaker: .me, kind: .partial) }
        let stats = try #require(tracker.stats(speaker: .me, kind: .partial))
        #expect(stats.count == 3)
        #expect(stats.medianMs == 30)
    }
}

@Suite("Transcript fixture")
struct TranscriptFixtureTests {
    @Test func roundTrips() throws {
        let fixture = TranscriptFixture(
            title: "Discovery call",
            createdAt: Date(timeIntervalSince1970: 1_765_000_000),
            utterances: [Utterance(speaker: .them, text: "What does it cost?", startMs: 0, endMs: 1_200)]
        )
        let decoded = try TranscriptFixture.decode(try fixture.encoded())
        #expect(decoded == fixture)
    }
}
