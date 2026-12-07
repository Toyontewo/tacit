@preconcurrency import AVFAudio
import Foundation
import OSLog

public enum AudioCaptureError: LocalizedError, Equatable {
    case noInputDevice
    case coreAudio(String, OSStatus)
    case appNotPlayingAudio(String)

    public var errorDescription: String? {
        switch self {
        case .noInputDevice:
            "No microphone is available."
        case .coreAudio(let step, let status):
            "\(step) failed (Core Audio error \(status))."
        case .appNotPlayingAudio(let name):
            "\(name) isn't producing audio yet. Join the call first, or capture all system audio."
        }
    }
}

/// Captures the default microphone. Optional voice processing removes the other side's
/// voice when it plays through the speakers (echo cancellation).
public final class MicCapture: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private let echoCancellation: Bool
    private var chunker: PCMChunker?
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "mic")

    public private(set) var echoCancellationActive = false

    public init(echoCancellation: Bool) {
        self.echoCancellation = echoCancellation
    }

    public func start(onChunk: @escaping PCMChunker.ChunkHandler) throws {
        let input = engine.inputNode

        if echoCancellation {
            do {
                try input.setVoiceProcessingEnabled(true)
                // Keep the other side at normal volume while voice processing runs.
                input.voiceProcessingOtherAudioDuckingConfiguration = .init(
                    enableAdvancedDucking: false, duckingLevel: .min
                )
                echoCancellationActive = true
            } catch {
                log.error("Voice processing unavailable: \(error.localizedDescription, privacy: .public)")
            }
        }

        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw AudioCaptureError.noInputDevice }

        let chunker = PCMChunker(onChunk: onChunk)
        self.chunker = chunker
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
            chunker.append(buffer)
        }

        engine.prepare()
        do {
            try engine.start()
        } catch where echoCancellationActive {
            // Voice processing fails on some device combinations; a working mic matters more.
            log.error("Start with voice processing failed, retrying without: \(error.localizedDescription, privacy: .public)")
            input.removeTap(onBus: 0)
            try? input.setVoiceProcessingEnabled(false)
            echoCancellationActive = false
            let plainFormat = input.outputFormat(forBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: plainFormat) { buffer, _ in
                chunker.append(buffer)
            }
            engine.prepare()
            try engine.start()
        }
        log.info("Mic started: \(format, privacy: .public), echo cancellation: \(self.echoCancellationActive)")
    }

    public func stop() {
        guard engine.isRunning || chunker != nil else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        chunker?.flush()
        chunker = nil
    }
}
