import TacitCore
import TacitEngine
import TacitProviders
import Foundation
import Testing

/// Streams synthesised speech to AssemblyAI in real time and checks the transcript and latency.
/// Uses the key the app saved in the Keychain (macOS may ask to allow access). Costs well under a cent.
///
///     TACIT_LIVE_TESTS=1 swift test --filter LiveTests
@Suite("AssemblyAI live", .enabled(if: ProcessInfo.processInfo.environment["TACIT_LIVE_TESTS"] == "1"))
struct AssemblyAILiveTests {
    @Test(.timeLimit(.minutes(1)))
    func transcribesSpeechWithAcceptableLatency() async throws {
        let key = try #require(
            try KeychainSecretStore().read(.assemblyAI),
            "Save an AssemblyAI key in Tacit's Settings first."
        )
        let phrase = "To be honest, we have a strict budget for this launch. What would the first month cost?"
        let pcm = try synthesise(phrase)

        let client = AssemblyAIStreamingClient(apiKey: key, model: .universalStreamingEnglish)
        let t0 = Date.now
        if ProcessInfo.processInfo.environment["TACIT_LIVE_VERBOSE"] == "1" {
            client.onRawMessage = { raw in
                print(String(format: "%6.2fs  ", Date.now.timeIntervalSince(t0)) + raw.prefix(260))
            }
        }
        try await client.start()
        print(String(format: "%6.2fs  connected", Date.now.timeIntervalSince(t0)))

        let collector = Task {
            var finals: [String] = []
            var latency = LatencyTracker()
            for try await event in client.events {
                let now = Date.now
                switch event {
                case .final(let text, _, let end):
                    finals.append(text)
                    if let spoken = client.capturedAt(audioMs: end) {
                        latency.record(
                            LatencyTracker.latencyMs(spokenAt: spoken, receivedAt: now), speaker: .them, kind: .final
                        )
                    }
                case .partial(_, let end?):
                    if let spoken = client.capturedAt(audioMs: end) {
                        latency.record(
                            LatencyTracker.latencyMs(spokenAt: spoken, receivedAt: now), speaker: .them, kind: .partial
                        )
                    }
                default: break
                }
            }
            return (finals, latency)
        }

        // Real-time pacing in 50 ms chunks, then 2 s of silence so the turn can end naturally.
        let chunk = PCMFormat.bytes(forMilliseconds: 50)
        let audio = pcm + Data(count: PCMFormat.bytes(forMilliseconds: 2_000))
        // Absolute deadlines so sleep overshoot doesn't make the stream slower than real time.
        let clock = ContinuousClock()
        let streamStart = clock.now
        var offset = 0, index = 0
        while offset < audio.count {
            try await clock.sleep(until: streamStart + .milliseconds(50 * index))
            client.send(audio.subdata(in: offset..<min(offset + chunk, audio.count)))
            offset += chunk
            index += 1
        }
        await client.finish()

        let (finals, latency) = try await collector.value
        let transcript = finals.joined(separator: " ").lowercased()
        print("Transcript: \(finals)")
        if let final = latency.stats(speaker: .them, kind: .final) {
            print("Final latency: median \(final.medianMs) ms, p90 \(final.p90Ms) ms")
        }
        if let partial = latency.stats(speaker: .them, kind: .partial) {
            print("Partial latency: median \(partial.medianMs) ms, p90 \(partial.p90Ms) ms (\(partial.count) samples)")
        }

        #expect(transcript.contains("budget"))
        #expect(transcript.contains("launch"))
        let final = try #require(latency.stats(speaker: .them, kind: .final))
        #expect(final.medianMs < 2_500, "Final transcripts arrive too late for live advice")
    }

    /// 16 kHz mono Int16 PCM from macOS text-to-speech.
    private func synthesise(_ text: String) throws -> Data {
        let url = FileManager.default.temporaryDirectory.appending(path: "cc-live-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }

        let say = Process()
        say.executableURL = URL(fileURLWithPath: "/usr/bin/say")
        say.arguments = ["-o", url.path, "--file-format=WAVE", "--data-format=LEI16@16000", text]
        try say.run()
        say.waitUntilExit()
        #expect(say.terminationStatus == 0)

        return try Self.wavData(try Data(contentsOf: url))
    }

    /// Returns the samples from a WAV file's `data` chunk.
    static func wavData(_ wav: Data) throws -> Data {
        var offset = 12
        while offset + 8 <= wav.count {
            let id = String(decoding: wav[offset..<offset + 4], as: UTF8.self)
            let size = wav[offset + 4..<offset + 8].withUnsafeBytes { Int($0.loadUnaligned(as: UInt32.self).littleEndian) }
            if id == "data" { return wav.subdata(in: offset + 8..<min(offset + 8 + size, wav.count)) }
            offset += 8 + size + size % 2
        }
        throw CocoaError(.fileReadCorruptFile)
    }
}
