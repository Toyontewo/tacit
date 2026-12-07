import TacitCore
import Foundation
import Testing

@Suite("Audio clock")
struct AudioClockTests {
    let t0 = Date(timeIntervalSince1970: 1_000)
    let chunk = PCMFormat.bytes(forMilliseconds: 50)

    @Test func emptyClockHasNoTime() {
        #expect(AudioClock().capturedAt(audioMs: 0) == nil)
    }

    @Test func realTimeChunksMapLinearly() throws {
        var clock = AudioClock()
        for i in 0..<20 { clock.recordChunk(bytes: chunk, at: t0.addingTimeInterval(Double(i) * 0.05)) }
        #expect(clock.audioMs == 1_000)
        let at = try #require(clock.capturedAt(audioMs: 525))
        #expect(abs(at.timeIntervalSince(t0) - 0.525) < 0.0001)
    }

    /// Audio buffered while the socket connects is captured in real time even if sent in a burst.
    @Test func gapsInCaptureAreRespected() throws {
        var clock = AudioClock()
        clock.recordChunk(bytes: chunk, at: t0)
        clock.recordChunk(bytes: chunk, at: t0.addingTimeInterval(2))  // capture paused 2 s
        let at = try #require(clock.capturedAt(audioMs: 60))
        #expect(abs(at.timeIntervalSince(t0) - 2.01) < 0.0001)
    }

    @Test func positionsOlderThanTheWindowFallBackToStreamStart() throws {
        var clock = AudioClock(window: 2)
        for i in 0..<10 { clock.recordChunk(bytes: chunk, at: t0.addingTimeInterval(Double(i) * 0.05)) }
        let at = try #require(clock.capturedAt(audioMs: 100))
        #expect(abs(at.timeIntervalSince(t0) - 0.1) < 0.0001)
    }
}
