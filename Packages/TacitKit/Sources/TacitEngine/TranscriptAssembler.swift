import TacitCore
import Foundation

/// The in-progress line for a speaker, shown greyed out until it finalises.
public struct PartialLine: Equatable, Sendable {
    public var text: String
    public var updatedAt: Date
}

/// Merges events from the mic and system STT streams into one time-ordered transcript.
public struct TranscriptAssembler: Sendable {
    public private(set) var utterances: [Utterance] = []
    public private(set) var partials: [Speaker: PartialLine] = [:]
    private var streamOffsetMs: [Speaker: Int] = [:]
    private var echoDetector = EchoDetector()

    public init() {}

    /// How far into the call each stream's audio clock starts (its first chunk minus call start).
    public mutating func setStreamOffset(_ ms: Int, for speaker: Speaker) {
        streamOffsetMs[speaker] = ms
    }

    /// Applies one event. Returns the utterance when a turn finalises.
    @discardableResult
    public mutating func apply(_ event: STTEvent, from speaker: Speaker, at now: Date = .now) -> Utterance? {
        switch event {
        case .began, .terminated:
            return nil

        case .partial(let text, _):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            partials[speaker] = trimmed.isEmpty ? nil : PartialLine(text: trimmed, updatedAt: now)
            return nil

        case .final(let text, let start, let end):
            partials[speaker] = nil
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return nil }

            let offset = streamOffsetMs[speaker] ?? 0
            var utterance = Utterance(speaker: speaker, text: trimmed, startMs: offset + start, endMs: offset + end)
            insertSorted(&utterance)
            return utterances.first { $0.id == utterance.id }
        }
    }

    /// Adds an already-timed utterance (simulation replay). Returns it as stored.
    @discardableResult
    public mutating func append(_ utterance: Utterance) -> Utterance? {
        let text = utterance.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var copy = utterance
        copy.text = text
        copy.isLikelyEcho = false
        insertSorted(&copy)
        return utterances.first { $0.id == copy.id }
    }

    /// Drops a speaker's grey in-progress line (its stream went away before finalising).
    public mutating func clearPartial(for speaker: Speaker) {
        partials[speaker] = nil
    }

    public mutating func clearPartials() {
        partials = [:]
    }

    public mutating func reset() {
        self = TranscriptAssembler()
    }

    private mutating func insertSorted(_ utterance: inout Utterance) {
        let index = utterances.lastIndex { $0.startMs <= utterance.startMs }.map { $0 + 1 } ?? 0
        utterances.insert(utterance, at: index)
        echoDetector.markEchoes(in: &utterances, around: index)
    }
}
