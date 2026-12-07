import AVFAudio
import TacitAudio
import TacitCore
import Foundation
import Synchronization
import Testing

@Suite("PCM chunker")
struct PCMChunkerTests {
    /// One second of a 440 Hz tone in the given format.
    private func tone(sampleRate: Double, channels: AVAudioChannelCount, amplitude: Float = 0.5) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels)!
        let frames = AVAudioFrameCount(sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        for channel in 0..<Int(channels) {
            let data = buffer.floatChannelData![channel]
            for i in 0..<Int(frames) {
                data[i] = amplitude * sin(2 * .pi * 440 * Float(i) / Float(sampleRate))
            }
        }
        return buffer
    }

    private func collect(_ buffers: [AVAudioPCMBuffer], flush: Bool = true) -> [Data] {
        let chunks = Mutex<[Data]>([])
        let chunker = PCMChunker(chunkMilliseconds: 50) { data, _ in chunks.withLock { $0.append(data) } }
        // Feed in ~20 ms slices, the way capture callbacks deliver audio.
        for buffer in buffers {
            let slice = AVAudioFrameCount(buffer.format.sampleRate / 50)
            var offset: AVAudioFrameCount = 0
            while offset < buffer.frameLength {
                let count = min(slice, buffer.frameLength - offset)
                let part = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: count)!
                part.frameLength = count
                for channel in 0..<Int(buffer.format.channelCount) {
                    part.floatChannelData![channel].update(
                        from: buffer.floatChannelData![channel] + Int(offset), count: Int(count)
                    )
                }
                chunker.append(part)
                offset += count
            }
        }
        if flush { chunker.flush() }
        return chunks.withLock { $0 }
    }

    @Test(arguments: [(48_000.0, AVAudioChannelCount(1)), (44_100.0, 2), (24_000.0, 1)])
    func convertsToFixed16kChunks(sampleRate: Double, channels: AVAudioChannelCount) {
        let chunks = collect([tone(sampleRate: sampleRate, channels: channels)])
        let chunkBytes = PCMFormat.bytes(forMilliseconds: 50)
        #expect(chunkBytes == 1_600)
        #expect(chunks.allSatisfy { $0.count == chunkBytes })

        // One second in should come out as ~16,000 samples (= 20 chunks), give or take converter latency.
        let samples = chunks.reduce(0) { $0 + $1.count } / PCMFormat.bytesPerSample
        #expect(abs(samples - 16_000) <= 1_600, "got \(samples) samples")
    }

    @Test func levelIsZeroForSilenceAndHighForLoudTone() {
        #expect(PCMChunker.level(of: Data(count: 1_600)) == 0)
        let loud = collect([tone(sampleRate: 16_000, channels: 1, amplitude: 0.9)], flush: false)
        #expect(PCMChunker.level(of: loud[5]) > 0.8)
    }
}

@Suite("Audio app grouping")
struct AudioAppGroupingTests {
    let parents = ["com.google.Chrome", "us.zoom.xos", "com.microsoft.teams2", "com.google"]

    @Test func helperMapsToItsApp() {
        #expect(AudioProcessList.parentBundleID(for: "com.google.Chrome.helper", among: parents) == "com.google.Chrome")
        #expect(AudioProcessList.parentBundleID(for: "us.zoom.xos", among: parents) == "us.zoom.xos")
    }

    @Test func longestPrefixWins() {
        #expect(
            AudioProcessList.parentBundleID(for: "com.google.Chrome.helper.Renderer", among: parents) == "com.google.Chrome"
        )
    }

    @Test func partialNameIsNotAPrefixMatch() {
        #expect(AudioProcessList.parentBundleID(for: "com.google.ChromeBeta", among: ["com.google.Chrome"]) == nil)
        #expect(AudioProcessList.parentBundleID(for: "com.apple.Music", among: parents) == nil)
    }
}
