import TacitCore
import Foundation
import OSLog
import Synchronization

public enum AssemblyAIModel: String, CaseIterable, Identifiable, Sendable {
    case universalStreamingEnglish = "universal-streaming-english"
    case universalStreamingMultilingual = "universal-streaming-multilingual"
    case universal36Pro = "universal-3-6-pro"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .universalStreamingEnglish: "Universal Streaming, English (~$0.15/hr per side)"
        case .universalStreamingMultilingual: "Universal Streaming, multilingual (~$0.15/hr per side)"
        case .universal36Pro: "Universal-3.6 Pro (~$0.45/hr per side)"
        }
    }

    public var dollarsPerHour: Double {
        self == .universal36Pro ? 0.45 : 0.15
    }
}

public enum AssemblyAIError: LocalizedError {
    case tokenRequestFailed(Int)
    case closed(code: Int, reason: String)

    public var errorDescription: String? {
        switch self {
        case .tokenRequestFailed(401), .tokenRequestFailed(403):
            "AssemblyAI rejected the API key. Check it in Settings → API Keys."
        case .tokenRequestFailed(402):
            "Your AssemblyAI balance is empty. Top up at assemblyai.com."
        case .tokenRequestFailed(429):
            "AssemblyAI is rate limiting new sessions. Try again in a moment."
        case .tokenRequestFailed(let status) where status >= 500:
            "AssemblyAI is having problems right now (HTTP \(status)). Try again shortly."
        case .tokenRequestFailed(let status):
            "AssemblyAI refused to start a session (HTTP \(status)). Check the API key and account balance."
        case .closed(let code, let reason):
            reason.isEmpty ? "AssemblyAI closed the stream (code \(code))." : "AssemblyAI: \(reason) (code \(code))."
        }
    }
}

/// One AssemblyAI Universal-Streaming v3 session over a WebSocket.
/// Authenticates with a short-lived token so the API key never rides on the long-lived socket.
public final class AssemblyAIStreamingClient: STTStream, @unchecked Sendable {
    public let events: AsyncThrowingStream<STTEvent, Error>
    private let eventContinuation: AsyncThrowingStream<STTEvent, Error>.Continuation

    private let audio: AsyncStream<Data>
    private let audioContinuation: AsyncStream<Data>.Continuation

    private let apiKey: String
    private let model: AssemblyAIModel
    private let session: URLSession
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "assemblyai")

    private let state = Mutex(State())
    private struct State {
        var socket: URLSessionWebSocketTask?
        var clock = AudioClock()
        var finishing = false
        var senderTask: Task<Void, Never>?
        var receiverTask: Task<Void, Never>?
    }

    public func capturedAt(audioMs: Int) -> Date? {
        state.withLock { $0.clock.capturedAt(audioMs: audioMs) }
    }

    /// Debug hook: every raw server message, before parsing. Set before `start()`.
    public var onRawMessage: (@Sendable (String) -> Void)?

    public init(apiKey: String, model: AssemblyAIModel, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.model = model
        self.session = session
        (events, eventContinuation) = AsyncThrowingStream.makeStream()
        (audio, audioContinuation) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(400))
    }

    public static func streamURL(model: AssemblyAIModel, token: String) -> URL {
        var components = URLComponents(string: "wss://streaming.assemblyai.com/v3/ws")!
        var items = [
            URLQueryItem(name: "sample_rate", value: String(PCMFormat.sampleRate)),
            URLQueryItem(name: "encoding", value: "pcm_s16le"),
            URLQueryItem(name: "speech_model", value: model.rawValue),
            URLQueryItem(name: "token", value: token),
        ]
        if model != .universal36Pro {
            items.append(URLQueryItem(name: "format_turns", value: "true"))
        }
        components.queryItems = items
        return components.url!
    }

    public func start() async throws {
        let token = try await fetchToken()
        let socket = session.webSocketTask(with: Self.streamURL(model: model, token: token))
        socket.maximumMessageSize = 1 << 20
        socket.resume()

        let sender = Task { [audio] in
            for await chunk in audio {
                do {
                    try await socket.send(.data(chunk))
                } catch {
                    return  // The receiver reports why the socket failed.
                }
            }
            // Audio finished: ask AssemblyAI to finalise the last turn and close.
            try? await socket.send(.string(#"{"type":"Terminate"}"#))
        }
        let receiver = Task { [weak self] in
            guard let self else { return }
            await self.receiveLoop(socket)
        }

        state.withLock {
            $0.socket = socket
            $0.senderTask = sender
            $0.receiverTask = receiver
        }
    }

    public func send(_ pcm: Data) {
        state.withLock { $0.clock.recordChunk(bytes: pcm.count, at: .now) }
        audioContinuation.yield(pcm)
    }

    public func finish() async {
        let (receiver, alreadyFinishing) = state.withLock { state in
            defer { state.finishing = true }
            return (state.receiverTask, state.finishing)
        }
        guard !alreadyFinishing else { return }
        audioContinuation.finish()

        // Give AssemblyAI a moment to send the final turn and Termination.
        let timeout = Task {
            try? await Task.sleep(for: .seconds(3))
            self.state.withLock { $0.socket }?.cancel(with: .normalClosure, reason: nil)
        }
        await receiver?.value
        timeout.cancel()
        state.withLock { $0.socket }?.cancel(with: .normalClosure, reason: nil)
    }

    private func receiveLoop(_ socket: URLSessionWebSocketTask) async {
        while true {
            do {
                let message = try await socket.receive()
                let data: Data = switch message {
                case .data(let data): data
                case .string(let text): Data(text.utf8)
                @unknown default: Data()
                }
                onRawMessage?(String(decoding: data, as: UTF8.self))
                let event: STTEvent?
                do {
                    event = try AssemblyAIMessage.parse(data)
                } catch {
                    log.error("Unparsed message: \(String(decoding: data.prefix(300), as: UTF8.self), privacy: .public) (\(error.localizedDescription, privacy: .public))")
                    continue
                }
                guard let event else { continue }
                eventContinuation.yield(event)
                if case .terminated = event {
                    eventContinuation.finish()
                    return
                }
            } catch {
                let finishing = state.withLock { $0.finishing }
                if finishing || Task.isCancelled {
                    eventContinuation.finish()
                } else {
                    let reason = socket.closeReason.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                    let closeError: Error = socket.closeCode == .invalid
                        ? error
                        : AssemblyAIError.closed(code: socket.closeCode.rawValue, reason: reason)
                    log.error("Stream ended: \(closeError.localizedDescription, privacy: .public)")
                    eventContinuation.finish(throwing: closeError)
                }
                return
            }
        }
    }

    private func fetchToken() async throws -> String {
        var request = URLRequest(url: URL(string: "https://token.assemblyai.com/v1/token")!)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(#"{"product":"streaming","expires_in_seconds":60}"#.utf8)
        request.timeoutInterval = 10

        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AssemblyAIError.tokenRequestFailed(status) }

        struct TokenResponse: Decodable { let token: String }
        return try JSONDecoder().decode(TokenResponse.self, from: data).token
    }
}
