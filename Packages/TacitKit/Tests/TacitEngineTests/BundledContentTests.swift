import TacitCore
@testable import TacitEngine
import Foundation
import Testing

@Suite("Bundled call types and fixtures")
struct BundledContentTests {
    @Test func defaultCallTypesDecodeAndValidate() throws {
        let configs = try BundledContent.callTypes()
        #expect(Set(configs.map(\.id)) == ["sales-discovery", "client-onboarding", "technical-dev-call"])
        for config in configs {
            #expect(config.stages.count == 6)
            #expect(!config.triggers.isEmpty)
            #expect(!config.postCall.isEmpty)
        }
    }

    @Test func everyCallTypeHasAFixtureThatTriggersTheGate() throws {
        let gate = TriggerGate()
        for config in try BundledContent.callTypes() {
            let fixture = try #require(try BundledContent.fixture(forCallType: config.id))
            #expect(fixture.utterances.count >= 8)
            let triggered = fixture.utterances.filter { gate.evaluate($0, triggers: config.triggers).shouldAsk }
            #expect(triggered.count >= 3, "\(config.id) fixture should exercise the gate")
        }
    }

    @Test func configRoundTripsThroughSnakeCaseJSON() throws {
        let config = try #require(try BundledContent.callTypes().first)
        let data = try config.encoded()
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("\"done_when\""))
        #expect(text.contains("\"post_call\""))
        #expect(try CallTypeConfig.decode(data) == config)
    }

    @Test func validationRejectsBadConfigs() throws {
        let valid = try #require(try BundledContent.callTypes().first)
        var noStages = valid
        noStages.stages = []
        #expect(throws: CallTypeConfig.ValidationError.self) { try noStages.validate() }

        var duplicateStage = valid
        duplicateStage.stages.append(valid.stages[0])
        #expect(throws: CallTypeConfig.ValidationError.self) { try duplicateStage.validate() }

        let missingGoal = #"{"id": "x", "name": "X", "stages": [{"name": "A", "cover": "", "done_when": ""}]}"#
        #expect(throws: DecodingError.self) { try CallTypeConfig.decode(Data(missingGoal.utf8)) }
    }

    @Test func replayerSchedulesByEndTimeAndSpeed() throws {
        let fixture = TranscriptFixture(title: "t", utterances: [
            Utterance(speaker: .them, text: "b", startMs: 3000, endMs: 5000),
            Utterance(speaker: .me, text: "a", startMs: 0, endMs: 2000),
        ])
        let replayer = TranscriptReplayer(fixture: fixture, speed: 2, finalDelayMs: 1000)
        #expect(replayer.schedule.map(\.atMs) == [1500, 3000])
        #expect(replayer.schedule.map(\.utterance.text) == ["a", "b"])
    }

    @Test func replayerPlaysInOrder() async throws {
        let fixture = TranscriptFixture(title: "t", utterances: [
            Utterance(speaker: .them, text: "second", startMs: 20, endMs: 40),
            Utterance(speaker: .me, text: "first", startMs: 0, endMs: 10),
        ])
        var texts: [String] = []
        for await utterance in TranscriptReplayer(fixture: fixture, speed: 1, finalDelayMs: 0).play() {
            texts.append(utterance.text)
        }
        #expect(texts == ["first", "second"])
    }
}
