@preconcurrency import AVFAudio
import TacitCore
import Foundation
import Synchronization

/// Converts any incoming audio to 16 kHz mono Int16 and emits fixed-size chunks.
/// `append` must be called from one thread at a time (each capture uses its own queue).
public final class PCMChunker: @unchecked Sendable {
    public typealias ChunkHandler = @Sendable (_ pcm: Data, _ level: Float) -> Void

    public static let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: Double(PCMFormat.sampleRate), channels: 1, interleaved: true
    )!

    private let chunkBytes: Int
    private let onChunk: ChunkHandler
    private var converter: AVAudioConverter?
    private var sourceFormat: AVAudioFormat?
    private var pending = Data()

    public init(chunkMilliseconds: Int = 50, onChunk: @escaping ChunkHandler) {
        self.chunkBytes = PCMFormat.bytes(forMilliseconds: chunkMilliseconds)
        self.onChunk = onChunk
    }

    public func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0, let converter = converter(for: buffer.format) else { return }

        let ratio = Self.targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: Self.targetFormat, frameCapacity: capacity) else { return }

        var delivered = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, inputStatus in
            if delivered {
                inputStatus.pointee = .noDataNow
                return nil
            }
            delivered = true
            inputStatus.pointee = .haveData
            return buffer
        }
        guard status != .error, output.frameLength > 0, let samples = output.int16ChannelData?[0] else { return }

        pending.append(Data(bytes: samples, count: Int(output.frameLength) * PCMFormat.bytesPerSample))
        emitFullChunks()
    }

    /// Emits whatever is left, padded with silence to a full chunk.
    public func flush() {
        guard !pending.isEmpty else { return }
        pending.append(Data(count: chunkBytes - pending.count % chunkBytes))
        emitFullChunks()
    }

    private func emitFullChunks() {
        while pending.count >= chunkBytes {
            let chunk = pending.prefix(chunkBytes)
            pending.removeFirst(chunkBytes)
            onChunk(Data(chunk), Self.level(of: chunk))
        }
    }

    private func converter(for format: AVAudioFormat) -> AVAudioConverter? {
        if let converter, sourceFormat == format { return converter }
        let made = AVAudioConverter(from: format, to: Self.targetFormat)
        made?.downmix = true
        converter = made
        sourceFormat = format
        return made
    }

    /// Loudness from 0 (silence, -60 dBFS or below) to 1 (full scale), for level meters.
    public static func level(of pcm: Data) -> Float {
        let count = pcm.count / PCMFormat.bytesPerSample
        guard count > 0 else { return 0 }
        let sumSquares = pcm.withUnsafeBytes { raw -> Double in
            raw.bindMemory(to: Int16.self).reduce(0.0) { sum, sample in
                let value = Double(Int16(littleEndian: sample)) / Double(Int16.max)
                return sum + value * value
            }
        }
        let rms = (sumSquares / Double(count)).squareRoot()
        guard rms > 0 else { return 0 }
        let db = 20 * log10(rms)
        return Float(max(0, min(1, (db + 60) / 60)))
    }
}
