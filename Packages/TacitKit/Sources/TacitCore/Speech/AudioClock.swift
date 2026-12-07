import Foundation

/// Remembers when each audio chunk was captured so an audio position (ms since the stream's
/// first sample) can be turned back into wall-clock time. Keeps a rolling window of chunks.
public struct AudioClock: Sendable {
    private struct Mark { let audioMs: Int; let at: Date }

    private var marks: [Mark] = []
    private var totalBytes = 0
    private let window: Int

    public private(set) var firstChunkAt: Date?

    /// `window` is how many chunks to remember (1,200 × 50 ms = the last minute).
    public init(window: Int = 1_200) {
        self.window = window
    }

    public var audioMs: Int { totalBytes / PCMFormat.bytesPerSample * 1000 / PCMFormat.sampleRate }

    public mutating func recordChunk(bytes: Int, at date: Date) {
        if firstChunkAt == nil { firstChunkAt = date }
        marks.append(Mark(audioMs: audioMs, at: date))
        if marks.count > window { marks.removeFirst(marks.count - window) }
        totalBytes += bytes
    }

    /// When the audio at `audioMs` was captured. Interpolates inside the chunk that contains it.
    public func capturedAt(audioMs position: Int) -> Date? {
        guard let first = firstChunkAt else { return nil }
        guard let mark = marks.last(where: { $0.audioMs <= position }) else {
            // Older than the window, or before the first chunk: fall back to the stream start.
            return first.addingTimeInterval(Double(position) / 1000)
        }
        return mark.at.addingTimeInterval(Double(position - mark.audioMs) / 1000)
    }
}
