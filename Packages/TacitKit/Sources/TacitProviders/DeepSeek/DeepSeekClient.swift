import TacitCore
import Foundation
import OSLog

/// DeepSeek models the app can use. Ids from https://api-docs.deepseek.com.
public enum DeepSeekModel: String, CaseIterable, Identifiable, Sendable {
    case flash = "deepseek-flash"
    case v4Pro = "deepseek-v4-pro"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .flash: "DeepSeek Flash (fastest)"
        case .v4Pro: "DeepSeek V4 Pro (stronger, slower)"
        }
    }
}

/// OpenAI-compatible chat completions client for DeepSeek, streaming over SSE.
/// Thinking mode is always off: live advice can't wait for reasoning tokens.
public struct DeepSeekClient: LLMClient {
    public static let endpoint = URL(string: "https://api.deepseek.com/chat/completions")!

    let apiKey: String
    let fastModel: DeepSeekModel
    let strongModel: DeepSeekModel
    let session: URLSession
    private let log = Logger(subsystem: "xyz.toyontewo.Tacit", category: "deepseek")

    public init(apiKey: String, fastModel: DeepSeekModel = .flash, strongModel: DeepSeekModel = .v4Pro, session: URLSession = .shared) {
        self.apiKey = apiKey
        self.fastModel = fastModel
        self.strongModel = strongModel
        self.session = session
    }

    public func model(for tier: LLMTier) -> DeepSeekModel {
        tier == .fast ? fastModel : strongModel
    }

    public func urlRequest(for request: LLMRequest) throws -> URLRequest {
        var body: [String: Any] = [
            "model": model(for: request.tier).rawValue,
            "messages": request.messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "max_tokens": request.maxTokens,
            "temperature": request.temperature,
            "thinking": ["type": "disabled"],
            "stream": true,
        ]
        if request.jsonOutput { body["response_format"] = ["type": "json_object"] }

        var urlRequest = URLRequest(url: Self.endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.timeoutInterval = 30
        urlRequest.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        urlRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        urlRequest.httpBody = try JSONSerialization.data(withJSONObject: body)
        return urlRequest
    }

    public func stream(_ request: LLMRequest) -> AsyncThrowingStream<LLMEvent, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: urlRequest(for: request))
                    guard let http = response as? HTTPURLResponse else { throw LLMError.invalidResponse }
                    guard http.statusCode == 200 else {
                        var body = ""
                        for try await line in bytes.lines {
                            body += line
                            if body.count > 2000 { break }
                        }
                        throw LLMError.http(status: http.statusCode, message: Self.errorMessage(from: body))
                    }
                    let model = model(for: request.tier)
                    for try await line in bytes.lines {
                        try Task.checkCancellation()
                        guard let events = try Self.parse(line: line) else { break }
                        for event in events {
                            if case .usage(var usage) = event {
                                usage.costUSD = DeepSeekPricing.cost(of: usage, model: model)
                                continuation.yield(.usage(usage))
                            } else {
                                continuation.yield(event)
                            }
                        }
                    }
                    continuation.finish()
                } catch {
                    if !(error is CancellationError) {
                        log.error("DeepSeek request failed: \(error.localizedDescription, privacy: .public)")
                    }
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    /// Parses one SSE line. Returns nil at `[DONE]`, [] for lines without content.
    public static func parse(line: String) throws -> [LLMEvent]? {
        guard line.hasPrefix("data:") else { return [] }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" { return nil }
        guard let data = payload.data(using: .utf8),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw LLMError.invalidResponse
        }

        var events: [LLMEvent] = []
        if let choices = json["choices"] as? [[String: Any]],
           let delta = choices.first?["delta"] as? [String: Any],
           let content = delta["content"] as? String, !content.isEmpty {
            events.append(.text(content))
        }
        if let usage = json["usage"] as? [String: Any],
           let input = usage["prompt_tokens"] as? Int,
           let output = usage["completion_tokens"] as? Int {
            let cached = usage["prompt_cache_hit_tokens"] as? Int ?? 0
            events.append(.usage(LLMUsage(inputTokens: input, outputTokens: output, cachedInputTokens: cached)))
        }
        return events
    }

    static func errorMessage(from body: String) -> String {
        if let data = body.data(using: .utf8),
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let error = json["error"] as? [String: Any],
           let message = error["message"] as? String {
            return message
        }
        return body.isEmpty ? "No details" : String(body.prefix(300))
    }
}
