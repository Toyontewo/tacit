import TacitCore
import Foundation

/// Parses AssemblyAI Universal-Streaming v3 server messages into `STTEvent`s.
public enum AssemblyAIMessage {
    private struct Envelope: Decodable {
        let type: String
        let id: String?
        let transcript: String?
        let end_of_turn: Bool?
        let turn_is_formatted: Bool?
        let words: [Word]?
        let audio_duration_seconds: Double?
    }

    private struct Word: Decodable {
        let text: String
        let start: Int
        let end: Int
        let word_is_final: Bool?
    }

    /// Returns nil for messages the app doesn't act on.
    ///
    /// With `format_turns=true`, Universal-Streaming sends two end-of-turn messages per turn:
    /// unformatted first, then formatted. Only the formatted one becomes a `final`, so each
    /// turn is counted once. Universal-3.x Pro always sends `turn_is_formatted == end_of_turn`.
    public static func parse(_ data: Data) throws -> STTEvent? {
        let message = try JSONDecoder().decode(Envelope.self, from: data)
        switch message.type {
        case "Begin":
            return .began(sessionID: message.id ?? "")

        case "Turn":
            let words = message.words ?? []
            if message.end_of_turn == true {
                guard message.turn_is_formatted == true else { return nil }
                let text = message.transcript ?? words.map(\.text).joined(separator: " ")
                // AssemblyAI closes with an empty turn on Terminate; it carries no speech.
                guard !words.isEmpty, !text.isEmpty else { return nil }
                return .final(text: text, audioStartMs: words.first?.start ?? 0, audioEndMs: words.last?.end ?? 0)
            }
            // `transcript` holds only finalised words; `words` also has the in-flight ones.
            let partial = words.isEmpty ? (message.transcript ?? "") : words.map(\.text).joined(separator: " ")
            return .partial(text: partial, audioEndMs: words.last?.end)

        case "Termination":
            return .terminated(audioSeconds: message.audio_duration_seconds)

        default:
            return nil
        }
    }
}
