@preconcurrency import AVFAudio
import Foundation
import OSLog
@preconcurrency import Speech

public enum DictationError: LocalizedError, Equatable {
    case languageUnsupported(String)
    case modelUnavailable
    case noAudioFormat

    public var errorDescription: String? {
        switch self {
        case .languageUnsupported(let id): "On-device dictation doesn't support \(id) on this Mac."
        case .modelUnavailable: "The on-device speech model couldn't be downloaded. Check your connection and try again."
        case .noAudioFormat: "The speech model didn't accept any audio format."
        }
    }
}

/// On-device dictation with SpeechAnalyzer: nothing leaves the Mac. One instance per dictation.
///
/// `onText` receives the finalised text so far plus the volatile tail still being recognised.
public final class OnDeviceDictation: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "dictation")

    public init() {}

    /// Builds a transcriber for `locale` (or the closest supported one) and installs its model if needed.
    public static func makeTranscriber(locale: Locale = .current) async throws -> DictationTranscriber {
        guard let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) else {
            throw DictationError.languageUnsupported(locale.identifier)
        }
        let transcriber = DictationTranscriber(locale: supported, preset: .progressiveLongDictation)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard await AssetInventory.status(forModules: [transcriber]) == .installed else { throw DictationError.modelUnavailable }
        return transcriber
    }

    /// Starts the mic and the analyzer. Call `stop()` to finish and flush the last words.
    public func start(locale: Locale = .current, onText: @escaping @Sendable (_ final: String, _ volatile: String) -> Void) async throws {
        let transcriber = try await Self.makeTranscriber(locale: locale)
        let micFormat = engine.inputNode.outputFormat(forBus: 0)
        guard micFormat.sampleRate > 0 else { throw AudioCaptureError.noInputDevice }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber], considering: micFormat) else {
            throw DictationError.noAudioFormat
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.prepareToAnalyze(in: format)
        self.analyzer = analyzer

        resultsTask = Task {
            var finalText = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        finalText = Self.join(finalText, text)
                        onText(finalText, "")
                    } else {
                        onText(finalText, text)
                    }
                }
            } catch {
                self.log.error("Dictation results ended: \(error.localizedDescription, privacy: .public)")
            }
        }

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        input = continuation
        let converter = BufferConverter(from: micFormat, to: format)
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: micFormat) { buffer, _ in
            if let converted = converter.convert(buffer) { continuation.yield(AnalyzerInput(buffer: converted)) }
        }
        engine.prepare()
        try engine.start()
        try await analyzer.start(inputSequence: stream)
        log.info("Dictation started in \(format, privacy: .public)")
    }

    public func stop() async {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        input?.finish()
        input = nil
        do {
            try await analyzer?.finalizeAndFinishThroughEndOfInput()
        } catch {
            log.error("Finishing dictation failed: \(error.localizedDescription, privacy: .public)")
        }
        await resultsTask?.value
        resultsTask = nil
        analyzer = nil
    }

    /// Transcribes an audio file on device. Used by tests and to check the model works.
    public static func transcribe(file url: URL, locale: Locale = .current) async throws -> String {
        let transcriber = try await makeTranscriber(locale: locale)
        let collector = Task {
            var text = ""
            for try await result in transcriber.results where result.isFinal {
                text = join(text, String(result.text.characters))
            }
            return text
        }
        let file = try AVAudioFile(forReading: url)
        _ = try await SpeechAnalyzer(inputAudioFile: file, modules: [transcriber], finishAfterFile: true)
        return try await collector.value
    }

    static func join(_ a: String, _ b: String) -> String {
        let b = b.trimmingCharacters(in: .whitespaces)
        if a.isEmpty { return b }
        if b.isEmpty { return a }
        return a + " " + b
    }
}

/// Converts mic buffers to the analyzer's format. Runs on the audio thread only.
private final class BufferConverter: @unchecked Sendable {
    private let converter: AVAudioConverter?
    private let output: AVAudioFormat

    init(from input: AVAudioFormat, to output: AVAudioFormat) {
        self.output = output
        converter = input == output ? nil : AVAudioConverter(from: input, to: output)
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let converter else { return buffer }
        let ratio = output.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
        guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: converted, error: &error) { _, inputStatus in
            if supplied {
                inputStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            inputStatus.pointee = .haveData
            return buffer
        }
        return status == .error || converted.frameLength == 0 ? nil : converted
    }
}
