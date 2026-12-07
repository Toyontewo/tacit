import Foundation

/// What a streaming speech-to-text session reports. Times are milliseconds of audio
/// since that stream's first chunk.
public enum STTEvent: Sendable, Equatable {
    case began(sessionID: String)
    /// Words so far in the current turn; replaced by the next partial or final.
    case partial(text: String, audioEndMs: Int?)
    case final(text: String, audioStartMs: Int, audioEndMs: Int)
    case terminated(audioSeconds: Double?)
}

/// One live transcription session for one audio stream (mic or system).
/// Audio is 16 kHz mono signed 16-bit little-endian PCM.
public protocol STTStream: AnyObject, Sendable {
    var events: AsyncThrowingStream<STTEvent, Error> { get }
    /// Wall-clock time the given audio position was captured (handed to `send`).
    /// Maps the provider's audio timestamps back to real time for latency and call timing.
    func capturedAt(audioMs: Int) -> Date?
    func start() async throws
    /// Non-blocking; chunks are queued and sent in order.
    func send(_ pcm: Data)
    /// Sends remaining audio, asks the provider to finalise, then closes.
    func finish() async
}

public enum PCMFormat {
    public static let sampleRate = 16_000
    public static let bytesPerSample = 2

    public static func bytes(forMilliseconds ms: Int) -> Int {
        sampleRate * ms / 1000 * bytesPerSample
    }
}
