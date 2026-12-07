import TacitCore
import TacitProviders
import Foundation
import Testing

@Suite("AssemblyAI messages")
struct AssemblyAIMessageTests {
    private func parse(_ json: String) throws -> STTEvent? {
        try AssemblyAIMessage.parse(Data(json.utf8))
    }

    @Test func begin() throws {
        let event = try parse(#"{"type":"Begin","id":"abc","expires_at":1772570132}"#)
        #expect(event == .began(sessionID: "abc"))
    }

    @Test func partialIncludesInFlightWords() throws {
        let event = try parse("""
        {"type":"Turn","turn_order":0,"end_of_turn":false,"turn_is_formatted":false,"transcript":"what",
         "words":[{"text":"what","start":0,"end":200,"confidence":0.9,"word_is_final":true},
                  {"text":"budget","start":250,"end":600,"confidence":0.6,"word_is_final":false}]}
        """)
        #expect(event == .partial(text: "what budget", audioEndMs: 600))
    }

    @Test func unformattedEndOfTurnIsSkippedSoTurnsCountOnce() throws {
        let unformatted = try parse("""
        {"type":"Turn","turn_order":1,"end_of_turn":true,"turn_is_formatted":false,"transcript":"what budget",
         "words":[{"text":"what","start":0,"end":200,"confidence":0.9,"word_is_final":true}]}
        """)
        #expect(unformatted == nil)

        let formatted = try parse("""
        {"type":"Turn","turn_order":1,"end_of_turn":true,"turn_is_formatted":true,"transcript":"What budget?",
         "words":[{"text":"What","start":120,"end":300,"confidence":0.9,"word_is_final":true},
                  {"text":"budget?","start":320,"end":800,"confidence":0.9,"word_is_final":true}]}
        """)
        #expect(formatted == .final(text: "What budget?", audioStartMs: 120, audioEndMs: 800))
    }

    @Test func termination() throws {
        let event = try parse(#"{"type":"Termination","audio_duration_seconds":12.5,"session_duration_seconds":13}"#)
        #expect(event == .terminated(audioSeconds: 12.5))
    }

    @Test func unknownTypesAreIgnored() throws {
        #expect(try parse(#"{"type":"SpeechStarted","timestamp":100}"#) == nil)
    }

    @Test func streamURLCarriesTokenAndModel() throws {
        let url = AssemblyAIStreamingClient.streamURL(model: .universalStreamingEnglish, token: "t0k")
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
        #expect(url.host() == "streaming.assemblyai.com")
        #expect(query["sample_rate"] == "16000")
        #expect(query["speech_model"] == "universal-streaming-english")
        #expect(query["format_turns"] == "true")
        #expect(query["token"] == "t0k")

        let pro = AssemblyAIStreamingClient.streamURL(model: .universal36Pro, token: "x")
        #expect(pro.query()?.contains("format_turns") == false)
    }
}

@Suite("AssemblyAI closing turn")
struct AssemblyAIClosingTurnTests {
    @Test func emptyEndOfTurnOnTerminateIsIgnored() throws {
        let json = #"{"turn_order":1,"turn_is_formatted":true,"end_of_turn":true,"transcript":"","words":[],"utterance":"","type":"Turn"}"#
        #expect(try AssemblyAIMessage.parse(Data(json.utf8)) == nil)
    }
}
