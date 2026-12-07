@testable import TacitEngine
import Testing

@Suite("Advice JSON parsing")
struct AdviceOutputTests {
    @Test func parsesFullObject() throws {
        let raw = #"{"skip": false, "label": "Budget question", "quoted_line": "How much is it?", "suggestion": "What range did you have in mind?", "highlight_span": "range did you have", "stage_update": ["Pain", "Budget"]}"#
        let output = try AdviceOutput.parse(raw)
        #expect(!output.skip)
        #expect(output.label == "Budget question")
        #expect(output.quotedLine == "How much is it?")
        #expect(output.suggestion == "What range did you have in mind?")
        #expect(output.highlightSpan == "range did you have")
        #expect(output.stagesCovered == ["Pain", "Budget"])
    }

    @Test func toleratesFencesStringStageAndEmptyFields() throws {
        let raw = "```json\n{\"label\": \"\", \"quoted_line\": \"\", \"suggestion\": \" Ask about timing. \", \"stage_update\": \"Rapport\"}\n```"
        let output = try AdviceOutput.parse(raw)
        #expect(output.label == "Suggestion")
        #expect(output.quotedLine == nil)
        #expect(output.suggestion == "Ask about timing.")
        #expect(output.stagesCovered == ["Rapport"])
    }

    @Test func skipNeedsNoSuggestion() throws {
        let output = try AdviceOutput.parse(#"{"skip": true, "stage_update": []}"#)
        #expect(output.skip)
        #expect(output.stagesCovered.isEmpty)
    }

    @Test func rejectsMissingSuggestionAndNonJSON() {
        #expect(throws: AdviceOutput.ParseError.missingSuggestion) {
            try AdviceOutput.parse(#"{"skip": false, "label": "x"}"#)
        }
        #expect(throws: AdviceOutput.ParseError.notJSON) {
            try AdviceOutput.parse("Sure! Here's some advice.")
        }
        #expect(throws: AdviceOutput.ParseError.notJSON) {
            try AdviceOutput.parse(#"{"label": "cut off"#)
        }
    }
}

@Suite("Partial JSON reader")
struct PartialJSONReaderTests {
    @Test func readsStringStillStreaming() {
        let text = #"{"skip": false, "label": "Buyer concern", "suggestion": "What specific bud"#
        #expect(PartialJSONReader.string("label", in: text) == .init(value: "Buyer concern", isComplete: true))
        #expect(PartialJSONReader.string("suggestion", in: text) == .init(value: "What specific bud", isComplete: false))
        #expect(PartialJSONReader.string("highlight_span", in: text) == nil)
    }

    @Test func decodesEscapes() {
        let text = #"{"suggestion": "Say \"yes\" \\ then\nask ét"#
        #expect(PartialJSONReader.string("suggestion", in: text)?.value == "Say \"yes\" \\ then\nask ét")
    }

    @Test func holdsBackHalfEscape() {
        #expect(PartialJSONReader.string("suggestion", in: #"{"suggestion": "abc\"#)?.value == "abc")
        #expect(PartialJSONReader.string("suggestion", in: #"{"suggestion": "abc\u00"#)?.value == "abc")
    }

    @Test func keyWithoutValueYetIsNil() {
        #expect(PartialJSONReader.string("label", in: #"{"label""#) == nil)
        #expect(PartialJSONReader.string("label", in: #"{"label": "#) == nil)
    }

    @Test func readsBools() {
        #expect(PartialJSONReader.bool("skip", in: #"{"skip": true"#) == true)
        #expect(PartialJSONReader.bool("skip", in: #"{"skip":false,"#) == false)
        #expect(PartialJSONReader.bool("skip", in: #"{"skip": tr"#) == nil)
    }
}
