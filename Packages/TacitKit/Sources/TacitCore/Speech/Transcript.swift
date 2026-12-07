import Foundation

/// Who said it. Mic audio is always `me`; system (meeting app) audio is always `them`.
public enum Speaker: String, Codable, Sendable, CaseIterable {
    case me
    case them

    public var label: String {
        switch self {
        case .me: "You"
        case .them: "Them"
        }
    }
}

/// One finalised turn of speech, timed relative to the start of the call.
public struct Utterance: Identifiable, Codable, Sendable, Equatable {
    public var id: UUID
    public var speaker: Speaker
    public var text: String
    public var startMs: Int
    public var endMs: Int
    /// The mic picked up the other side through the speakers. Hidden from advice, kept for debugging.
    public var isLikelyEcho: Bool

    public init(
        id: UUID = UUID(), speaker: Speaker, text: String, startMs: Int, endMs: Int, isLikelyEcho: Bool = false
    ) {
        self.id = id
        self.speaker = speaker
        self.text = text
        self.startMs = startMs
        self.endMs = endMs
        self.isLikelyEcho = isLikelyEcho
    }

    enum CodingKeys: String, CodingKey { case id, speaker, text, startMs, endMs, isLikelyEcho }

    /// `id` and `isLikelyEcho` are optional so fixtures can be written by hand.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        speaker = try c.decode(Speaker.self, forKey: .speaker)
        text = try c.decode(String.self, forKey: .text)
        startMs = try c.decode(Int.self, forKey: .startMs)
        endMs = try c.decode(Int.self, forKey: .endMs)
        isLikelyEcho = try c.decodeIfPresent(Bool.self, forKey: .isLikelyEcho) ?? false
    }
}

/// A saved transcript used to replay calls through the pipeline (simulation mode, tests).
public struct TranscriptFixture: Codable, Sendable, Equatable {
    public var version: Int
    public var title: String
    public var createdAt: Date
    public var utterances: [Utterance]

    public init(title: String, createdAt: Date = .now, utterances: [Utterance]) {
        self.version = 1
        self.title = title
        self.createdAt = createdAt
        self.utterances = utterances
    }

    public static func decode(_ data: Data) throws -> TranscriptFixture {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(TranscriptFixture.self, from: data)
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
